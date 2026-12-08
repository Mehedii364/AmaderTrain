import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/journey.dart';
import '../models/points.dart';
import '../models/scenic_spots.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../services/alert_service.dart';
import '../services/api_service.dart';
import '../services/history_service.dart';
import '../services/live_report_store.dart';
import '../services/notification_settings_service.dart';
import '../services/points_service.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/journey_share_button.dart';
import '../widgets/live_badge.dart';
import '../widgets/live_widgets.dart';
import '../widgets/scenic_spots_card.dart';
import '../widgets/station_alarm_card.dart';
import '../widgets/timetable_pdf_button.dart';

/// Journey progress screen (2-in-1 feature) — live tracking detail.
///
/// Header stats: next station + distance, delay, current speed,
/// distance left and progress %. Two tabs: "Full route" (stop-by-stop
/// timeline, scheduled vs expected) and "Progress" (progress bar,
/// stats, recent delays).
///
/// Everything derived from a live report is labelled "User-reported —
/// estimate"; when nobody is sharing, the screen says clearly that
/// there is NO live data and shows timetable times only. Distances are
/// shown only when the TT-54 dataset has them — otherwise the screen
/// says "not verified" instead of inventing a number.
///
/// Refreshes every 30 seconds while open and evaluates due station
/// alerts on each tick.
class JourneyScreen extends StatefulWidget {
  const JourneyScreen({super.key, required this.slug});

  final String slug;

  @override
  State<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends State<JourneyScreen> {
  late Future<TrainDetail> _future;
  Timer? _timer;
  JourneyProgress? _progress;
  DateTime _journeyDate = DateTime.now();
  double? _speedKmh;
  final ScrollController _routeScrollController = ScrollController();
  final GlobalKey _nextStopKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _journeyDate = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    _future = context.read<ApiService>().getTrainDetail(widget.slug);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    // Record the trip in history once (opening the journey counts as a
    // tracked trip), so the profile stats stay honest.
    _future.then((detail) {
      if (!mounted) return;
      unawaited(
        context.read<HistoryService>().recordTrip(
              trainSlug: widget.slug,
              trainNumber: detail.train.trainNumber,
              trainNameEn: detail.train.nameEn,
              trainNameBn: detail.train.nameBn,
            ),
      );
    });
    _tick();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _routeScrollController.dispose();
    super.dispose();
  }

  Future<void> _tick() async {
    if (!mounted) return;
    final detail = await _future;
    if (detail.stops.isEmpty) return;
    try {
      final liveStatus =
          await context.read<ApiService>().getTrainLive(widget.slug);
      if (!mounted) return;
      final progress = JourneyProgress.compute(
        stops: detail.stops,
        journeyDate: _journeyDate,
        now: DateTime.now(),
        live: liveStatus.live,
      );
      setState(() {
        _progress = progress;
        _speedKmh = liveStatus.live?.speedKmh;
      });
      // Evaluate due station alerts (arrival / departure / distance /
      // pre-departure) against this progress. Disabled alert types in
      // the user's notification settings never fire.
      await context.read<AlertService>().evaluate(
            trainSlug: widget.slug,
            stops: detail.stops,
            journeyDate: _journeyDate,
            now: DateTime.now(),
            delayMinutes: progress.delayMinutes,
            live: liveStatus.live,
            settings:
                context.read<NotificationSettingsService>().settings,
          );
      // Record an observed delay for the "recent delays" list.
      if (progress.delayMinutes != null && progress.nextStop != null) {
        await context.read<LiveReportStore>().recordDelay(
              DelayObservation(
                trainSlug: widget.slug,
                trainNumber: detail.train.trainNumber,
                stationSlug: progress.nextStop!.station.slug,
                stationNameEn: progress.nextStop!.station.nameEn,
                stationNameBn: progress.nextStop!.station.nameBn,
                delayMinutes: progress.delayMinutes!,
                observedAt: DateTime.now(),
              ),
            );
        // Delay-report points (deduped by the points ledger).
        await context.read<PointsService>().award(
              PointType.reportDelay,
              refId:
                  'delay:${widget.slug}:${_journeyDate.year}-${_journeyDate.month}-${_journeyDate.day}',
            );
      }
    } catch (_) {
      // Offline: keep showing the timetable.
    }
  }

  void _reload() {
    setState(() {
      _future = context.read<ApiService>().getTrainDetail(widget.slug);
      _progress = null;
      _speedKmh = null;
    });
    _tick();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('journey_progress'))),
      body: FutureBuilder<TrainDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: localizedApiError(strings, snapshot.error),
              onRetry: _reload,
            );
          }
          final detail = snapshot.data;
          if (detail == null || detail.stops.isEmpty) {
            return EmptyState(
              icon: Icons.train,
              title: strings.scheduleNotAvailable,
              message: strings.get('schedule_not_available_detail'),
            );
          }
          return _buildJourney(context, detail, strings, lang);
        },
      ),
    );
  }

  Widget _buildJourney(
    BuildContext context,
    TrainDetail detail,
    dynamic strings,
    String lang,
  ) {
    final train = detail.train;
    final progress = _progress ??
        JourneyProgress.compute(
          stops: detail.stops,
          journeyDate: _journeyDate,
          now: DateTime.now(),
        );
    final hasLive = progress.hasLiveData;

    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header scrolls when the screen is short so the tabs
          // below always keep usable space (v2.13.0 overflow fix).
          Flexible(
            fit: FlexFit.loose,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: PhotoHeader(
                      imageAsset: BrPhotos.heroHardinge,
                      title: '${train.nameFor(lang)} (${train.trainNumber})',
                      subtitle: (train.origin != null &&
                              train.destination != null)
                          ? '${train.origin!.nameFor(lang)} → ${train.destination!.nameFor(lang)}'
                          : null,
                      caption: strings.get('photo_symbolic_caption'),
                      height: 170,
                      trailing: hasLive ? const LiveBadge() : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child:
                        _statsCard(context, detail, progress, strings, lang),
                  ),
                  const SizedBox(height: 12),
                  // v2.0.9: journey share card (A) + offline timetable PDF (C).
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: JourneyShareButton(
                            detail: detail,
                            journeyDate: _journeyDate,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: TimetablePdfButton(detail: detail)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // v2.0.9: GPS station alarm for this journey's stops.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: StationAlarmCard(
                      stations: [
                        for (final stop in detail.stops) stop.station,
                      ],
                      trainSlug: detail.train.slug,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
          TabBar(
            tabs: [
              Tab(text: strings.get('route_tab')),
              Tab(text: strings.get('progress_tab')),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _routeTab(context, detail, progress, strings, lang),
                _progressTab(
                  context,
                  detail,
                  progress,
                  strings,
                  lang,
                  hasLive,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Live tracking header: live/estimate badge, progress %, and the
  /// four key numbers — next station (+distance), delay, current
  /// speed, distance left. Distances show "not verified" when the
  /// timetable has no distance_km for the stops.
  Widget _statsCard(
    BuildContext context,
    TrainDetail detail,
    JourneyProgress progress,
    dynamic strings,
    String lang,
  ) {
    final hasLive = progress.hasLiveData;
    final toNext = distanceToNextKm(
      detail.stops,
      progress.lastPassedIndex,
      progress.nextStopIndex,
    );
    final remaining = remainingDistanceKm(progress);
    final percent = progressPercent(progress);
    final fmtNum = context.read<AppState>().formatNumber;
    final basisText = progressBasis(progress) == ProgressBasis.distance
        ? strings.get('progress_basis_distance', {
            'covered': fmtNum((progress.distanceCoveredKm ?? 0).round()),
            'total': fmtNum((progress.totalDistanceKm ?? 0).round()),
          })
        : strings.get('progress_basis_stops', {
            'done': fmtNum(stopsCompleted(progress).done),
            'total': fmtNum(stopsCompleted(progress).total),
          });
    // Speed: passenger GPS when a live report carries it, else the
    // timetable segment estimate; unknown stays "জানা যায়নি".
    final segmentSpeed = _speedKmh == null
        ? segmentSpeedKmh(
            stops: detail.stops,
            journeyDate: _journeyDate,
            progress: progress,
            now: DateTime.now(),
          )
        : null;
    final speedValue = _speedKmh != null
        ? '${_speedKmh!.toStringAsFixed(0)} ${strings.get('kmh')}'
        : segmentSpeed == null
            ? strings.get('unknown_data')
            : '${segmentSpeed.toStringAsFixed(0)} ${strings.get('kmh')}';
    final speedBasis = _speedKmh != null
        ? strings.get('speed_passenger_gps')
        : segmentSpeed == null
            ? null
            : segmentSpeed == 0
                ? strings.get('speed_at_station')
                : strings.get('speed_timetable_estimate');
    final eta = nextStopEta(
      stops: detail.stops,
      journeyDate: _journeyDate,
      progress: progress,
    );
    final etaText = progress.nextStop == null
        ? null
        : eta == null
            ? strings.get('unknown_data')
            : '${context.read<AppState>().formatTimeOfDay(eta)} · '
                '${strings.get(etaIsLiveCorrected(progress) ? 'eta_live_basis' : 'eta_timetable_basis')}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (hasLive)
                  const LiveBadge()
                else
                  _estimateChip(context, strings),
                const Spacer(),
                Text(
                  '${context.read<AppState>().formatNumber(percent)}%',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AnimatedProgressTrain(
              fraction: progress.progressFraction,
              color: context.watch<AppState>().trainColor,
              live: hasLive,
            ),
            const SizedBox(height: 4),
            Text(
              basisText,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (progress.lastPassedIndex == null &&
                detail.stops.isNotEmpty) ...[
              const SizedBox(height: 12),
              _leaveByLine(context, detail, strings),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _statTile(
                    context,
                    strings.get('next_stop'),
                    progress.nextStop?.station.nameFor(lang) ?? '—',
                    toNext == null
                        ? strings.get('not_verified')
                        : '${toNext.toStringAsFixed(0)} ${strings.get('km')}',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _statTile(
                    context,
                    strings.get('delay'),
                    _delayText(progress, strings),
                    null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _statTile(
                    context,
                    strings.get('current_speed'),
                    speedValue,
                    speedBasis,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _statTile(
                    context,
                    strings.get('remaining_distance'),
                    remaining == null
                        ? strings.get('not_verified')
                        : '${remaining.toStringAsFixed(0)} '
                            '${strings.get('km')}',
                    null,
                  ),
                ),
              ],
            ),
            if (etaText != null) ...[
              const SizedBox(height: 12),
              _statTile(
                context,
                strings.get('eta_next_stop', {
                  'station': progress.nextStop!.station.nameFor(lang),
                }),
                etaText,
                null,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _delayText(JourneyProgress progress, dynamic strings) {
    final delay = progress.delayMinutes;
    if (delay == null) return strings.get('not_available');
    if (delay == 0) return strings.get('on_time');
    if (delay < 0) return strings.get('minutes_early', {'n': '${-delay}'});
    return strings.get('minutes_late', {'n': '$delay'});
  }

  Widget _estimateChip(BuildContext context, dynamic strings) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade400),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule, size: 14, color: Colors.grey.shade800),
          const SizedBox(width: 4),
          Text(
            strings.get('estimated'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade800,
            ),
          ),
        ],
      ),
    );
  }

  /// "Leave by" helper (v2.15.0): origin departure minus the
  /// user's station buffer (Settings). Timetable-based guidance,
  /// shown only before the journey starts.
  Widget _leaveByLine(
      BuildContext context, TrainDetail detail, dynamic strings) {
    final first = detail.stops.first;
    final dep = first.departureTime ?? first.arrivalTime;
    if (dep == null) return const SizedBox.shrink();
    final parts = dep.split(':');
    if (parts.length < 2) return const SizedBox.shrink();
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return const SizedBox.shrink();
    final state = context.read<AppState>();
    final buffer = state.leaveBufferMin;
    var leaveMin = h * 60 + m - buffer;
    if (leaveMin < 0) leaveMin += 1440;
    final lh = (leaveMin ~/ 60).toString().padLeft(2, '0');
    final lm = (leaveMin % 60).toString().padLeft(2, '0');
    final leaveText =
        '${state.formatNumber(int.parse(lh)).padLeft(2, '০')}:${state.formatNumber(int.parse(lm)).padLeft(2, '০')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.gold500.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold500.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.directions_walk_rounded, color: AppColors.gold700),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${strings.get('leave_by')} $leaveText · ${first.station.nameBn} ${strings.get('planner_wait')} ${state.formatNumber(buffer)} ${strings.get('planner_minutes')}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statTile(
    BuildContext context,
    String label,
    String value,
    String? sub,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(
              sub,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  /// Tab 1 — full route: stop-by-stop timeline with scheduled AND
  /// expected times (expected = scheduled + current delay, only when
  /// a live report lets us compute the delay), passed / now /
  /// upcoming states, a collapsible "already passed" section, and a
  /// "ট্রেনে যান" button that scrolls to the live position.
  Widget _routeTab(
    BuildContext context,
    TrainDetail detail,
    JourneyProgress progress,
    dynamic strings,
    String lang,
  ) {
    final passedCount = progress.lastPassedIndex == null
        ? 0
        : progress.lastPassedIndex! + 1;
    final delay = progress.delayMinutes;

    return ListView(
      controller: _routeScrollController,
      padding: const EdgeInsets.all(16),
      children: [
        // Scenic spots on this route (curated, honest wording).
        ScenicSpotsCard(
          spots: scenicSpotsForRoute([
            for (final stop in detail.stops) ...[
              stop.station.slug,
              stop.station.nameEn,
            ],
          ]),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                strings.get('stops'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (progress.nextStopIndex != null)
              OutlinedButton.icon(
                onPressed: _jumpToTrain,
                icon: const Icon(Icons.my_location, size: 18),
                label: Text(strings.get('jump_to_train')),
              ),
          ],
        ),
        if (delay != null && delay != 0) ...[
          const SizedBox(height: 8),
          Text(
            strings.get('timeline_delay_note', {'n': '$delay'}),
            style: TextStyle(
              color: Colors.red.shade700,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (passedCount > 0)
          ExpansionTile(
            title: Text(
              strings.get('show_passed_stations', {'n': '$passedCount'}),
            ),
            children: [
              ...detail.stops
                  .where((stop) {
                    final index = detail.stops.indexOf(stop);
                    return progress.lastPassedIndex != null &&
                        index <= progress.lastPassedIndex!;
                  })
                  .map((stop) => _timelineTile(
                        context,
                        detail,
                        stop,
                        progress,
                        strings,
                        lang,
                      )),
            ],
          ),
        ...detail.stops.map((stop) {
          final index = detail.stops.indexOf(stop);
          final isPassed = progress.lastPassedIndex != null &&
              index <= progress.lastPassedIndex!;
          if (isPassed) return const SizedBox.shrink();
          return _timelineTile(
            context,
            detail,
            stop,
            progress,
            strings,
            lang,
            key: progress.nextStopIndex == index ? _nextStopKey : null,
          );
        }),
      ],
    );
  }

  /// Scrolls the route timeline to the train's current position
  /// (the next stop).
  void _jumpToTrain() {
    final target = _nextStopKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 500),
      alignment: 0.3,
    );
  }

  /// Expected time at a stop = scheduled time + current delay, only
  /// when a live report lets us compute the delay. Null otherwise —
  /// the tile then shows the scheduled time only.
  String? _expectedTime(TrainStop stop, JourneyProgress progress) {
    final delay = progress.delayMinutes;
    if (delay == null) return null;
    final scheduled = stopDateTime(stop, _journeyDate, useArrival: true) ??
        stopDateTime(stop, _journeyDate, useArrival: false);
    if (scheduled == null) return null;
    return DateFormat.Hm().format(scheduled.add(Duration(minutes: delay)));
  }

  Widget _timelineTile(
    BuildContext context,
    TrainDetail detail,
    TrainStop stop,
    JourneyProgress progress,
    dynamic strings,
    String lang, {
    Key? key,
  }) {
    final index = detail.stops.indexOf(stop);
    final passed = progress.lastPassedIndex != null &&
        index <= progress.lastPassedIndex!;
    final isNext = progress.nextStopIndex == index;
    final expected = _expectedTime(stop, progress);
    final scheduled = stop.arrivalTime ?? stop.departureTime;

    return Card(
      key: key,
      color: isNext
          ? Theme.of(context).colorScheme.primaryContainer
          : null,
      child: ListTile(
        leading: CircleAvatar(
          radius: 16,
          child: Text(context
              .read<AppState>()
              .formatNumber(stop.stopSequence)),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                stop.station.nameFor(lang),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isNext)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  strings.get('now'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (stop.arrivalTime != null)
                  '${strings.get('arrival')}: ${stop.arrivalTime}',
                if (stop.departureTime != null)
                  '${strings.get('departure')}: ${stop.departureTime}',
                if (stop.arrivalTime == null && stop.departureTime == null)
                  strings.get('stop_time_unverified'),
              ].join('  ·  '),
            ),
            if (expected != null && scheduled != null)
              Text(
                '${strings.get('expected_time')}: $expected',
                style: TextStyle(
                  color: (progress.delayMinutes ?? 0) > 0
                      ? Colors.red.shade700
                      : Colors.green.shade700,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        trailing: passed
            ? const Icon(Icons.check_circle, color: Colors.green)
            : isNext
                ? const Icon(Icons.navigation, color: Colors.blue)
                : null,
      ),
    );
  }

  /// Tab 2 — progress: big progress bar, stop/time details, recent
  /// delays, no-live notice and the share / alert actions.
  Widget _progressTab(
    BuildContext context,
    TrainDetail detail,
    JourneyProgress progress,
    dynamic strings,
    String lang,
    bool hasLive,
  ) {
    final appState = context.read<AppState>();
    final delays =
        context.watch<LiveReportStore>().delaysForTrain(widget.slug);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (hasLive) const LiveBadge() else _noLiveCard(strings),
        const SizedBox(height: 16),
        LinearProgressIndicator(
          value: progress.progressFraction,
          color: context.watch<AppState>().trainColor,
        ),
        const SizedBox(height: 8),
        Text(
          strings.get('stops_completed', {
            'done':
                '${progress.lastPassedIndex == null ? 0 : progress.lastPassedIndex! + 1}',
            'total': '${detail.stops.length}',
          }),
        ),
        if (progress.totalDistanceKm != null) ...[
          const SizedBox(height: 4),
          Text(
            strings.get('distance_remaining', {
              'distance':
                  '${(progress.totalDistanceKm! - (progress.distanceCoveredKm ?? 0)).toStringAsFixed(0)} ${strings.get('km')}',
            }),
          ),
        ],
        const SizedBox(height: 16),
        _infoRow(
          strings.get('next_stop'),
          progress.nextStop?.station.nameFor(lang) ?? '—',
        ),
        if (progress.nextStop != null) ...[
          _infoRow(
            strings.get('scheduled_time'),
            progress.nextStop!.arrivalTime ??
                progress.nextStop!.departureTime ??
                '—',
          ),
          if (progress.expectedArrivalNextStop != null)
            _infoRow(
              strings.get('expected_time'),
              context.read<AppState>().formatTimeOfDay(
                    progress.expectedArrivalNextStop!,
                  ),
            ),
        ],
        _infoRow(
          strings.get('delay'),
          _delayText(progress, strings),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.pushNamed(
                  context,
                  '/share',
                  arguments: widget.slug,
                ),
                icon: const Icon(Icons.share_location),
                label: Text(strings.get('im_inside_train')),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => Navigator.pushNamed(
                  context,
                  '/alerts',
                  arguments: widget.slug,
                ),
                icon: const Icon(Icons.notifications),
                label: Text(strings.get('set_alert')),
              ),
            ),
          ],
        ),
        if (delays.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            strings.get('delay_history'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          ...delays.take(5).map(
                (d) => ListTile(
                  leading: const Icon(Icons.schedule),
                  title: Text(d.stationNameFor(context.read<AppState>().language)),
                  trailing: Text(
                    d.delayMinutes == 0
                        ? strings.get('on_time')
                        : '${d.delayMinutes > 0 ? '+' : ''}${strings.get('minutes_short', {'n': appState.formatNumber(d.delayMinutes)})}',
                  ),
                ),
              ),
        ],
      ],
    );
  }

  Widget _noLiveCard(dynamic strings) {
    return Card(
      color: Colors.amber.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.get('no_live_data'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(strings.get('no_live_data_detail')),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
