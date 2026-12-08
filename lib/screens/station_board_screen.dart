import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_strings.dart';
import '../models/coach_formation.dart';
import '../models/station.dart';
import '../models/station_day.dart';
import '../models/station_guide.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../services/api_service.dart';
import '../services/local_data_service.dart';
import '../services/station_zone.dart';
import '../widgets/coach_strip.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/platform_diagram.dart';
import '../widgets/station_facilities_card.dart';
import '../widgets/live_widgets.dart';
import '../widgets/station_guide_card.dart';

/// Station view (v2.18.0): every TT-54 train stopping at this
/// station today, sorted by scheduled time.
///
/// Running trains come first in time order; trains whose weekly
/// off-day is today are still listed, clearly marked "not running
/// today". Trains with a fresh passenger GPS report carry the
/// "Passenger GPS" badge. Junction stations are badged from the
/// verified map dataset. Platform stays "Platform unknown" unless
/// an official source gives it — never a guessed number.
class StationBoardScreen extends StatefulWidget {
  const StationBoardScreen({super.key, required this.slug});

  final String slug;

  @override
  State<StationBoardScreen> createState() => _StationBoardScreenState();
}

/// Everything the station view needs, loaded together.
class _BoardData {
  const _BoardData({
    required this.station,
    required this.day,
    required this.liveSlugs,
    required this.isJunction,
    required this.district,
    required this.zone,
  });

  final Station station;
  final StationDayBoard day;

  /// Train slugs with a fresh passenger GPS report right now.
  final Set<String> liveSlugs;
  final bool isJunction;
  final String? district;

  /// Bangladesh Railway zone from the verified district
  /// (district-based estimate; unknown when no district).
  final StationZone zone;
}

class _StationBoardScreenState extends State<StationBoardScreen> {
  late Future<_BoardData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_BoardData> _load() async {
    final local = context.read<LocalDataService>();
    final api = context.read<ApiService>();
    final language = context.read<AppState>().language;
    final day = await local.stationDayBoard(widget.slug);
    final station = local.stationBySlug(widget.slug);
    if (station == null) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Station not found.',
      );
    }
    // Passenger GPS badges are best-effort: offline, the board
    // still shows the full timetable day.
    var liveSlugs = <String>{};
    try {
      final now = DateTime.now();
      final reports = await api.getAllLive();
      liveSlugs = {
        for (final report in reports)
          if (report.isActiveAt(now)) report.train.slug,
      };
    } catch (_) {
      liveSlugs = <String>{};
    }
    final meta = local.mapLayers?.stationMeta[station.id];
    return _BoardData(
      station: station,
      day: day,
      liveSlugs: liveSlugs,
      isJunction: meta?.junction ?? false,
      district: meta?.districtFor(language),
      zone: local.zoneOf(station),
    );
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('station_board')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: strings.get('refresh'),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<_BoardData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: _errorMessage(snapshot.error, strings),
              onRetry: _reload,
            );
          }
          final data = snapshot.data;
          if (data == null) {
            return EmptyState(
              icon: Icons.location_off,
              title: strings.get('no_results'),
              message: strings.get('no_results_detail'),
            );
          }
          return _buildBoard(context, data, appState, strings, lang);
        },
      ),
    );
  }

  Widget _buildBoard(
    BuildContext context,
    _BoardData data,
    AppState appState,
    AppStrings strings,
    String lang,
  ) {
    final station = data.station;
    final day = data.day;
    final now = DateTime.now();
    final next = day.nextEntry(now);
    final runningCount = day.runningEntries.length;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        PhotoHeader(
          imageAsset: BrPhotos.forStation(station.slug),
          title: station.nameFor(lang),
          caption: strings.get('photo_symbolic_caption'),
          height: 170,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (data.isJunction)
              _badge(
                icon: Icons.hub,
                label: strings.get('legend_junction'),
                color: const Color(0xFFC9A227),
              ),
            if (data.district != null && data.district!.isNotEmpty)
              _badge(
                icon: Icons.map_outlined,
                label:
                    '${strings.get('district')}: ${data.district}',
                color: AppColors.green700,
              ),
            if (data.zone != StationZone.unknown)
              _badge(
                icon: Icons.alt_route,
                label: strings.get(
                  data.zone == StationZone.east ? 'zone_east' : 'zone_west',
                ),
                color: AppColors.green700,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          strings.get('zone_basis_note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (station.statusStringKey != null) ...[
          const SizedBox(height: 4),
          Text(
            strings.get(station.statusStringKey!),
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: Colors.orange.shade800),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (station.hasCoordinates)
              OutlinedButton.icon(
                icon: const Icon(Icons.directions, size: 18),
                label: Text(strings.get('directions')),
                onPressed: () => _openDirections(station, strings),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: Text(strings.get('report_correction')),
              onPressed: () => Navigator.pushNamed(
                context,
                '/feedback',
                arguments: <String, String?>{
                  'prefill': strings.get('correction_prefill_station', {
                    'name': station.nameFor(lang),
                    'slug': station.slug,
                  }),
                  'kind': 'problem',
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          station.hasCoordinates
              ? strings.get('correction_verify_note')
              : '${strings.get('coords_unverified_note')} '
                  '${strings.get('correction_verify_note')}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        // Station guide: onward travel with estimated fares
        // (curated for major stations; generic elsewhere).
        StationGuideCard(
          guide: guideForStation(
            slug: station.slug,
            nameEn: station.nameEn,
          ),
        ),
        const SizedBox(height: 16),
        // Verified station facilities (sources cited in-card;
        // unknown categories stay "verification pending").
        StationFacilitiesCard(slug: station.slug),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.schedule_rounded,
                        color: AppColors.green700),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.get('today_trains_summary', {
                          'count': context
                              .read<AppState>()
                              .formatNumber(runningCount),
                        }),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  strings.get('station_day_note'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          strings.get('today_trains'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (day.entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 32),
            child: EmptyState(
              icon: Icons.train,
              title: strings.get('no_trains_today'),
              message: strings.get('no_trains_today_detail'),
            ),
          )
        else
          ...day.entries.map(
            (entry) => _entryTile(
              entry,
              appState,
              strings,
              lang,
              isNext: next != null &&
                  entry.train.slug == next.train.slug &&
                  entry.sortTime == next.sortTime,
              isPast: entry.runsOnDay &&
                  entry.sortTime != null &&
                  entry.sortTime!.isBefore(now),
              hasGps: data.liveSlugs.contains(entry.train.slug),
            ),
          ),
      ],
    );
  }

  Widget _badge({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _gpsBadge(AppStrings strings) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3D6),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFB98A1C)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LivePulseDot(size: 7),
          const SizedBox(width: 4),
          Text(
            strings.get('passenger_gps_badge'),
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF7A5A00),
            ),
          ),
        ],
      ),
    );
  }

  Widget _entryTile(
    StationDayEntry entry,
    AppState appState,
    AppStrings strings,
    String lang, {
    required bool isNext,
    required bool isPast,
    required bool hasGps,
  }) {
    final train = entry.train;
    // User's 12/24-hour preference + Bangla digits in BN mode.
    final times = [
      if (entry.arrivalAt != null)
        '${strings.get('arrival')}: ${appState.formatTimeOfDay(entry.arrivalAt!)}',
      if (entry.departureAt != null)
        '${strings.get('departure')}: ${appState.formatTimeOfDay(entry.departureAt!)}',
    ].join('  ·  ');

    final content = Card(
      color: isNext
          ? Theme.of(context).colorScheme.primaryContainer
          : null,
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.train),
            title: Text(
              '${train.nameFor(lang)} (${appState.toBnDigits(train.trainNumber)})',
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (times.isNotEmpty)
                  Text(times)
                else
                  Text(strings.get('stop_time_unverified')),
                Text(
                  '${strings.get('platform')}: '
                  '${strings.platformUnknown}',
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (train.offDay != null && train.offDay!.isNotEmpty)
                      _badge(
                        icon: Icons.event_busy,
                        label: strings.get('off_day_badge', {
                          'day': strings.weekdayLabel(train.offDay),
                        }),
                        color: Colors.orange.shade800,
                      ),
                    if (isNext)
                      _badge(
                        icon: Icons.navigation,
                        label: strings.get('next_train_badge'),
                        color: AppColors.green700,
                      ),
                    if (hasGps) _gpsBadge(strings),
                    if (!entry.runsOnDay)
                      _badge(
                        icon: Icons.event_busy,
                        label: strings.get('not_running_today'),
                        color: Theme.of(context).colorScheme.error,
                      )
                    else if (isPast)
                      _badge(
                        icon: Icons.check_circle_outline,
                        label: strings.get('passed_badge'),
                        color: Colors.grey.shade600,
                      ),
                  ],
                ),
              ],
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pushNamed(
              context,
              '/train',
              arguments: train.slug,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.view_week_outlined, size: 18),
                label: Text(strings.get('platform_where_coach')),
                onPressed: () => _showCoachSheet(train, appState, strings, lang),
              ),
            ),
          ),
        ],
      ),
    );
    // Trains already gone today stay readable but visually quiet.
    return isPast ? Opacity(opacity: 0.65, child: content) : content;
  }

  /// Opens the phone's map app at the station's verified
  /// coordinates (geo: intent, web-maps fallback). Only called
  /// when coordinates exist — unverified stations get a note
  /// instead of a button.
  Future<void> _openDirections(Station station, AppStrings strings) async {
    final lat = station.lat!;
    final lng = station.lng!;
    final label = Uri.encodeComponent('${station.nameEn} Railway Station');
    final geo = Uri.parse('geo:$lat,$lng?q=$lat,$lng($label)');
    var opened = false;
    try {
      opened = await launchUrl(geo, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      final web = Uri.parse(
        'https://www.google.com/maps/search/?api=1&query=$lat,$lng',
      );
      try {
        opened = await launchUrl(web, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('directions_failed'))),
      );
    }
  }

  /// "বগি কোথায় দাঁড়াবে" — coach strip + platform diagram sheet
  /// for one train at this station (typical formation, labelled).
  void _showCoachSheet(
    TrainSummary train,
    AppState appState,
    AppStrings strings,
    String lang,
  ) {
    final formation = formationForTrainType(train.trainType);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        int? selected;
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${train.nameFor(lang)} '
                      '(${appState.toBnDigits(train.trainNumber)})',
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    CoachPositionCard(
                      formation: formation,
                      strings: strings,
                      selectedIndex: selected,
                      onSelect: (index) =>
                          setSheetState(() => selected = index),
                    ),
                    const SizedBox(height: 12),
                    PlatformPositionCard(
                      formation: formation,
                      strings: strings,
                      selectedIndex: selected,
                      onSelect: (index) =>
                          setSheetState(() => selected = index),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _errorMessage(Object? error, AppStrings strings) =>
      localizedApiError(strings, error);
}
