import 'dart:math' as math;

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
import '../widgets/premium.dart';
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
            return const _StationSkeleton();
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
      physics: _adaptivePhysics(context),
      padding: const EdgeInsets.all(16),
      children: [
        AnimatedEntrance(
          child: _heroHeader(
            data: data,
            appState: appState,
            strings: strings,
            lang: lang,
            next: next,
            runningCount: runningCount,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          strings.get('zone_basis_note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (station.hasCoordinates)
              PremiumButton(
                label: strings.get('directions'),
                icon: Icons.directions,
                gold: true,
                expand: false,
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
        AnimatedEntrance(
          index: 2,
          child: PremiumCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: AppColors.heroGradient,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    context.read<AppState>().formatNumber(runningCount),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.gold300,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.get('today_trains_summary', {
                          'count': context
                              .read<AppState>()
                              .formatNumber(runningCount),
                        }),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        strings.get('station_day_note'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        SectionHeader(title: strings.get('today_trains')),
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
          for (var i = 0; i < day.entries.length; i++)
            AnimatedEntrance(
              index: i,
              child: _entryTile(
                day.entries[i],
                appState,
                strings,
                lang,
                isNext: next != null &&
                    day.entries[i].train.slug == next.train.slug &&
                    day.entries[i].sortTime == next.sortTime,
                isPast: day.entries[i].runsOnDay &&
                    day.entries[i].sortTime != null &&
                    day.entries[i].sortTime!.isBefore(now),
                hasGps: data.liveSlugs.contains(day.entries[i].train.slug),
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

  /// Gradient + pattern station header (no fabricated photo):
  /// station name, district / zone / junction chips and the
  /// next train at a glance, all from verified board data.
  Widget _heroHeader({
    required _BoardData data,
    required AppState appState,
    required AppStrings strings,
    required String lang,
    required StationDayEntry? next,
    required int runningCount,
  }) {
    final station = data.station;
    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.green900.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _StationPatternPainter()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          gradient: AppColors.goldGradient,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.train,
                          size: 26,
                          color: AppColors.green900,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              station.nameFor(lang),
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              strings.get('today_trains_summary', {
                                'count': appState.formatNumber(runningCount),
                              }),
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.white.withValues(alpha: 0.88),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (data.isJunction)
                        _glassChip(
                          icon: Icons.hub,
                          label: strings.get('legend_junction'),
                          gold: true,
                        ),
                      if (data.district != null && data.district!.isNotEmpty)
                        _glassChip(
                          icon: Icons.map_outlined,
                          label: '${strings.get('district')}: ${data.district}',
                        ),
                      if (data.zone != StationZone.unknown)
                        _glassChip(
                          icon: Icons.alt_route,
                          label: strings.get(
                            data.zone == StationZone.east
                                ? 'zone_east'
                                : 'zone_west',
                          ),
                        ),
                      if (station.statusStringKey != null)
                        _glassChip(
                          icon: Icons.info_outline,
                          label: strings.get(station.statusStringKey!),
                          gold: true,
                        ),
                    ],
                  ),
                  if (next != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.gold400.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        children: [
                          const LivePulseDot(
                            color: AppColors.gold400,
                            size: 8,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${strings.get('next_train_badge')}: '
                              '${next.train.nameFor(lang)} '
                              '(${appState.toBnDigits(next.train.trainNumber)})',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (next.sortTime != null) ...[
                            const SizedBox(width: 8),
                            Text(
                              appState.formatTimeOfDay(next.sortTime!),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: AppColors.gold300,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _glassChip({
    required IconData icon,
    required String label,
    bool gold = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: gold
            ? AppColors.gold500.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: gold ? AppColors.gold400 : Colors.white.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: gold ? AppColors.gold300 : Colors.white,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: gold ? AppColors.gold100 : Colors.white,
              ),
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
    final scheme = Theme.of(context).colorScheme;
    // Time hierarchy: departure (else arrival) is the headline
    // time; the other time stays as a quiet secondary line.
    final primaryAt = entry.departureAt ?? entry.arrivalAt;
    final primaryLabel = entry.departureAt != null
        ? strings.get('departure')
        : strings.get('arrival');
    final route = (train.origin != null && train.destination != null)
        ? '${train.origin!.nameFor(lang)} → '
            '${train.destination!.nameFor(lang)}'
        : null;

    final content = Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isNext
              ? AppColors.gold500.withValues(alpha: 0.75)
              : scheme.outlineVariant,
          width: isNext ? 1.6 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.pushNamed(
            context,
            '/train',
            arguments: train.slug,
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Headline time block.
                    SizedBox(
                      width: 92,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (primaryAt != null) ...[
                            Text(
                              appState.formatTimeOfDay(primaryAt),
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                color: isNext
                                    ? AppColors.green700
                                    : scheme.primary,
                                height: 1.15,
                              ),
                            ),
                            Text(
                              primaryLabel,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (entry.arrivalAt != null &&
                                entry.departureAt != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${strings.get('arrival')}: '
                                '${appState.formatTimeOfDay(entry.arrivalAt!)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ] else
                            Text(
                              strings.get('stop_time_unverified'),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 64,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      color: scheme.outlineVariant,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  '${train.nameFor(lang)} '
                                  '(${appState.toBnDigits(train.trainNumber)})',
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (isNext)
                                const LivePulseDot(
                                  color: Color(0xFF1E8E3E),
                                  size: 8,
                                ),
                              const Icon(Icons.chevron_right, size: 20),
                            ],
                          ),
                          if (route != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              route,
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(height: 7),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (train.offDay != null &&
                                  train.offDay!.isNotEmpty)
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
                                  color: scheme.error,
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
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Explicit platform card: the platform number stays
                // "unknown" (never guessed); the coach-position
                // sheet is one clear tap away.
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final stack = constraints.maxWidth < 340 ||
                          MediaQuery.textScalerOf(context).scale(1) > 1.35;
                      final label = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              gradient: AppColors.heroGradient,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.view_week_outlined,
                              size: 19,
                              color: AppColors.gold300,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Flexible(
                            child: Text(
                              '${strings.get('platform')}: '
                              '${strings.platformUnknown}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                        ],
                      );
                      final button = PremiumButton(
                        label: strings.get('platform_where_coach'),
                        icon: Icons.view_week_outlined,
                        gold: true,
                        expand: false,
                        onPressed: () =>
                            _showCoachSheet(train, appState, strings, lang),
                      );
                      if (stack) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            label,
                            const SizedBox(height: 10),
                            button,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: label),
                          const SizedBox(width: 10),
                          button,
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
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

/// Platform-adaptive scroll physics: bounce on Apple platforms,
/// clamping elsewhere; brand styling stays identical.
ScrollPhysics _adaptivePhysics(BuildContext context) {
  final platform = Theme.of(context).platform;
  if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
    return const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }
  return const ClampingScrollPhysics(
    parent: AlwaysScrollableScrollPhysics(),
  );
}

/// Shimmer skeleton while the station board loads.
class _StationSkeleton extends StatelessWidget {
  const _StationSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: _adaptivePhysics(context),
      padding: const EdgeInsets.all(16),
      children: const [
        ShimmerBox(height: 150, radius: 24),
        SizedBox(height: 14),
        Row(
          children: [
            ShimmerBox(width: 110, height: 30, radius: 999),
            SizedBox(width: 8),
            ShimmerBox(width: 140, height: 30, radius: 999),
          ],
        ),
        SizedBox(height: 16),
        ShimmerBox(height: 118, radius: 20),
        SizedBox(height: 10),
        ShimmerBox(height: 118, radius: 20),
        SizedBox(height: 10),
        ShimmerBox(height: 118, radius: 20),
      ],
    );
  }
}

/// Subtle rail-pattern decoration for the station header:
/// concentric arcs and diagonal track lines in faint white —
/// pure geometry, no imagery.
class _StationPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final arcPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final arcCenter = Offset(size.width - 30, -20);
    for (var r = 40.0; r <= 190.0; r += 30) {
      canvas.drawCircle(arcCenter, r, arcPaint);
    }
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1.6;
    final sleeperPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 3;
    // Two diagonal rails along the bottom with sleepers.
    final y1 = size.height - 26;
    final y2 = size.height - 10;
    canvas.drawLine(
        Offset(-10, y1), Offset(size.width + 10, y1 - 18), linePaint);
    canvas.drawLine(
        Offset(-10, y2), Offset(size.width + 10, y2 - 18), linePaint);
    for (var x = 6.0; x < size.width; x += 26) {
      final t = x / math.max(1.0, size.width);
      final top = y1 - 18 * t;
      canvas.drawLine(Offset(x, top - 2), Offset(x, top + 18), sleeperPaint);
    }
    final dotPaint = Paint()..color = AppColors.gold400.withValues(alpha: 0.5);
    canvas.drawCircle(Offset(size.width - 64, 34), 3, dotPaint);
    canvas.drawCircle(Offset(size.width - 40, 58), 2.2, dotPaint);
    canvas.drawCircle(Offset(28, size.height - 44), 2.4, dotPaint);
  }

  @override
  bool shouldRepaint(_StationPatternPainter oldDelegate) => false;
}
