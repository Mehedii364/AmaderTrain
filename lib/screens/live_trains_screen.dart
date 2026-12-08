import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/journey.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_report_store.dart';
import '../services/live_trains_service.dart';
import '../services/local_data_service.dart';
import '../services/location_service.dart';
import '../services/passenger_gps_service.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../services/passenger_gps_logic.dart';
import '../widgets/passenger_gps_badge.dart';
import '../widgets/position_vote_row.dart';
import '../widgets/premium.dart';

enum _LiveFilter { all, onTime, late }

enum _LiveSort { nearest, latestUpdate }

/// Live trains list (bottom-nav "লাইভ").
///
/// Every train currently running per the timetable, plus live
/// reports. Filter chips (সবগুলো / সময়মতো / বিলম্বিত), sort
/// (কাছাকাছি / সর্বশেষ আপডেট) and search by name or number.
///
/// Honesty: delay is known only for trains with a live report whose
/// delay could be computed (live speed + stop distances in the
/// timetable). Estimate-only trains appear under সবগুলো only — the
/// note under the filters says their delay is unknown. "কাছাকাছি"
/// sorts by distance from the user's GPS position (asked only when
/// that sort is chosen); without a position it keeps the default
/// order and says so.
class LiveTrainsScreen extends StatefulWidget {
  const LiveTrainsScreen({super.key});

  @override
  State<LiveTrainsScreen> createState() => _LiveTrainsScreenState();
}

class _LiveTrainsScreenState extends State<LiveTrainsScreen> {
  List<LiveTrainRow> _rows = [];
  bool _loading = true;
  bool _loadInFlight = false;
  LiveReportStore? _store;
  String? _error;
  Timer? _refreshTimer;
  _LiveFilter _filter = _LiveFilter.all;
  _LiveSort _sort = _LiveSort.latestUpdate;
  String _query = '';
  double? _userLat;
  double? _userLng;
  bool _nearestUnavailable = false;

  @override
  void initState() {
    super.initState();
    // RTDB passenger-GPS merges land in the store between the
    // 60-second refreshes; reload so GPS rows appear promptly.
    try {
      _store = context.read<LiveReportStore>();
    } on ProviderNotFoundException {
      _store = null;
    }
    _store?.addListener(_onStoreChanged);
    _load();
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _load(),
    );
  }

  void _onStoreChanged() {
    if (mounted) _load();
  }

  /// True while this device shares a passenger GPS session.
  /// Tolerates a missing provider (widget tests).
  bool _isSharing(BuildContext context) {
    try {
      return context.watch<PassengerGpsService>().isSharing;
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _load() {
    if (_loadInFlight || !mounted) return;
    _loadInFlight = true;
    unawaited(_loadInner().whenComplete(() => _loadInFlight = false));
  }

  Future<void> _loadInner() async {
    final local = context.read<LocalDataService>();
    final api = context.read<ApiService>();
    try {
      final running = await local.trainsRunningNow();
      final reports = await api.getAllLive();
      if (!mounted) return;
      setState(() {
        _rows = buildLiveTrainRows(
          running: running,
          reports: reports,
          now: DateTime.now(),
          geometry: local.trackGeometry,
        );
        _loading = false;
        _error = null;
      });
    } on ApiException catch (e) {
      // Live data failed, but the timetable still tells us which
      // trains are running — show those as estimates.
      try {
        final running = await local.trainsRunningNow();
        if (!mounted) return;
        setState(() {
          _rows = buildLiveTrainRows(
            running: running,
            reports: const [],
            now: DateTime.now(),
            geometry: local.trackGeometry,
          );
          _loading = false;
          _error = localizedApiError(context.read<AppState>().strings, e);
        });
      } catch (_) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = localizedApiError(context.read<AppState>().strings, e);
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _useNearestSort() async {
    setState(() => _sort = _LiveSort.nearest);
    if (_userLat != null) return;
    final location = context.read<LocationService>();
    final allowed = await location.requestPermission();
    if (!mounted) return;
    if (!allowed) {
      setState(() => _nearestUnavailable = true);
      return;
    }
    final position = await location.currentPosition();
    if (!mounted) return;
    if (position == null) {
      setState(() => _nearestUnavailable = true);
      return;
    }
    setState(() {
      _userLat = position.latitude;
      _userLng = position.longitude;
      _nearestUnavailable = false;
    });
  }

  List<LiveTrainRow> get _visible {
    final query = _query.trim().toLowerCase();
    var rows = _rows.where((row) {
      switch (_filter) {
        case _LiveFilter.all:
          return true;
        case _LiveFilter.onTime:
          return row.isOnTime;
        case _LiveFilter.late:
          return row.isLate;
      }
    }).toList();
    if (query.isNotEmpty) {
      rows = rows.where((row) {
        final train = row.train;
        return train.nameEn.toLowerCase().contains(query) ||
            train.nameBn.contains(_query.trim()) ||
            train.trainNumber.contains(query);
      }).toList();
    }
    if (_sort == _LiveSort.nearest && _userLat != null) {
      double distance(LiveTrainRow row) {
        if (row.position == null) return double.infinity;
        return haversineKm(
          _userLat!,
          _userLng!,
          row.position!.latitude,
          row.position!.longitude,
        );
      }

      rows.sort((a, b) => distance(a).compareTo(distance(b)));
    } else {
      rows.sort((a, b) {
        final aLive = a.live?.reportedAt;
        final bLive = b.live?.reportedAt;
        if (aLive == null && bLive == null) return 0;
        if (aLive == null) return 1;
        if (bLive == null) return -1;
        return bLive.compareTo(aLive);
      });
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('live_trains'))),
      body: Column(
        children: [
          if (_isSharing(context))
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: StopSharingBanner(),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              decoration: InputDecoration(
                hintText: strings.get('search_train_hint'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _filterChip(context, strings, _LiveFilter.all, 'filter_all'),
                const SizedBox(width: 8),
                _filterChip(
                  context,
                  strings,
                  _LiveFilter.onTime,
                  'filter_on_time',
                ),
                const SizedBox(width: 8),
                _filterChip(context, strings, _LiveFilter.late, 'filter_late'),
                const SizedBox(width: 16),
                _sortChip(
                  context,
                  strings,
                  _LiveSort.latestUpdate,
                  'sort_latest',
                  () => setState(() => _sort = _LiveSort.latestUpdate),
                ),
                const SizedBox(width: 8),
                _sortChip(
                  context,
                  strings,
                  _LiveSort.nearest,
                  'sort_nearest',
                  _useNearestSort,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              _error != null
                  ? strings.get('live_list_offline_note')
                  : _filter != _LiveFilter.all
                      ? strings.get('live_filter_note')
                      : _nearestUnavailable
                          ? strings.get('nearest_unavailable_note')
                          : strings.get('live_list_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const SkeletonTrainList()
                : _visible.isEmpty
                    ? EmptyState(
                        icon: Icons.train,
                        title: strings.get('no_live_trains'),
                        message: strings.get('no_live_trains_detail'),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadInner,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          itemCount: _visible.length,
                          itemBuilder: (context, index) => AnimatedEntrance(
                            index: index,
                            child: _trainCard(
                                context, _visible[index], strings, lang),
                          ),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(
    BuildContext context,
    AppStrings strings,
    _LiveFilter filter,
    String labelKey,
  ) {
    final selected = _filter == filter;
    return FilterChip(
      label: Text(strings.get(labelKey)),
      selected: selected,
      onSelected: (_) => setState(() => _filter = filter),
    );
  }

  Widget _sortChip(
    BuildContext context,
    AppStrings strings,
    _LiveSort sort,
    String labelKey,
    VoidCallback onTap,
  ) {
    final selected = _sort == sort;
    return ChoiceChip(
      label: Text(strings.get(labelKey)),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }

  Widget _trainCard(
    BuildContext context,
    LiveTrainRow row,
    AppStrings strings,
    String lang,
  ) {
    final train = row.train;
    final origin = train.origin?.nameFor(lang);
    final destination = train.destination?.nameFor(lang);
    final percent = (row.progressFraction * 100).round();
    final next = row.nextStop;
    final expected = row.nextStopExpected;

    return Card(
      child: InkWell(
        onTap: () => Navigator.pushNamed(
          context,
          '/train',
          arguments: train.slug,
        ),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${train.nameFor(lang)} (${train.trainNumber})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  ReliabilityBadge(
                    tier: _store?.tierFor(train.slug) ??
                        (row.isLive
                            ? ReliabilityTier.singleReport
                            : ReliabilityTier.estimate),
                  ),
                ],
              ),
              if (train.nameBn.isNotEmpty && lang == 'en') ...[
                const SizedBox(height: 2),
                Text(train.nameBn),
              ],
              if (origin != null && destination != null) ...[
                const SizedBox(height: 4),
                Text('$origin → $destination'),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  _delayBadge(context, row, strings),
                  const SizedBox(width: 8),
                  if (row.speedKmh != null)
                    Text(
                      '${row.speedKmh!.toStringAsFixed(0)} '
                      '${strings.get('kmh')}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (row.isLive) ...[
                    const SizedBox(width: 8),
                    GpsAgeText(
                      reportedAt: row.live!.reportedAt,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(width: 8),
                    SharerCountText(
                      count: _store?.sharerCountFor(train.slug) ?? 1,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  const Spacer(),
                  Text(
                    '${context.read<AppState>().formatNumber(percent)}%',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: row.progressFraction,
                color: context.watch<AppState>().trainColor,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      next == null
                          ? strings.get('journey_finished')
                          : '${strings.get('next_stop')}: '
                              '${next.station.nameFor(lang)}'
                              '${expected != null ? ' • ${context.read<AppState>().formatTimeOfDay(expected)}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => Navigator.pushNamed(
                      context,
                      '/ride-3d',
                      arguments: train.slug,
                    ),
                    icon: const Icon(Icons.view_in_ar, size: 18),
                    label: Text(strings.get('ride_3d_view')),
                  ),
                ],
              ),
              if (row.isLive) ...[
                const SizedBox(height: 8),
                PositionVoteRow(trainSlug: train.slug),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _delayBadge(
    BuildContext context,
    LiveTrainRow row,
    AppStrings strings,
  ) {
    final delay = row.delayMinutes;
    final Color color;
    final String text;
    if (delay == null) {
      color = Colors.grey.shade700;
      text = strings.get('delay_unknown');
    } else if (delay > 0) {
      color = Colors.red.shade700;
      // The ETA range rides beside the delay: ±3 verified GPS,
      // ±6 single report — never an exact-looking number.
      final uncertainty = etaUncertaintyMinutes(
        gpsValidated:
            _store?.tierFor(row.train.slug) == ReliabilityTier.gpsVerified,
        hasGps: row.isLive,
      );
      text = '${strings.get('minutes_late', {'n': '$delay'})} '
          '(${strings.get('eta_uncertainty', {'n': '$uncertainty'})})';
    } else {
      color = Colors.green.shade700;
      text = strings.get('on_time');
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
