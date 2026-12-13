import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/app_strings.dart';
import '../map/track_geometry.dart';
import '../models/coach_formation.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/scenic_spots.dart';
import '../models/station.dart';
import '../models/station_event.dart';
import '../models/train.dart';
import '../models/train_history.dart';
import '../providers/app_state.dart';
import '../models/experience.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../services/chat_service.dart';
import '../services/crowding_service.dart';
import '../services/favourites_service.dart';
import '../services/live_report_store.dart';
import '../services/passenger_gps_logic.dart';
import '../services/journey_feel_data.dart';
import '../services/ride_3d_web_data.dart';
import '../services/local_data_service.dart';
// Prefixed: punctuality + GPS position math.
import '../services/punctuality_service.dart' as punct;
import '../services/smart_alert_service.dart';
import '../services/vote_service.dart';
import '../widgets/crowd_card.dart';
import '../widgets/delay_prediction_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/fare_label.dart';
import '../widgets/food_menu_card.dart';
import '../widgets/passenger_gps_badge.dart';
import '../widgets/photo_report_card.dart';
import '../widgets/position_source_badge.dart';
import '../widgets/position_vote_row.dart';
import '../widgets/coach_position_guide.dart';
import '../widgets/rating_card.dart';
import '../widgets/scenic_spots_card.dart';
import '../widgets/seat_map_card.dart';
import '../widgets/train_history_card.dart';
import '../widgets/trip_budget_card.dart';
import '../widgets/vote_card.dart';
import '../widgets/live_widgets.dart';
import '../widgets/premium.dart';
import '../widgets/weather_card.dart';
import 'diary_screen.dart';

/// Train detail page.
///
/// When the train has no schedule, shows exactly "Schedule not available
/// yet" and no times or fares. When a schedule exists, shows the
/// "Timetable last checked" line with its source.
///
/// v2.0.4 live header: delay, speed, km to go, source badge
/// ("যাত্রীর GPS" + report age only when a live GPS report exists,
/// otherwise "আনুমানিক"),
/// progress bar with origin/destination + times, and the current
/// location as the nearest verified station to the live GPS point
/// (approximate, labelled — never invented). Three tabs below:
/// স্টপ (stops, fares, votes, crowding, ratings), 3D (opens the 3D
/// ride) and চ্যাট (recent messages, opens the train chat).
/// "আমি এই ট্রেনে আছি" shares GPS; "স্টেশনে আছি?" reports the train's
/// arrival/departure at a station (3-report majority rule, same as
/// votes); "আমাকে জানান" opens the alert setup (4 alert types).
class TrainDetailScreen extends StatefulWidget {
  const TrainDetailScreen({super.key, required this.slug});

  final String slug;

  @override
  State<TrainDetailScreen> createState() => _TrainDetailScreenState();
}

class _TrainDetailScreenState extends State<TrainDetailScreen> {
  late Future<TrainDetail> _future;
  TrainLiveStatus? _liveStatus;
  LiveReportStore? _store;
  bool _liveLoadInFlight = false;
  Station? _nearestStation;
  double? _nearestStationKm;
  int? _selectedCoach;

  // Rail geometry + assembled track for segment distances and
  // GPS route validation (v2.18.0).
  TrackGeometry? _geometry;
  AssembledTrack? _track;
  List<double>? _trackCumulative;

  // GPS evidence for the live header (v2.18.0).
  double? _gpsRouteKm;
  int? _effectiveDelay;
  final punct.PunctualityService _punctuality = punct.PunctualityService();

  bool get _gpsValidated => _gpsRouteKm != null;

  /// Shareable website link for this train (trip share).
  String _shareLink(TrainDetail detail) =>
      'https://amadertrain.site.je/train.php?train=${detail.train.trainNumber}';

  Future<void> _shareTrip(
    BuildContext context,
    TrainDetail detail,
    AppStrings strings,
    String lang,
  ) async {
    final text = strings.get('share_trip_text', {
      'name': detail.train.nameFor(lang),
      'number': detail.train.trainNumber,
      'link': _shareLink(detail),
    });
    try {
      await SharePlus.instance.share(
        ShareParams(text: text, subject: strings.get('share_trip')),
      );
    } catch (_) {
      // Share sheet unavailable: fall back to the clipboard so the
      // button is never dead.
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.get('share_copied'))),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _future = context.read<ApiService>().getTrainDetail(widget.slug);
    // RTDB passenger-GPS merges land in the store; refresh the
    // live header when this train gains a newer GPS report.
    try {
      _store = context.read<LiveReportStore>();
    } on ProviderNotFoundException {
      _store = null;
    }
    _store?.addListener(_onStoreChanged);
    _punctuality.addListener(_onPunctualityChanged);
    unawaited(_punctuality.load());
    unawaited(_loadGeometryAndTrack());
    _loadLive();
  }

  void _onPunctualityChanged() {
    if (mounted) setState(() {});
  }

  /// Loads rail geometry and assembles this train's track once
  /// the detail arrives (segment distances + GPS validation).
  Future<void> _loadGeometryAndTrack() async {
    try {
      final detail = await _future;
      final local = context.read<LocalDataService>();
      await local.ensureLoaded();
      if (!mounted) return;
      final track = assembleTrack(detail.stops, local.trackGeometry);
      setState(() {
        _geometry = local.trackGeometry;
        _track = track;
        _trackCumulative =
            track.isUsable ? punct.trackCumulativeKm(track) : null;
      });
    } catch (_) {
      // Geometry unavailable: segment distances fall back to
      // timetable distances or "—".
    }
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    _punctuality.removeListener(_onPunctualityChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (!mounted || _liveLoadInFlight) return;
    final report = _store?.reportFor(widget.slug);
    final currentAt = _liveStatus?.live?.reportedAt;
    final reportAt = report?.position.reportedAt;
    final gained =
        reportAt != null && (currentAt == null || reportAt.isAfter(currentAt));
    final lost = report == null && _liveStatus?.live != null;
    if (gained || lost) _loadLive();
  }

  Future<void> _loadLive() async {
    if (_liveLoadInFlight) return;
    _liveLoadInFlight = true;
    try {
      await _loadLiveInner();
    } finally {
      _liveLoadInFlight = false;
    }
  }

  Future<void> _loadLiveInner() async {
    try {
      final liveStatus =
          await context.read<ApiService>().getTrainLive(widget.slug);
      Station? nearest;
      double? nearestKm;
      final live = liveStatus.live;
      if (live != null) {
        final local = context.read<LocalDataService>();
        final stations = await local.searchStations();
        for (final station in stations) {
          if (!station.hasCoordinates) continue;
          final km = haversineKm(
            live.lat,
            live.lng,
            station.lat!,
            station.lng!,
          );
          if (nearestKm == null || km < nearestKm) {
            nearestKm = km;
            nearest = station;
          }
        }
      }
      if (!mounted) return;
      // GPS evidence (v2.18.0): route-validate the GPS position,
      // derive the effective delay, and record a punctuality
      // observation (one per day — the store dedupes).
      double? routeKm;
      int? effectiveDelay;
      if (live != null && live.isActiveAt(DateTime.now())) {
        try {
          final detail = await _future;
          if (detail.stops.isNotEmpty) {
            routeKm = punct.routeKmForPosition(
              stops: detail.stops,
              lat: live.lat,
              lng: live.lng,
              geometry: _geometry,
            );
            final journeyDate = _journeyDateFor(detail.stops, live);
            final gpsDelay = delayMinutesFromGps(
              stops: detail.stops,
              journeyDate: journeyDate,
              gpsRouteKm: routeKm,
              now: DateTime.now(),
            );
            final progress = JourneyProgress.compute(
              stops: detail.stops,
              journeyDate: journeyDate,
              now: DateTime.now(),
              live: live,
            );
            effectiveDelay = gpsDelay ?? progress.delayMinutes;
            if (effectiveDelay != null) {
              await _punctuality.record(
                trainSlug: widget.slug,
                delayMinutes: effectiveDelay,
              );
            }
          }
        } catch (_) {
          // Detail unavailable: keep the timetable-only header.
        }
      }
      if (!mounted) return;
      setState(() {
        _liveStatus = liveStatus;
        _nearestStation = nearest;
        _nearestStationKm = nearestKm;
        _gpsRouteKm = routeKm;
        _effectiveDelay = effectiveDelay;
      });
    } catch (_) {
      // Offline: the timetable detail still works.
    }
  }

  /// Journey date for a live train (overnight journeys may have
  /// started yesterday; the en-route date wins).
  DateTime _journeyDateFor(List<TrainStop> stops, LivePosition live) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (final base in <DateTime>[
      today.subtract(const Duration(days: 1)),
      today,
    ]) {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: base,
        now: now,
        live: live,
      );
      if (!progress.isNotStarted && !progress.isFinished) return base;
    }
    return today;
  }

  /// ETA text with evidence label (range unless GPS-validated).
  String _etaText(AppStrings strings, DateTime eta, bool hasGps) {
    final appState = context.read<AppState>();
    final range = punct.etaRange(
      eta,
      // Route-validated GPS earns a single ETA time.
      _gpsValidated
          ? 0
          : etaUncertaintyMinutes(
              gpsValidated: _gpsValidated,
              hasGps: hasGps,
            ),
    );
    final basis = strings.get(
      _gpsValidated ? 'eta_live_basis' : 'eta_timetable_basis',
    );
    if (!range.isRange) {
      return '${appState.formatTimeOfDay(eta)} · $basis';
    }
    final between = strings.get('eta_between', {
      'from': appState.formatTimeOfDay(range.from),
      'to': appState.formatTimeOfDay(range.to),
    });
    return '$between · $basis';
  }

  void _reload() {
    setState(() {
      _future = context.read<ApiService>().getTrainDetail(widget.slug);
    });
    _loadLive();
  }

  String _formatDate(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final language = context.read<AppState>().language;
    return DateFormat.yMMMMd(language == 'bn' ? 'bn' : 'en_US').format(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('trains'))),
      body: FutureBuilder<TrainDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const _TrainDetailSkeleton();
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: _errorMessage(snapshot.error, strings),
              onRetry: _reload,
            );
          }
          final detail = snapshot.data;
          if (detail == null) {
            return EmptyState(
              icon: Icons.train,
              title: strings.get('no_results'),
              message: strings.get('no_results_detail'),
            );
          }
          return _buildDetail(context, detail, strings, lang);
        },
      ),
    );
  }

  Widget _buildDetail(
    BuildContext context,
    TrainDetail detail,
    AppStrings strings,
    String lang,
  ) {
    final train = detail.train;
    final origin = train.origin?.nameFor(lang);
    final destination = train.destination?.nameFor(lang);
    final favourites = context.watch<FavouritesService>();
    final isFavourite = favourites.isTrainFavourite(train.slug);
    final live = _liveStatus?.live;
    final hasLive = live != null && live.isActiveAt(DateTime.now());
    final progress = detail.stops.isEmpty
        ? null
        : JourneyProgress.compute(
            stops: detail.stops,
            journeyDate: DateTime.now(),
            now: DateTime.now(),
            live: hasLive ? live : null,
          );

    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                PhotoHeader(
                  imageAsset: BrPhotos.forTrainType(train.trainType),
                  title: '${train.nameFor(lang)} (${train.trainNumber})',
                  subtitle: (origin != null && destination != null)
                      ? '$origin → $destination'
                      : null,
                  caption: strings.get('photo_symbolic_caption'),
                  height: 200,
                  trailing: hasLive
                      ? ReliabilityBadge(
                          // A fresh PHP live report is passenger GPS
                          // even when the store has no merged entry
                          // yet (tier estimate): never label it
                          // estimate here while the live card below
                          // shows GPS source + age.
                          tier: switch (_store?.tierFor(train.slug)) {
                            null ||
                            ReliabilityTier.estimate =>
                              ReliabilityTier.singleReport,
                            final tier => tier,
                          },
                        )
                      : null,
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.share),
                      tooltip: strings.get('share_trip'),
                      onPressed: () =>
                          _shareTrip(context, detail, strings, lang),
                    ),
                    IconButton(
                      icon: Icon(
                        isFavourite ? Icons.favorite : Icons.favorite_border,
                        color: isFavourite ? Colors.red : null,
                      ),
                      tooltip: isFavourite
                          ? strings.get('remove_favourite')
                          : strings.get('add_favourite'),
                      onPressed: () => favourites.toggleTrain(train.slug),
                    ),
                  ],
                ),
                if (train.trainType != null && train.trainType!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(train.trainType!),
                ],
                if (origin != null && destination != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.route, size: 18),
                      const SizedBox(width: 6),
                      Expanded(child: Text('$origin → $destination')),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.event_busy, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            train.offDay != null && train.offDay!.isNotEmpty
                                ? strings.get('off_day_badge', {
                                    'day': strings.weekdayLabel(train.offDay),
                                  })
                                : strings.get('no_off_day'),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (train.offDay != null &&
                              train.offDay!.toLowerCase() ==
                                  const [
                                    'monday',
                                    'tuesday',
                                    'wednesday',
                                    'thursday',
                                    'friday',
                                    'saturday',
                                    'sunday',
                                  ][DateTime.now().weekday - 1])
                            Text(
                              strings.get('off_today_badge'),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (detail.scheduleAvailable && progress != null) ...[
                  const SizedBox(height: 16),
                  _liveStatusCard(
                    context,
                    detail,
                    progress,
                    hasLive,
                    live,
                    strings,
                    lang,
                  ),
                  if (_liveStatus?.fromCache == true &&
                      _liveStatus?.cachedAt != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.history, size: 16),
                        const SizedBox(width: 6),
                        Text(
                          strings.get('last_updated', {
                            'date': context
                                .read<AppState>()
                                .formatTimeOfDay(_liveStatus!.cachedAt!),
                          }),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _actionChip(
                      context,
                      Icons.share_location,
                      strings.get('im_inside_train'),
                      () => Navigator.pushNamed(
                        context,
                        '/share',
                        arguments: train.slug,
                      ),
                    ),
                    _actionChip(
                      context,
                      Icons.location_on,
                      strings.get('at_station'),
                      () => _showStationReportDialog(context, detail, strings),
                    ),
                    _actionChip(
                      context,
                      Icons.notifications,
                      strings.get('notify_me'),
                      () => Navigator.pushNamed(
                        context,
                        '/alerts',
                        arguments: train.slug,
                      ),
                    ),
                    _actionChip(
                      context,
                      Icons.share,
                      strings.get('share_trip'),
                      () => _shareTrip(context, detail, strings, lang),
                    ),
                  ],
                ),
                // Coach position + platform guidance (typical
                // formation, labelled — never presented as verified
                // per-train data).
                const SizedBox(height: 16),
                Builder(
                  builder: (context) {
                    final formation = formationForTrainType(train.trainType);
                    final crowdHint = context
                        .watch<CrowdingService>()
                        .zoneHint(train.slug, formation);
                    final smartAlerts = context.watch<SmartAlertService>();
                    final history = historyForTrain(
                      nameEn: train.nameEn,
                      nameBn: train.nameBn,
                      slug: train.slug,
                    );
                    final scenic = scenicSpotsForRoute([
                      for (final stop in detail.stops) ...[
                        stop.station.slug,
                        stop.station.nameEn,
                      ],
                    ]);
                    return Column(
                      children: [
                        CoachPositionGuide(
                          trainType: train.trainType,
                          strings: strings,
                          trainColor: context.read<AppState>().trainColor,
                          selectedLetter: _selectedCoach == null ||
                                  _selectedCoach! < 0 ||
                                  _selectedCoach! >= formation.length
                              ? null
                              : formation[_selectedCoach!].letter,
                          onSelected: (letter) => setState(() {
                            final index = letter == null
                                ? -1
                                : coachIndexForLetter(formation, letter);
                            _selectedCoach = index < 0 ? null : index;
                          }),
                        ),
                        const SizedBox(height: 8),
                        // Coach crowd hint from real reports only.
                        Row(
                          children: [
                            const Icon(Icons.groups_outlined, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                crowdHint.sufficient
                                    ? strings.get(crowdHint.hintKey, {
                                        'count': context
                                            .read<AppState>()
                                            .formatNumber(
                                                crowdHint.reportCount),
                                      })
                                    : strings.get(crowdHint.hintKey),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const SizedBox(height: 12),
                        const SeatMapCard(),
                        const SizedBox(height: 12),
                        TripBudgetCard(detail: detail),
                        const SizedBox(height: 12),
                        FoodMenuCard(trainType: train.trainType),
                        if (train.destination != null) ...[
                          const SizedBox(height: 12),
                          WeatherCard(station: train.destination!),
                        ],
                        if (scenic.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          ScenicSpotsCard(spots: scenic),
                        ],
                        if (history != null) ...[
                          const SizedBox(height: 12),
                          TrainHistoryCard(history: history),
                        ],
                        const SizedBox(height: 12),
                        Card(
                          child: SwitchListTile(
                            secondary:
                                const Icon(Icons.notifications_active_outlined),
                            title: Text(strings.get('smart_alert_title')),
                            subtitle: Text(strings.get('smart_alert_note')),
                            value: smartAlerts.isEnabled(train.slug),
                            onChanged: (enabled) async {
                              if (enabled &&
                                  !favourites.isTrainFavourite(train.slug)) {
                                await favourites.toggleTrain(train.slug);
                              }
                              await smartAlerts.setEnabled(
                                train.slug,
                                enabled,
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.auto_stories_outlined),
                            label: Text(strings.get('diary_add')),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DiaryEditScreen(
                                  prefillTrainSlug: train.slug,
                                  prefillTrainLabel: '${train.nameFor(lang)} '
                                      '(${train.trainNumber})',
                                  prefillFrom: origin,
                                  prefillTo: destination,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _actionChip(
                      context,
                      Icons.route,
                      strings.get('follow_journey'),
                      () => Navigator.pushNamed(
                        context,
                        '/journey',
                        arguments: train.slug,
                      ),
                    ),
                    _actionChip(
                      context,
                      Icons.view_in_ar,
                      strings.get('ride_3d'),
                      () => Navigator.pushNamed(
                        context,
                        '/ride-3d',
                        arguments: train.slug,
                      ),
                    ),
                    if (ride3dWebEligible(detail))
                      _actionChip(
                        context,
                        Icons.threed_rotation,
                        strings.get('ride_3d_web'),
                        () => Navigator.pushNamed(
                          context,
                          '/ride-3d-web',
                          arguments: train.slug,
                        ),
                      ),
                    _actionChip(
                      context,
                      Icons.message,
                      strings.get('msg'),
                      () => Navigator.pushNamed(
                        context,
                        '/chat',
                        arguments: <String, String?>{
                          'channelId': train.slug,
                          'title':
                              '${train.nameFor(lang)} (${train.trainNumber})',
                        },
                      ),
                    ),
                    _actionChip(
                      context,
                      Icons.search,
                      strings.get('lost_found'),
                      () => Navigator.pushNamed(
                        context,
                        '/lost-found',
                        arguments: train.slug,
                      ),
                    ),
                    _actionChip(
                      context,
                      Icons.schedule,
                      strings.get('delay_history'),
                      () => Navigator.pushNamed(
                        context,
                        '/delay-history',
                        arguments: train.slug,
                      ),
                    ),
                  ],
                ),
                if (!detail.scheduleAvailable) ...[
                  const SizedBox(height: 16),
                  Card(
                    color: Colors.orange.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.schedule,
                                  color: Colors.orange.shade800),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.scheduleNotAvailable,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Colors.orange.shade900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            strings.get('schedule_not_available_detail'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 8),
                  Text(
                    train.scheduleUpdatedAt != null &&
                            train.scheduleUpdatedAt!.isNotEmpty
                        ? strings.get('timetable_last_checked', {
                            'date': _formatDate(train.scheduleUpdatedAt),
                            'name': train.sourceName ?? strings.get('unknown'),
                          })
                        : strings.get('timetable_last_checked_no_date', {
                            'name': train.sourceName ?? strings.get('unknown')
                          }),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.grey.shade700,
                        ),
                  ),
                ],
              ],
            ),
          ),
          if (detail.scheduleAvailable) ...[
            TabBar(
              tabs: [
                Tab(text: strings.get('tab_stops')),
                Tab(text: strings.get('tab_3d')),
                Tab(text: strings.get('tab_chat')),
              ],
            ),
            SizedBox(
              height: 460,
              child: TabBarView(
                children: [
                  _stopsTab(context, detail, strings, lang),
                  _ride3dTab(context, detail, strings, lang),
                  _chatTab(context, detail, strings, lang),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Live header: live/estimate badge, delay, speed, km to go,
  /// progress bar with origin/destination + times, and the current
  /// location (nearest verified station to the live GPS point,
  /// approximate — shown only when a live report exists).
  Widget _liveStatusCard(
    BuildContext context,
    TrainDetail detail,
    JourneyProgress progress,
    bool hasLive,
    LivePosition? live,
    AppStrings strings,
    String lang,
  ) {
    final remaining = remainingDistanceKm(progress);
    final percent = (progress.progressFraction * 100).round();
    // Effective delay: GPS route-km delay wins, then the live
    // speed-based delay; null reads "জানা যায়নি".
    final delay = _effectiveDelay ?? progress.delayMinutes;
    final delayText = delay == null
        ? strings.get('unknown_data')
        : delay == 0
            ? strings.get('on_time')
            : delay > 0
                ? strings.get('approx_delay_minutes', {'n': '$delay'})
                : strings.get('minutes_early', {'n': '${-delay}'});
    final first = detail.stops.first;
    final last = detail.stops.last;
    final nextStop = progress.nextStop;
    final nextEta = nextStopEta(
      stops: detail.stops,
      journeyDate: DateTime.now(),
      progress: progress,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Source tier + age/basis + sharer count (v2.18.0).
                Expanded(
                  child: SourceTierBadge(
                    slug: detail.train.slug,
                    hasGps: hasLive,
                    routeValidated: _gpsValidated,
                    reportedAt: live?.reportedAt,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${context.read<AppState>().formatNumber(percent)}%',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            if (hasLive) ...[
              const SizedBox(height: 8),
              PositionVoteRow(trainSlug: detail.train.slug),
            ],
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: progress.progressFraction,
              color: context.watch<AppState>().trainColor,
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${first.station.nameFor(lang)}'
                    '${first.departureTime != null ? ' • ${first.departureTime}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(Icons.arrow_forward, size: 16),
                Expanded(
                  child: Text(
                    '${last.station.nameFor(lang)}'
                    '${last.arrivalTime != null ? ' • ${last.arrivalTime}' : ''}',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _miniStat(
                    context,
                    strings.get('delay'),
                    delayText,
                  ),
                ),
                Expanded(
                  child: _miniStat(
                    context,
                    strings.get('current_speed'),
                    live?.speedKmh == null
                        ? '—'
                        : '${live!.speedKmh!.toStringAsFixed(0)} '
                            '${strings.get('kmh')}',
                  ),
                ),
                Expanded(
                  child: _miniStat(
                    context,
                    strings.get('remaining_distance'),
                    remaining == null
                        ? strings.get('not_verified')
                        : '${remaining.toStringAsFixed(0)} '
                            '${strings.get('km')}',
                  ),
                ),
              ],
            ),
            if (nextStop != null && nextEta != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.schedule, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${strings.get('eta_next_stop', {
                            'station': nextStop.station.nameFor(lang)
                          })}: '
                      '${_etaText(strings, nextEta, hasLive)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
            if (hasLive && _nearestStation != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.place, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      strings.get('current_location_near', {
                        'station': _nearestStation!.nameFor(lang),
                        'distance': _nearestStationKm == null
                            ? ''
                            : '${_nearestStationKm!.toStringAsFixed(1)} ${strings.get('km')}',
                      }),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
            if (!hasLive) ...[
              const SizedBox(height: 8),
              Text(
                strings.get('no_live_data'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniStat(BuildContext context, String label, String value) {
    return Column(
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
          style: const TextStyle(fontWeight: FontWeight.w700),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  /// "স্টেশনে আছি?" — report that the train arrived at / departed
  /// from a station. Same 3-report majority rule as votes; the
  /// dialog shows the current counts for the chosen station.
  Future<void> _showStationReportDialog(
    BuildContext context,
    TrainDetail detail,
    AppStrings strings,
  ) async {
    final votes = context.read<VoteService>();
    String stationSlug = detail.stops.first.station.slug;
    StationEventKind kind = StationEventKind.arrived;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final tally =
                votes.stationEventTally(detail.train.slug, stationSlug);
            final station = detail.stops
                .firstWhere((s) => s.station.slug == stationSlug)
                .station;
            final confirmed = tally.confirmedKind;
            return AlertDialog(
              title: Text(strings.get('at_station')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButton<String>(
                    value: stationSlug,
                    isExpanded: true,
                    items: detail.stops
                        .map(
                          (stop) => DropdownMenuItem(
                            value: stop.station.slug,
                            child: Text(
                              stop.station.nameFor(
                                context.read<AppState>().language,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setDialogState(() => stationSlug = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<StationEventKind>(
                    segments: [
                      ButtonSegment(
                        value: StationEventKind.arrived,
                        label: Text(strings.get('station_arrived')),
                      ),
                      ButtonSegment(
                        value: StationEventKind.departed,
                        label: Text(strings.get('station_departed')),
                      ),
                    ],
                    selected: {kind},
                    onSelectionChanged: (selected) {
                      setDialogState(() => kind = selected.first);
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    strings.get('station_report_counts', {
                      'arrived': '${tally.arrivedCount}',
                      'departed': '${tally.departedCount}',
                    }),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (confirmed != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      strings.get(
                        confirmed == StationEventKind.arrived
                            ? 'station_confirmed_arrived'
                            : 'station_confirmed_departed',
                        {
                          'station': station.nameFor(
                            context.read<AppState>().language,
                          )
                        },
                      ),
                      style: TextStyle(
                        color: Colors.green.shade700,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 4),
                    Text(
                      strings.get('station_report_rule'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(strings.get('close')),
                ),
                FilledButton(
                  onPressed: () async {
                    await votes.reportStationEvent(
                      trainSlug: detail.train.slug,
                      stationSlug: stationSlug,
                      kind: kind,
                    );
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(strings.get('station_report_saved')),
                        ),
                      );
                    }
                  },
                  child: Text(strings.get('submit')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _actionChip(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return ActionChip(
      avatar: Icon(icon, size: 18),
      label: Text(label),
      onPressed: onTap,
    );
  }

  /// Tab 1 — স্টপ: stops, fares, coach/platform votes, crowding,
  /// ratings (the previous detail content).
  Widget _stopsTab(
    BuildContext context,
    TrainDetail detail,
    AppStrings strings,
    String lang,
  ) {
    final train = detail.train;
    return ListView(
      physics: _adaptivePhysics(context),
      padding: const EdgeInsets.all(16),
      children: [
        Text(strings.get('stops'),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (var i = 0; i < detail.stops.length; i++)
          _stopTile(detail, i, strings, lang),
        const SizedBox(height: 16),
        SectionHeader(title: strings.get('fares')),
        if (detail.fares.isEmpty)
          Text(
            strings.get('fare_unverified'),
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else ...[
          for (var i = 0; i < detail.fares.length; i++)
            AnimatedEntrance(
              index: i,
              child: _fareTile(detail.fares[i], strings),
            ),
          const SizedBox(height: 8),
          Text(
            strings.get('fare_note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 12),
        AnimatedEntrance(
          index: 2,
          child: _drutoTicketCard(context, strings, lang),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.rate_review_outlined, size: 18),
            label: Text(strings.get('report_correction')),
            onPressed: () => Navigator.pushNamed(
              context,
              '/feedback',
              arguments: <String, String?>{
                'prefill': strings.get('correction_prefill_train', {
                  'name': train.nameFor(lang),
                  'number': train.trainNumber,
                }),
                'kind': 'problem',
              },
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          strings.get('correction_verify_note'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        VoteCard(trainSlug: train.slug, stops: detail.stops),
        const SizedBox(height: 16),
        CrowdCard(trainSlug: train.slug),
        const SizedBox(height: 16),
        _CrowdingForecastCard(trainNumber: train.trainNumber),
        const SizedBox(height: 16),
        // Passenger photo reports (moderated; approved photos only
        // are public) next to the crowding card.
        PhotoReportCard(
          trainSlug: train.slug,
          trainNumber: train.trainNumber,
        ),
        const SizedBox(height: 16),
        // Historical delay prediction from real passenger delay
        // reports (median, shown only with 5+ reports) — never a
        // live status.
        DelayPredictionCard(
          trainSlug: train.slug,
          observations:
              context.watch<LiveReportStore>().delaysForTrain(train.slug),
        ),
        const SizedBox(height: 16),
        // Punctuality from GPS-verified observations (v2.18.0):
        // average delay, on-time rate, 7/30-day charts, ranking.
        _punctualityCard(context, detail, strings, lang),
        const SizedBox(height: 16),
        RatingCard(
          trainSlug: train.slug,
          trainNumber: train.trainNumber,
        ),
      ],
    );
  }

  /// Tab 2 — 3D: opens the full 3D ride (schematic or satellite
  /// background). The tab itself explains what the 3D view is.
  Widget _ride3dTab(
    BuildContext context,
    TrainDetail detail,
    AppStrings strings,
    String lang,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.view_in_ar),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.get('ride_3d'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(strings.get('ride_3d_tab_note')),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.pushNamed(
                    context,
                    '/ride-3d',
                    arguments: detail.train.slug,
                  ),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(strings.get('ride_3d_view')),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.threed_rotation),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.get('ride_3d_web'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(strings.get('ride_3d_web_note')),
                const SizedBox(height: 12),
                if (ride3dWebEligible(detail))
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/ride-3d-web',
                        arguments: detail.train.slug,
                      ),
                      icon: const Icon(Icons.view_in_ar),
                      label: Text(strings.get('ride_3d_web_view')),
                    ),
                  )
                else
                  Text(
                    strings.get('ride_3d_web_unavailable', {
                      'percent': (ride3dWebCoordCoverage(detail) * 100)
                          .round()
                          .toString(),
                    }),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                const SizedBox(height: 16),
                // v2.18.1: Journey Feel entry (passenger-seat
                // journey experience, stops at every station).
                Row(
                  children: [
                    const Icon(Icons.airline_seat_recline_normal),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.get('journey_feel'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(strings.get('journey_feel_note')),
                const SizedBox(height: 12),
                if (journeyFeelEligible(detail))
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/journey-feel',
                        arguments: detail.train.slug,
                      ),
                      icon: const Icon(Icons.airline_seat_recline_normal),
                      label: Text(strings.get('journey_feel_view')),
                    ),
                  )
                else
                  Text(
                    strings.get('jf_unavailable'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                const SizedBox(height: 12),
                // v2.16.0: Fast Ticket entry from this train.
                PremiumButton(
                  label: strings.get('fast_ticket'),
                  icon: Icons.bolt,
                  gold: true,
                  onPressed: () => Navigator.pushNamed(context, '/fast-ticket'),
                ),
                const SizedBox(height: 6),
                Text(
                  strings.get('ft_subtitle'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Tab 3 — চ্যাট: recent messages of this train's channel, and a
  /// button to open the full chat. Empty when nobody has written yet.
  Widget _chatTab(
    BuildContext context,
    TrainDetail detail,
    AppStrings strings,
    String lang,
  ) {
    final messages = context
        .watch<ChatService>()
        .messagesFor(detail.train.slug)
        .reversed
        .take(3)
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (messages.isEmpty)
          Text(strings.get('no_chats_detail'))
        else
          ...messages.map(
            (message) => Card(
              child: ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.person, size: 18),
                ),
                title: Text(message.senderNickname),
                subtitle: Text(
                  message.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => Navigator.pushNamed(
            context,
            '/chat',
            arguments: <String, String?>{
              'channelId': detail.train.slug,
              'title':
                  '${detail.train.nameFor(lang)} (${detail.train.trainNumber})',
            },
          ),
          icon: const Icon(Icons.message),
          label: Text(strings.get('open_chat')),
        ),
      ],
    );
  }

  Widget _stopTile(
    TrainDetail detail,
    int index,
    AppStrings strings,
    String lang,
  ) {
    final stop = detail.stops[index];
    final appState = context.read<AppState>();
    final fmtNum = appState.formatNumber;
    // Dwell (dep − arr) and distance from the previous stop
    // (v2.18.0): exact from timetable distances, "~" when
    // measured along the rail geometry, "—" when neither exists.
    final dwell = punct.stopDwellMinutes(stop);
    final segment = punct.segmentDistanceKm(
      stops: detail.stops,
      index: index,
      geometry: _geometry,
      track: _track,
      cumulative: _trackCumulative,
    );
    final dwellText =
        dwell == null ? '—' : strings.get('stop_dwell', {'n': fmtNum(dwell)});
    final segmentText = segment == null
        ? '—'
        : strings.get(
            segment.approximate
                ? 'segment_distance_approx'
                : 'segment_distance',
            {'n': fmtNum(segment.km.round())},
          );
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          radius: 16,
          child: Text(fmtNum(stop.stopSequence)),
        ),
        title: Text(stop.station.nameFor(lang)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (stop.arrivalTime != null)
                  '${strings.get('arrival')}: ${appState.formatTimetableTime(stop.arrivalTime)}',
                if (stop.departureTime != null)
                  '${strings.get('departure')}: ${appState.formatTimetableTime(stop.departureTime)}',
                if (stop.arrivalTime == null && stop.departureTime == null)
                  strings.get('stop_time_unverified'),
                if (stop.distanceKm != null)
                  '${stop.distanceKm} ${strings.get('km')}',
                if (stop.dayOffset > 0) '+${stop.dayOffset}d',
              ].join('  ·  '),
            ),
            Text('$dwellText  ·  $segmentText'),
          ],
        ),
      ),
    );
  }

  /// Punctuality card (v2.18.0): GPS-verified delay observations
  /// from the last 30 days on this device. Below 5 observations
  /// it says data is still building up — no invented percentages.
  /// With enough data: average delay, on-time rate (≤5 min),
  /// 7-day and 30-day mini bar charts, and the ranking of trains
  /// that have enough data.
  Widget _punctualityCard(
    BuildContext context,
    TrainDetail detail,
    AppStrings strings,
    String lang,
  ) {
    final appState = context.watch<AppState>();
    final fmtNum = appState.formatNumber;
    final now = DateTime.now();
    final observations = _punctuality.observationsFor(detail.train.slug);
    final stats = punct.punctualityStats(observations, now: now);
    final ranking = _punctuality.ranking(now: now);
    final rank = _punctuality.rankOf(detail.train.slug, now: now);
    LocalDataService? local;
    try {
      local = context.read<LocalDataService>();
    } on ProviderNotFoundException {
      local = null;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.fact_check_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('punctuality_title'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!stats.sufficient)
              Text(
                strings.get('punctuality_collecting', {
                  'count': fmtNum(stats.count),
                  'min': fmtNum(punct.PunctualityService.minSamples),
                }),
              )
            else ...[
              Text(
                strings.get('punctuality_avg_delay', {
                  'n': fmtNum(stats.averageDelay!.round()),
                }),
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                strings.get('punctuality_on_time_rate', {
                  'n': fmtNum((stats.onTimeRate! * 100).round()),
                }),
              ),
              const SizedBox(height: 12),
              Text(
                strings.get('punctuality_last7'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              _miniBarChart(
                punct.dailyAverageDelays(observations, days: 7, now: now),
              ),
              const SizedBox(height: 12),
              Text(
                strings.get('punctuality_last30'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              _miniBarChart(
                punct.dailyAverageDelays(observations, days: 30, now: now),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              strings.get('punctuality_based_on', {
                'n': fmtNum(stats.count),
              }),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (ranking.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                strings.get('punctuality_ranking'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              if (rank != null)
                Text(
                  strings.get('punctuality_this_train_rank', {
                    'rank': fmtNum(rank),
                    'total': fmtNum(ranking.length),
                  }),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              for (var i = 0; i < ranking.length && i < 5; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text(fmtNum(i + 1)),
                      ),
                      Expanded(
                        child: Text(
                          _rankTrainLabel(ranking[i].trainSlug, local, lang),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight:
                                ranking[i].trainSlug == detail.train.slug
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                          ),
                        ),
                      ),
                      Text(
                        strings.get('punctuality_avg_delay', {
                          'n': fmtNum(ranking[i].averageDelay.round()),
                        }),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  String _rankTrainLabel(
    String slug,
    LocalDataService? local,
    String lang,
  ) {
    final train = local?.trainBySlug(slug);
    if (train == null) return slug;
    return '${train.nameFor(lang)} (${train.trainNumber})';
  }

  /// Mini bar chart of daily average delays (pure widgets, no
  /// chart package). Days without observations show a faint stub.
  /// Bars flex to the card width so 30 days fit narrow phones.
  Widget _miniBarChart(List<double?> values) {
    const maxHeight = 56.0;
    const capMinutes = 60.0;
    return SizedBox(
      height: maxHeight + 4,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final value in values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: Container(
                  height: value == null
                      ? 4
                      : 4 +
                          (value.clamp(0.0, capMinutes) / capMinutes) *
                              (maxHeight - 4),
                  decoration: BoxDecoration(
                    color: value == null
                        ? Colors.grey.shade300
                        : value <= 5
                            ? const Color(0xFF1E8E3E)
                            : value <= 15
                                ? const Color(0xFFE3B341)
                                : const Color(0xFFC62828),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _classLabel(String travelClass, AppStrings strings) {
    final label = strings.get('fare_class_$travelClass');
    return label.startsWith('fare_class_') ? travelClass : label;
  }

  /// Premium fare card: class + route + headline amount, then
  /// fare / VAT / online charge / online total as separate
  /// lines. All amounts and honesty labels come from
  /// fare_label.dart (computed fares keep "~", AC VAT is
  /// labelled included — never added twice, and the official
  /// site's total stays final).
  Widget _fareTile(Fare fare, AppStrings strings) {
    final appState = context.read<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final lang = strings.language;
    final route = (fare.fromStation != null && fare.toStation != null)
        ? '${fare.fromStationFor(lang)} → ${fare.toStationFor(lang)}'
        : null;

    return PremiumCard(
      padding: EdgeInsets.zero,
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: AppColors.goldGradient,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.confirmation_number_outlined,
                    size: 23,
                    color: AppColors.green900,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _classLabel(fare.travelClass, strings),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (route != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          route,
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (fare.isComputed) ...[
                        const SizedBox(height: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.gold500.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppColors.gold500.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Text(
                            '~ ${strings.get('estimated')}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.gold700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  fareAmountText(fare, strings, appState),
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fareLine(
                    context,
                    _classLabel(fare.travelClass, strings),
                    fareAmountText(fare, strings, appState),
                  ),
                  const Divider(height: 16),
                  // Source / VAT / online charge / online total
                  // lines from fare_label.dart (single honesty
                  // source; AC VAT labelled included, computed
                  // fares keep "~").
                  FareChargeLines(fare: fare),
                  if (fare.fareDistanceKm != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      strings.get('fare_distance',
                          {'km': fare.fareDistanceKm!.toStringAsFixed(0)}),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (fare.fareUpdatedAt != null &&
                      fare.fareUpdatedAt!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      strings.get('fare_updated',
                          {'date': _formatDate(fare.fareUpdatedAt)}),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fareLine(
    BuildContext context,
    String label,
    String? value, {
    IconData? icon,
    bool bold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: AppColors.green700),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: 10),
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Druto (Fast) Ticket card: premium gradient entry to the
  /// official purchase flow. Buying always finishes on the
  /// official site — login, OTP and payment stay with the
  /// user there (existing wording kept).
  Widget _drutoTicketCard(
    BuildContext context,
    AppStrings strings,
    String lang,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.gold500.withValues(alpha: 0.55),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.green900.withValues(alpha: 0.22),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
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
                  Icons.bolt,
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
                      strings.get('fast_ticket'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      strings.get('ft_subtitle'),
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
          const SizedBox(height: 14),
          PremiumButton(
            label: lang == 'bn'
                ? 'অফিসিয়াল সাইটে যান'
                : 'Go to the official site',
            icon: Icons.open_in_new,
            gold: true,
            onPressed: () => Navigator.pushNamed(context, '/fast-ticket'),
          ),
        ],
      ),
    );
  }

  String _errorMessage(Object? error, AppStrings strings) =>
      localizedApiError(strings, error);
}

/// Crowding forecast (v2.15.0): average crowding level from
/// passenger reports over the last 90 days — an estimate,
/// labelled as such; honest empty state when data is thin.
class _CrowdingForecastCard extends StatefulWidget {
  const _CrowdingForecastCard({required this.trainNumber});

  final String trainNumber;

  @override
  State<_CrowdingForecastCard> createState() => _CrowdingForecastCardState();
}

class _CrowdingForecastCardState extends State<_CrowdingForecastCard> {
  CrowdingForecast? _forecast;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final f = await context
          .read<ApiService>()
          .getCrowdingForecast(widget.trainNumber);
      if (mounted) {
        setState(() {
          _forecast = f;
          _loaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  String _levelLabel(double level, AppStrings t) {
    if (level < 1.5) return t.get('crowd_empty');
    if (level < 2.5) return t.get('crowd_moderate');
    if (level < 3.5) return t.get('crowd_crowded');
    return t.get('crowd_full');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.strings;
    final f = _forecast;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.groups_rounded, color: AppColors.green700),
                const SizedBox(width: 8),
                Text(t.get('crowding_forecast'),
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            if (!_loaded)
              const LinearProgressIndicator()
            else if (f == null || f.samples == 0 || f.averageLevel == null)
              Text(t.get('crowding_no_data'),
                  style: Theme.of(context).textTheme.bodySmall)
            else ...[
              Text(
                '${_levelLabel(f.averageLevel!, t)} · ${state.formatNumber(f.samples)} ${t.get('crowding_samples')}',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 4),
              Text(t.get('crowding_forecast_note'),
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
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

/// Shimmer skeleton while the train detail loads.
class _TrainDetailSkeleton extends StatelessWidget {
  const _TrainDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: _adaptivePhysics(context),
      padding: const EdgeInsets.all(16),
      children: const [
        ShimmerBox(height: 200, radius: 24),
        SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: ShimmerBox(height: 52, radius: 16)),
            SizedBox(width: 12),
            Expanded(child: ShimmerBox(height: 52, radius: 16)),
          ],
        ),
        SizedBox(height: 16),
        ShimmerBox(height: 16, width: 160),
        SizedBox(height: 10),
        ShimmerBox(height: 120, radius: 20),
        SizedBox(height: 10),
        ShimmerBox(height: 120, radius: 20),
      ],
    );
  }
}
