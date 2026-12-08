import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/journey.dart';
import '../models/points.dart';
import '../models/scenic_spots.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import '../map/track_geometry.dart';
import '../services/alert_service.dart';
import '../services/api_service.dart';
import '../services/history_service.dart';
import '../services/journey_feel_data.dart';
import '../services/live_report_store.dart';
import '../services/local_data_service.dart';
import '../services/notification_settings_service.dart';
import '../services/points_service.dart';
// Prefixed: punctuality + GPS position math.
import '../services/punctuality_service.dart' as punct;
import '../services/push_notification_service.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/journey_share_button.dart';
import '../widgets/live_widgets.dart';
import '../widgets/position_source_badge.dart';
import '../widgets/premium.dart';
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

  // Live evidence (v2.18.0): GPS route position, effective delay
  // and ETA uncertainty, refreshed on every tick.
  bool _hasGps = false;
  DateTime? _gpsReportedAt;
  double? _gpsRouteKm;
  int? _effectiveDelay;
  TrackGeometry? _geometry;
  final punct.PunctualityService _punctuality = punct.PunctualityService();

  // Voice station announcements (AI voice, default off).
  bool _voiceOn = false;
  final FlutterTts _tts = FlutterTts();
  bool _ttsReady = false;
  int? _lastAnnouncedIndex;
  static const String _voiceAnnounceKey = 'voice_announce_enabled';

  String? _lastJourneyNotifBody;

  bool get _gpsValidated => _gpsRouteKm != null;

  // Route-validated GPS earns a single ETA time; anything else
  // shows the contract uncertainty as a range.
  int get _uncertainty => _gpsValidated
      ? 0
      : etaUncertaintyMinutes(
          gpsValidated: _gpsValidated,
          hasGps: _hasGps,
        );

  @override
  void initState() {
    super.initState();
    _journeyDate = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );
    _future = context.read<ApiService>().getTrainDetail(widget.slug);
    unawaited(_punctuality.load());
    unawaited(_loadVoicePreference());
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
    unawaited(_stopTts());
    _cancelJourneyNotification();
    super.dispose();
  }

  Future<void> _loadVoicePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() => _voiceOn = prefs.getBool(_voiceAnnounceKey) ?? false);
    } catch (_) {}
  }

  Future<void> _setVoiceOn(bool on, TrainDetail detail) async {
    setState(() => _voiceOn = on);
    if (!on) {
      _lastAnnouncedIndex = null;
      try {
        await _tts.stop();
      } catch (_) {}
    } else {
      _lastAnnouncedIndex = null;
      final progress = _progress;
      if (progress != null) _maybeAnnounce(detail, progress);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_voiceAnnounceKey, on);
    } catch (_) {}
  }

  Future<void> _stopTts() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  Future<void> _ensureTts() async {
    if (_ttsReady) return;
    try {
      await _tts.setLanguage('bn-BD');
      await _tts.setSpeechRate(0.45);
      await _tts.setPitch(0.9);
      _ttsReady = true;
    } catch (_) {
      _ttsReady = false;
    }
  }

  /// Speaks the next station (name + distance, Bangla, AI voice)
  /// once per station change. No-op while the toggle is off.
  void _maybeAnnounce(TrainDetail detail, JourneyProgress progress) {
    if (!_voiceOn || !mounted) return;
    final nextIndex = progress.nextStopIndex;
    final nextStop = progress.nextStop;
    if (nextIndex == null || nextStop == null) return;
    if (nextIndex == _lastAnnouncedIndex) return;
    _lastAnnouncedIndex = nextIndex;
    final name = nextStop.station.nameBn.isNotEmpty
        ? nextStop.station.nameBn
        : nextStop.station.nameEn;
    final km = distanceToNextKm(
      detail.stops,
      progress.lastPassedIndex,
      nextIndex,
    );
    final fmtNum = context.read<AppState>().formatNumber;
    final text = km == null
        ? 'পরের স্টেশন $name।'
        : 'পরের স্টেশন $name। আনুমানিক ${fmtNum(km.round())} কিলোমিটার দূরে।';
    unawaited(() async {
      await _ensureTts();
      if (!_ttsReady || !mounted || !_voiceOn) return;
      try {
        await _tts.speak(text);
      } catch (_) {}
    }());
  }

  /// Ongoing notification-bar status for this journey (next
  /// station + ETA). Silent no-op without notification permission.
  void _updateJourneyNotification(
    TrainDetail detail,
    JourneyProgress progress,
  ) {
    final strings = context.read<AppState>().strings;
    final lang = context.read<AppState>().language;
    final nextStop = progress.nextStop;
    if (nextStop == null) {
      // Journey finished: no ongoing status to show.
      _cancelJourneyNotification();
      return;
    }
    final eta = nextStopEta(
      stops: detail.stops,
      journeyDate: _journeyDate,
      progress: progress,
    );
    final body = strings.get('journey_notif_body', {
      'station': nextStop.station.nameFor(lang),
      'eta': eta == null ? strings.get('unknown_data') : _etaText(strings, eta),
    });
    if (body == _lastJourneyNotifBody) return;
    _lastJourneyNotifBody = body;
    PushNotificationService? push;
    try {
      push = context.read<PushNotificationService>();
    } on ProviderNotFoundException {
      return;
    }
    unawaited(push.showJourneyStatus(
      title: strings.get('journey_notif_title', {
        'train': '${detail.train.nameFor(lang)} (${detail.train.trainNumber})',
      }),
      body: body,
      trainSlug: widget.slug,
    ));
  }

  void _cancelJourneyNotification() {
    _lastJourneyNotifBody = null;
    try {
      unawaited(
        context.read<PushNotificationService>().cancelJourneyStatus(),
      );
    } on ProviderNotFoundException {
      // No push service in this tree (tests): nothing to cancel.
    }
  }

  /// ETA text with evidence label: single time when the GPS
  /// position is route-validated, a from–to range otherwise.
  String _etaText(dynamic strings, DateTime eta) {
    final appState = context.read<AppState>();
    final range = punct.etaRange(eta, _uncertainty);
    final basis = strings.get(
      _gpsValidated ? 'eta_live_basis' : 'eta_timetable_basis',
    ) as String;
    if (!range.isRange) {
      return '${appState.formatTimeOfDay(eta)} · $basis';
    }
    final between = strings.get('eta_between', {
      'from': appState.formatTimeOfDay(range.from),
      'to': appState.formatTimeOfDay(range.to),
    }) as String;
    return '$between · $basis';
  }

  Future<void> _tick() async {
    if (!mounted) return;
    final detail = await _future;
    if (detail.stops.isEmpty) return;
    try {
      final liveStatus =
          await context.read<ApiService>().getTrainLive(widget.slug);
      if (!mounted) return;
      final now = DateTime.now();
      final live = liveStatus.live;
      final hasGps = live != null && live.isActiveAt(now);
      // Rail geometry for route-validating the GPS position.
      if (_geometry == null) {
        try {
          final local = context.read<LocalDataService>();
          await local.ensureLoaded();
          _geometry = local.trackGeometry;
        } on ProviderNotFoundException {
          _geometry = null;
        } catch (_) {}
      }
      if (!mounted) return;
      final routeKm = hasGps
          ? punct.routeKmForPosition(
              stops: detail.stops,
              lat: live.lat,
              lng: live.lng,
              geometry: _geometry,
            )
          : null;
      final progress = JourneyProgress.compute(
        stops: detail.stops,
        journeyDate: _journeyDate,
        now: now,
        live: liveStatus.live,
      );
      final gpsDelay = delayMinutesFromGps(
        stops: detail.stops,
        journeyDate: _journeyDate,
        gpsRouteKm: routeKm,
        now: now,
      );
      final effectiveDelay = gpsDelay ?? progress.delayMinutes;
      setState(() {
        _progress = progress;
        _speedKmh = liveStatus.live?.speedKmh;
        _hasGps = hasGps;
        _gpsReportedAt = live?.reportedAt;
        _gpsRouteKm = routeKm;
        _effectiveDelay = effectiveDelay;
      });
      // Punctuality: one GPS-verified observation per day (the
      // store dedupes), recorded only from real GPS evidence.
      if (hasGps && effectiveDelay != null) {
        await _punctuality.record(
          trainSlug: widget.slug,
          delayMinutes: effectiveDelay,
          at: now,
        );
      }
      _maybeAnnounce(detail, progress);
      _updateJourneyNotification(detail, progress);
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
            settings: context.read<NotificationSettingsService>().settings,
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
      _hasGps = false;
      _gpsReportedAt = null;
      _gpsRouteKm = null;
      _effectiveDelay = null;
      _lastAnnouncedIndex = null;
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
            return const _JourneySkeleton();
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
              physics: _adaptivePhysics(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: AnimatedEntrance(
                      child: PhotoHeader(
                        imageAsset: BrPhotos.heroHardinge,
                        title: '${train.nameFor(lang)} (${train.trainNumber})',
                        subtitle: (train.origin != null &&
                                train.destination != null)
                            ? '${train.origin!.nameFor(lang)} → ${train.destination!.nameFor(lang)}'
                            : null,
                        caption: strings.get('photo_symbolic_caption'),
                        height: 170,
                        trailing: hasLive
                            ? Flexible(child: _tierBadge(onDark: true))
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: AnimatedEntrance(
                      index: 1,
                      child:
                          _statsCard(context, detail, progress, strings, lang),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // v2.18.1: Journey Feel entry for this journey's
                  // train (passenger-seat journey experience).
                  if (journeyFeelEligible(detail))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: AnimatedEntrance(
                        index: 2,
                        child: PremiumCard(
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  gradient: AppColors.goldGradient,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: const Icon(
                                  Icons.airline_seat_recline_normal,
                                  color: AppColors.green900,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      strings.get('journey_feel'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      strings.get('journey_feel_note'),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: () => Navigator.pushNamed(
                                  context,
                                  '/journey-feel',
                                  arguments: detail.train.slug,
                                ),
                                child: Text(
                                  strings.get('journey_feel_view'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (journeyFeelEligible(detail))
                    const SizedBox(height: 12),
                  // v2.0.9: journey share card (A) + offline timetable PDF (C).
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: AnimatedEntrance(
                      index: 2,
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
                  ),
                  const SizedBox(height: 12),
                  // v2.0.9: GPS station alarm for this journey's stops.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: AnimatedEntrance(
                      index: 3,
                      child: StationAlarmCard(
                        stations: [
                          for (final stop in detail.stops) stop.station,
                        ],
                        trainSlug: detail.train.slug,
                      ),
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
            : _etaText(strings, eta);

    final speedNum = _speedKmh ?? segmentSpeed;
    final originStop = detail.stops.first;
    final destStop = detail.stops.last;
    final delay = _effectiveDelay ?? progress.delayMinutes;
    final stopsDone = stopsCompleted(progress);
    final nextScheduled = progress.nextStop == null
        ? null
        : (progress.nextStop!.arrivalTime ?? progress.nextStop!.departureTime);

    // Stop positions for the progress ticks: distance-based
    // when the timetable distances are verified, stop-index
    // based otherwise (the basis line labels which).
    final totalKm = progress.totalDistanceKm;
    final stationFractions = <double>[
      for (var i = 0; i < detail.stops.length; i++)
        if (totalKm != null &&
            totalKm > 0 &&
            detail.stops[i].distanceKm != null)
          (detail.stops[i].distanceKm! / totalKm).clamp(0.0, 1.0)
        else if (detail.stops.length > 1)
          i / (detail.stops.length - 1),
    ];

    return PremiumCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Gradient hero strip: source/age/reliability/sharer
          // badge row, journey percent and the animated progress
          // track with the train at its head.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            decoration: const BoxDecoration(
              gradient: AppColors.heroGradient,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _tierBadge(onDark: true)),
                    const SizedBox(width: 8),
                    Text(
                      '${fmtNum(percent)}%',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.gold300,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedJourneyProgress(
                  fraction: progress.progressFraction,
                  stationFractions: stationFractions,
                  live: hasLive,
                  color: context.read<AppState>().trainColor,
                  startLabel: '${originStop.station.nameFor(lang)}'
                      '${originStop.departureTime != null ? ' ${originStop.departureTime}' : ''}',
                  endLabel: '${destStop.station.nameFor(lang)}'
                      '${destStop.arrivalTime != null ? ' ${destStop.arrivalTime}' : ''}',
                  centerLabel: basisText,
                ),
                const SizedBox(height: 12),
                if (progress.lastPassedIndex == null &&
                    detail.stops.isNotEmpty) ...[
                  _leaveByLine(context, detail, strings),
                  const SizedBox(height: 12),
                ],
                if (progress.nextStop != null && etaText != null) ...[
                  EtaRangeCard(
                    headerLabel: strings.get('next_stop'),
                    stationName: progress.nextStop!.station.nameFor(lang),
                    etaRangeText: etaText,
                    scheduledText: nextScheduled == null
                        ? null
                        : '${strings.get('scheduled_time')}: $nextScheduled',
                    remainingText: toNext == null
                        ? strings.get('not_verified')
                        : strings.get('km_to_go', {
                            'n': fmtNum(toNext.round()),
                          }),
                    sourceBadge: _tierBadge(),
                  ),
                  const SizedBox(height: 12),
                ],
                LayoutBuilder(
                  builder: (context, constraints) {
                    // Large type / narrow screens stack the gauge
                    // above the tiles so nothing overflows.
                    final stack = constraints.maxWidth < 360 ||
                        MediaQuery.textScalerOf(context).scale(1) > 1.35;
                    final gauge = Container(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                      decoration: BoxDecoration(
                        color:
                            Theme.of(context).colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            strings.get('current_speed'),
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                            maxLines: 2,
                            textAlign: TextAlign.center,
                          ),
                          SpeedGauge(
                            speedKmh: speedNum,
                            size: stack ? 168 : 128,
                            unitLabel: strings.get('kmh'),
                            basisLabel: speedBasis,
                            unknownLabel: speedValue,
                            formatSpeed: (v) => fmtNum(v.round()),
                          ),
                        ],
                      ),
                    );
                    final side = Column(
                      children: [
                        _statTile(
                          context,
                          strings.get('next_stop'),
                          progress.nextStop?.station.nameFor(lang) ?? '—',
                          toNext == null
                              ? strings.get('not_verified')
                              : '${fmtNum(toNext.round())} '
                                  '${strings.get('km')}',
                          icon: Icons.signpost_outlined,
                        ),
                        const SizedBox(height: 10),
                        _statTile(
                          context,
                          strings.get('delay'),
                          _delayText(progress, strings),
                          null,
                          icon: Icons.schedule_rounded,
                          valueColor: delay == null
                              ? null
                              : delay > 0
                                  ? Colors.red.shade700
                                  : AppColors.green700,
                        ),
                      ],
                    );
                    if (stack) {
                      return Column(
                        children: [
                          gauge,
                          const SizedBox(height: 10),
                          side,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 4, child: gauge),
                        const SizedBox(width: 12),
                        Expanded(flex: 5, child: side),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _statTile(
                        context,
                        strings.get('remaining_distance'),
                        remaining == null
                            ? strings.get('not_verified')
                            : '${fmtNum(remaining.round())} '
                                '${strings.get('km')}',
                        null,
                        icon: Icons.route_outlined,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _statTile(
                        context,
                        strings.get('stops'),
                        '${fmtNum(stopsDone.done)} / '
                        '${fmtNum(stopsDone.total)}',
                        null,
                        icon: Icons.train_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                // Voice station announcements (AI voice, default off).
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.record_voice_over_outlined),
                  title: Text(strings.get('voice_announce')),
                  subtitle: Text(
                    '${strings.get('ai_voice_label')} · '
                    '${strings.get('voice_announce_note')}',
                  ),
                  value: _voiceOn,
                  onChanged: (on) => _setVoiceOn(on, detail),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Source tier badge (tier + age/basis + sharer count) for the
  /// current live evidence.
  Widget _tierBadge({bool onDark = false}) {
    return SourceTierBadge(
      slug: widget.slug,
      hasGps: _hasGps,
      routeValidated: _gpsValidated,
      reportedAt: _gpsReportedAt,
      onDark: onDark,
    );
  }

  String _delayText(JourneyProgress progress, dynamic strings) {
    final delay = _effectiveDelay ?? progress.delayMinutes;
    if (delay == null) return strings.get('unknown_data');
    if (delay == 0) return strings.get('on_time');
    if (delay < 0) return strings.get('minutes_early', {'n': '${-delay}'});
    return strings.get('approx_delay_minutes', {'n': '$delay'});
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
    String? sub, {
    IconData? icon,
    Color? valueColor,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 20, color: AppColors.gold300),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15.5,
                    color: valueColor,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (sub != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    sub,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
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
    final passedCount =
        progress.lastPassedIndex == null ? 0 : progress.lastPassedIndex! + 1;
    final delay = progress.delayMinutes;

    return ListView(
      controller: _routeScrollController,
      physics: _adaptivePhysics(context),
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
        // "সামনে কোন স্টেশন": remaining stations with km to go
        // and ETA ranges (v2.18.0).
        _stationsAheadCard(context, detail, progress, strings, lang),
        const SizedBox(height: 8),
        if (passedCount > 0)
          ExpansionTile(
            title: Text(
              strings.get('show_passed_stations', {'n': '$passedCount'}),
            ),
            children: [
              ...detail.stops.where((stop) {
                final index = detail.stops.indexOf(stop);
                return progress.lastPassedIndex != null &&
                    index <= progress.lastPassedIndex!;
              }).map((stop) => _timelineTile(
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

  /// "সামনে কোন স্টেশন" (v2.18.0): every remaining station to
  /// the destination with km to go and an ETA range. Distances
  /// come from verified timetable distances (GPS route-km when
  /// available, else the last passed stop); unknown distances say
  /// "যাচাই বাকি" — never invented. Passed stations live in the
  /// collapsible, dimmed section below.
  Widget _stationsAheadCard(
    BuildContext context,
    TrainDetail detail,
    JourneyProgress progress,
    dynamic strings,
    String lang,
  ) {
    final stops = detail.stops;
    final startIndex =
        progress.nextStopIndex ?? (progress.isFinished ? stops.length : 0);
    if (startIndex >= stops.length) return const SizedBox.shrink();

    double? currentKm = _gpsRouteKm;
    if (currentKm == null) {
      final lastPassed = progress.lastPassedIndex;
      if (lastPassed != null) {
        currentKm = stops[lastPassed].distanceKm;
      } else {
        currentKm = stops.first.distanceKm;
      }
    }
    final delay = _effectiveDelay ?? progress.delayMinutes ?? 0;
    final fmtNum = context.read<AppState>().formatNumber;

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: strings.get('stations_ahead'),
            subtitle: strings.get('stops_completed', {
              'done': fmtNum(startIndex),
              'total': fmtNum(stops.length),
            }),
          ),
          AnimatedEntrance(
            child: StationTimeline(
              nextBadgeLabel: strings.get('next_stop'),
              stations: [
                for (var i = startIndex; i < stops.length; i++)
                  TimelineStation(
                    name: stops[i].station.nameFor(lang),
                    distanceText:
                        (stops[i].distanceKm != null && currentKm != null)
                            ? strings.get('km_to_go', {
                                'n': fmtNum(
                                  (stops[i].distanceKm! - currentKm)
                                      .clamp(0.0, double.infinity)
                                      .round(),
                                ),
                              })
                            : strings.get('not_verified'),
                    etaText: _aheadEtaText(stops[i], delay, strings),
                    timeText: stops[i].arrivalTime == null &&
                            stops[i].departureTime == null
                        ? null
                        : [
                            if (stops[i].arrivalTime != null)
                              '${strings.get('arrival')}: '
                                  '${stops[i].arrivalTime}',
                            if (stops[i].departureTime != null)
                              '${strings.get('departure')}: '
                                  '${stops[i].departureTime}',
                          ].join('  ·  '),
                    state: i == progress.nextStopIndex
                        ? TimelineStationState.next
                        : TimelineStationState.upcoming,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _aheadEtaText(TrainStop stop, int delay, dynamic strings) {
    final scheduled = stopDateTime(stop, _journeyDate, useArrival: true) ??
        stopDateTime(stop, _journeyDate, useArrival: false);
    if (scheduled == null) return strings.get('stop_time_unverified');
    return _etaText(strings, scheduled.add(Duration(minutes: delay)));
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
  /// when a live report lets us compute the delay. Shown as a
  /// from–to range unless the GPS position is route-validated.
  /// Null otherwise — the tile then shows the scheduled time only.
  String? _expectedTime(TrainStop stop, JourneyProgress progress) {
    final delay = _effectiveDelay ?? progress.delayMinutes;
    if (delay == null) return null;
    final scheduled = stopDateTime(stop, _journeyDate, useArrival: true) ??
        stopDateTime(stop, _journeyDate, useArrival: false);
    if (scheduled == null) return null;
    final eta = scheduled.add(Duration(minutes: delay));
    final appState = context.read<AppState>();
    final range = punct.etaRange(eta, _uncertainty);
    if (!range.isRange) return appState.formatTimeOfDay(eta);
    return '${appState.formatTimeOfDay(range.from)}–'
        '${appState.formatTimeOfDay(range.to)}';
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
    final passed =
        progress.lastPassedIndex != null && index <= progress.lastPassedIndex!;
    final isNext = progress.nextStopIndex == index;
    final expected = _expectedTime(stop, progress);
    final scheduled = stop.arrivalTime ?? stop.departureTime;

    // Passed stations render dimmed so the road ahead stands out.
    final scheme = Theme.of(context).colorScheme;
    return Opacity(
      opacity: passed ? 0.55 : 1,
      child: Container(
        key: key,
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          gradient: isNext ? AppColors.heroGradient : null,
          color: isNext ? null : scheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isNext
                ? AppColors.gold500.withValues(alpha: 0.65)
                : scheme.outlineVariant,
          ),
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ListTile(
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: isNext ? AppColors.goldGradient : null,
              color: isNext ? null : scheme.primaryContainer,
              shape: BoxShape.circle,
              border: Border.all(
                color: isNext ? AppColors.gold600 : scheme.outlineVariant,
              ),
            ),
            alignment: Alignment.center,
            child: passed
                ? const Icon(
                    Icons.check_rounded,
                    size: 19,
                    color: AppColors.green700,
                  )
                : Text(
                    context.read<AppState>().formatNumber(stop.stopSequence),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: isNext ? AppColors.green900 : null,
                    ),
                  ),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  stop.station.nameFor(lang),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: isNext ? Colors.white : null,
                  ),
                ),
              ),
              if (isNext)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    gradient: AppColors.goldGradient,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    strings.get('now'),
                    style: const TextStyle(
                      color: AppColors.green900,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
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
                style: TextStyle(
                  color: isNext ? Colors.white.withValues(alpha: 0.88) : null,
                ),
              ),
              if (expected != null && scheduled != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    '${strings.get('expected_time')}: $expected',
                    style: TextStyle(
                      color: isNext
                          ? AppColors.gold300
                          : (progress.delayMinutes ?? 0) > 0
                              ? Colors.red.shade700
                              : Colors.green.shade700,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          trailing: isNext
              ? const Icon(
                  Icons.navigation_rounded,
                  color: AppColors.gold300,
                )
              : null,
        ),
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
    final delays = context.watch<LiveReportStore>().delaysForTrain(widget.slug);

    return ListView(
      physics: _adaptivePhysics(context),
      padding: const EdgeInsets.all(16),
      children: [
        AnimatedEntrance(child: _tierBadge()),
        if (!hasLive) ...[
          const SizedBox(height: 12),
          AnimatedEntrance(index: 1, child: _noLiveCard(strings)),
        ],
        const SizedBox(height: 16),
        AnimatedEntrance(
          index: 2,
          child: AnimatedJourneyProgress(
            fraction: progress.progressFraction,
            live: hasLive,
            color: context.read<AppState>().trainColor,
            startLabel: detail.stops.first.station.nameFor(lang),
            endLabel: detail.stops.last.station.nameFor(lang),
          ),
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
          if (nextStopEta(
                stops: detail.stops,
                journeyDate: _journeyDate,
                progress: progress,
              ) !=
              null)
            _infoRow(
              strings.get('expected_time'),
              _etaText(
                strings,
                nextStopEta(
                  stops: detail.stops,
                  journeyDate: _journeyDate,
                  progress: progress,
                )!,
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
                (d) => PremiumCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        color: AppColors.green700,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          d.stationNameFor(
                            context.read<AppState>().language,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        d.delayMinutes == 0
                            ? strings.get('on_time')
                            : '${d.delayMinutes > 0 ? '+' : ''}${strings.get('minutes_short', {
                                    'n': appState.formatNumber(d.delayMinutes)
                                  })}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: d.delayMinutes > 0
                              ? Colors.red.shade700
                              : AppColors.green700,
                        ),
                      ),
                    ],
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
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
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

/// Shimmer skeleton while the journey detail loads.
class _JourneySkeleton extends StatelessWidget {
  const _JourneySkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: _adaptivePhysics(context),
      padding: const EdgeInsets.all(16),
      children: const [
        ShimmerBox(height: 170, radius: 24),
        SizedBox(height: 14),
        PremiumCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ShimmerBox(height: 18, width: 200),
              SizedBox(height: 14),
              ShimmerBox(height: 12),
              SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: ShimmerBox(height: 64, radius: 16)),
                  SizedBox(width: 10),
                  Expanded(child: ShimmerBox(height: 64, radius: 16)),
                ],
              ),
              SizedBox(height: 10),
              ShimmerBox(height: 64, radius: 16),
            ],
          ),
        ),
        SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: ShimmerBox(height: 52, radius: 16)),
            SizedBox(width: 12),
            Expanded(child: ShimmerBox(height: 52, radius: 16)),
          ],
        ),
      ],
    );
  }
}
