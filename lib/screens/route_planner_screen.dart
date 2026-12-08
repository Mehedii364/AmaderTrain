import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/station.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/local_data_service.dart';
import '../services/search_match.dart';
import '../theme/app_theme.dart';
import '../widgets/premium.dart';

/// Smart Journey route planner (v2.15.0): direct trains plus
/// one-transfer connections from the bundled timetable, compared
/// with plain-language reasons (fastest, fewest stops, shortest
/// wait). Times are timetable times — labelled as such. The
/// planner is date-less, so weekly off-days are shown as a
/// "{day} off" badge on each leg rather than filtered out.
class RoutePlannerScreen extends StatefulWidget {
  const RoutePlannerScreen({super.key});

  @override
  State<RoutePlannerScreen> createState() => _RoutePlannerScreenState();
}

class _Leg {
  const _Leg(
      {required this.train,
      required this.from,
      required this.to,
      required this.depMin,
      required this.arrMin,
      required this.stopsBetween});

  final TrainSummary train;
  final TrainStop from;
  final TrainStop to;
  final int depMin; // minutes from midnight of departure day
  final int arrMin;
  final int stopsBetween;
}

class _Option {
  const _Option({required this.legs, required this.waitMin});

  final List<_Leg> legs;
  final int waitMin;

  int get totalMin => legs.last.arrMin - legs.first.depMin;
  int get stops => legs.fold(0, (a, l) => a + l.stopsBetween);
}

int? _toMin(String? hhmm, int dayOffset) {
  if (hhmm == null) return null;
  final parts = hhmm.split(':');
  if (parts.length < 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null) return null;
  return dayOffset * 1440 + h * 60 + m;
}

class _RoutePlannerScreenState extends State<RoutePlannerScreen> {
  LocalDataService get _data => context.read<LocalDataService>();
  Station? _from;
  Station? _to;
  List<_Option>? _options;
  bool _searched = false;

  List<_Leg> _legsFor(TrainSummary train, String fromSlug, String toSlug) {
    final stops = _data.stopsForTrain(train.id);
    final fromIdx =
        stops.indexWhere((s) => s.station.slug == fromSlug);
    if (fromIdx < 0) return const [];
    final toIdx =
        stops.indexWhere((s) => s.station.slug == toSlug, fromIdx + 1);
    if (toIdx < 0) return const [];
    final from = stops[fromIdx];
    final to = stops[toIdx];
    final dep = _toMin(from.departureTime ?? from.arrivalTime, from.dayOffset);
    final arr = _toMin(to.arrivalTime ?? to.departureTime, to.dayOffset);
    if (dep == null || arr == null || arr <= dep) return const [];
    return [
      _Leg(
          train: train,
          from: from,
          to: to,
          depMin: dep,
          arrMin: arr,
          stopsBetween: toIdx - fromIdx - 1)
    ];
  }

  void _search() {
    final from = _from;
    final to = _to;
    if (from == null || to == null || from.slug == to.slug) return;
    final trains = _data.allTrains;
    final options = <_Option>[];

    // Direct trains.
    for (final train in trains) {
      final legs = _legsFor(train, from.slug, to.slug);
      if (legs.isNotEmpty) options.add(_Option(legs: legs, waitMin: 0));
    }

    // One-transfer connections: A -> X -> B with 20min..6h wait.
    final firstLegs = <String, List<_Leg>>{}; // transfer slug -> legs
    for (final train in trains) {
      final stops = _data.stopsForTrain(train.id);
      final fromIdx = stops.indexWhere((s) => s.station.slug == from.slug);
      if (fromIdx < 0) continue;
      for (var i = fromIdx + 1; i < stops.length; i++) {
        final mid = stops[i];
        if (mid.station.slug == to.slug) continue;
        final legs = _legsFor(train, from.slug, mid.station.slug);
        if (legs.isNotEmpty) {
          firstLegs.putIfAbsent(mid.station.slug, () => []).add(legs.first);
        }
      }
    }
    firstLegs.forEach((midSlug, legs1) {
      for (final train2 in trains) {
        final legs2 = _legsFor(train2, midSlug, to.slug);
        if (legs2.isEmpty) continue;
        final leg2 = legs2.first;
        for (final leg1 in legs1) {
          if (leg1.train.trainNumber == leg2.train.trainNumber) continue;
          var wait = leg2.depMin - leg1.arrMin;
          var leg2Adj = leg2;
          if (wait < 20) {
            // Next day's same train, if the wait stays sensible.
            wait += 1440;
            leg2Adj = _Leg(
                train: leg2.train,
                from: leg2.from,
                to: leg2.to,
                depMin: leg2.depMin + 1440,
                arrMin: leg2.arrMin + 1440,
                stopsBetween: leg2.stopsBetween);
          }
          if (wait >= 20 && wait <= 360) {
            options.add(_Option(legs: [leg1, leg2Adj], waitMin: wait));
          }
        }
      }
    });

    options.sort((a, b) {
      final byTime = a.totalMin.compareTo(b.totalMin);
      if (byTime != 0) return byTime;
      return a.legs.length.compareTo(b.legs.length);
    });
    setState(() {
      _options = options.take(12).toList();
      _searched = true;
    });
  }

  String _fmt(int min, AppState state) {
    final day = min ~/ 1440;
    // User's 12/24-hour preference + Bangla digits in BN mode.
    final time = state.formatTimeOfDay(
      DateTime(2000, 1, 1).add(Duration(minutes: min % 1440)),
    );
    return day > 0 ? '$time (+${state.formatNumber(day)})' : time;
  }

  Future<Station?> _pickStation(String title) {
    final stations = _data.allStations;
    return showModalBottomSheet<Station>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        var query = '';
        return StatefulBuilder(
          builder: (context, setSheetState) {
            // Spelling-tolerant ranked matching (Bangla + English).
            final filtered = rankStations(stations, query).take(40).toList();
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  TextField(
                    autofocus: true,
                    onChanged: (v) => setSheetState(() => query = v),
                    decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded)),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      itemBuilder: (context, i) => ListTile(
                        title: Text(filtered[i].nameBn),
                        subtitle: Text(filtered[i].nameEn),
                        onTap: () => Navigator.pop(sheetContext, filtered[i]),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.strings;
    final options = _options;
    int? fastest;
    int? fewestStops;
    if (options != null && options.isNotEmpty) {
      fastest = options.map((o) => o.totalMin).reduce((a, b) => a < b ? a : b);
      fewestStops = options.map((o) => o.stops).reduce((a, b) => a < b ? a : b);
    }
    return Scaffold(
      appBar: AppBar(title: Text(t.get('route_planner'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PremiumCard(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.trip_origin_rounded,
                      color: AppColors.green700),
                  title: Text(
                    _from?.nameFor(state.language) ?? t.get('planner_from'),
                  ),
                  onTap: () async {
                    final s = await _pickStation(t.get('planner_from'));
                    if (s != null) setState(() => _from = s);
                  },
                ),
                Center(
                  child: IconButton.filledTonal(
                    icon: const Icon(Icons.swap_vert),
                    tooltip: t.get('swap_stations'),
                    onPressed: () => setState(() {
                      final tmp = _from;
                      _from = _to;
                      _to = tmp;
                    }),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.place_rounded,
                      color: AppColors.gold600),
                  title: Text(
                    _to?.nameFor(state.language) ?? t.get('planner_to'),
                  ),
                  onTap: () async {
                    final s = await _pickStation(t.get('planner_to'));
                    if (s != null) setState(() => _to = s);
                  },
                ),
                const SizedBox(height: 8),
                PremiumButton(
                  label: t.get('planner_search'),
                  icon: Icons.route_rounded,
                  onPressed: (_from != null && _to != null) ? _search : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(t.get('planner_note'),
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          if (_searched && (options == null || options.isEmpty))
            Text(t.get('planner_none'), textAlign: TextAlign.center),
          if (options != null)
            ...options.map((o) {
              final reasons = <String>[];
              if (o.totalMin == fastest) reasons.add(t.get('planner_fastest'));
              if (o.stops == fewestStops) {
                reasons.add(t.get('planner_fewest_stops'));
              }
              if (o.legs.length == 1) reasons.add(t.get('planner_direct'));
              return PremiumCard(
                margin: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${_fmt(o.legs.first.depMin, state)} → ${_fmt(o.legs.last.arrMin, state)}',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${state.formatNumber(o.totalMin ~/ 60)}${t.get('planner_hours')} ${state.formatNumber(o.totalMin % 60)}${t.get('planner_minutes')}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ...o.legs.map((leg) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '🚆 ${state.toBnDigits(leg.train.trainNumber)} ${leg.train.nameFor(state.language)} · ${leg.from.station.nameFor(state.language)} ${_fmt(leg.depMin, state)} → ${leg.to.station.nameFor(state.language)} ${_fmt(leg.arrMin, state)}',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              if (leg.train.offDay != null &&
                                  leg.train.offDay!.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Chip(
                                    avatar: const Icon(Icons.event_busy,
                                        size: 14),
                                    label: Text(
                                      t.get('off_day_badge', {
                                        'day':
                                            t.weekdayLabel(leg.train.offDay),
                                      }),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ),
                            ],
                          ),
                        )),
                    if (o.legs.length > 1)
                      Text(
                        '${t.get('planner_transfer')} ${o.legs.first.to.station.nameFor(state.language)} · ${t.get('planner_wait')} ${state.formatNumber(o.waitMin)}${t.get('planner_minutes')}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (reasons.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: reasons
                            .map((r) => Chip(
                                  label: Text(r,
                                      style: const TextStyle(fontSize: 11)),
                                  visualDensity: VisualDensity.compact,
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
