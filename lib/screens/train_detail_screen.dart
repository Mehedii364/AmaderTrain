import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/app_strings.dart';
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
import '../services/ride_3d_web_data.dart';
import '../services/local_data_service.dart';
import '../services/smart_alert_service.dart';
import '../services/vote_service.dart';
import '../widgets/coach_strip.dart';
import '../widgets/crowd_card.dart';
import '../widgets/delay_prediction_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/food_menu_card.dart';
import '../widgets/passenger_gps_badge.dart';
import '../widgets/photo_report_card.dart';
import '../widgets/coach_position_guide.dart';
import '../widgets/platform_diagram.dart';
import '../widgets/rating_card.dart';
import '../widgets/scenic_spots_card.dart';
import '../widgets/seat_map_card.dart';
import '../widgets/train_history_card.dart';
import '../widgets/trip_budget_card.dart';
import '../widgets/vote_card.dart';
import '../widgets/live_widgets.dart';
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
    _loadLive();
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    super.dispose();
  }

  void _onStoreChanged() {
    if (!mounted || _liveLoadInFlight) return;
    final report = _store?.reportFor(widget.slug);
    final currentAt = _liveStatus?.live?.reportedAt;
    final reportAt = report?.position.reportedAt;
    final gained = reportAt != null &&
        (currentAt == null || reportAt.isAfter(currentAt));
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
      setState(() {
        _liveStatus = liveStatus;
        _nearestStation = nearest;
        _nearestStationKm = nearestKm;
      });
    } catch (_) {
      // Offline: the timetable detail still works.
    }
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
    return DateFormat.yMMMMd(language == 'bn' ? 'bn' : 'en_US')
        .format(parsed);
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
            return const Center(child: CircularProgressIndicator());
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
                  trailing: hasLive ? const PassengerGpsBadge() : null,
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
                if (train.trainType != null &&
                    train.trainType!.isNotEmpty) ...[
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
                    Text(
                      train.offDay != null && train.offDay!.isNotEmpty
                          ? '${strings.get('off_day')}: ${strings.weekdayLabel(train.offDay)}'
                          : strings.get('no_off_day'),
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
                    final formation =
                        formationForTrainType(train.trainType);
                    final crowdHint = context
                        .watch<CrowdingService>()
                        .zoneHint(train.slug, formation);
                    final smartAlerts =
                        context.watch<SmartAlertService>();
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
                          trainColor:
                              context.read<AppState>().trainColor,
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
                                style:
                                    Theme.of(context).textTheme.bodySmall,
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
                            subtitle:
                                Text(strings.get('smart_alert_note')),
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
                                  prefillTrainLabel:
                                      '${train.nameFor(lang)} '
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
                        : strings.get('timetable_last_checked_no_date',
                            {'name': train.sourceName ?? strings.get('unknown')}),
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
    final delay = progress.delayMinutes;
    final delayText = delay == null
        ? strings.get('delay_unknown')
        : delay == 0
            ? strings.get('on_time')
            : strings.get('minutes_late', {'n': '$delay'});
    final first = detail.stops.first;
    final last = detail.stops.last;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (hasLive) ...[
                  const PassengerGpsBadge(),
                  const SizedBox(width: 8),
                  GpsAgeText(
                    reportedAt: live?.reportedAt,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ] else
                  const EstimatedBadge(),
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
                        {'station': station.nameFor(
                          context.read<AppState>().language,
                        )},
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
      padding: const EdgeInsets.all(16),
      children: [
        Text(strings.get('stops'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ...detail.stops.map((stop) => _stopTile(stop, strings, lang)),
        const SizedBox(height: 16),
        Text(strings.get('fares'),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (detail.fares.isEmpty)
          Text(
            strings.get('fare_unverified'),
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else ...[
          ...detail.fares.map((fare) => _fareTile(fare, strings)),
          const SizedBox(height: 8),
          Text(
            strings.get('fare_note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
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
                const SizedBox(height: 12),
                // v2.16.0: Fast Ticket entry from this train.
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () =>
                        Navigator.pushNamed(context, '/fast-ticket'),
                    icon: const Icon(Icons.bolt),
                    label: Text(strings.get('fast_ticket')),
                  ),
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

  Widget _stopTile(TrainStop stop, AppStrings strings, String lang) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          radius: 16,
          child: Text(context
              .read<AppState>()
              .formatNumber(stop.stopSequence)),
        ),
        title: Text(stop.station.nameFor(lang)),
        subtitle: Text(
          [
            if (stop.arrivalTime != null)
              '${strings.get('arrival')}: ${stop.arrivalTime}',
            if (stop.departureTime != null)
              '${strings.get('departure')}: ${stop.departureTime}',
            if (stop.arrivalTime == null && stop.departureTime == null)
              strings.get('stop_time_unverified'),
            if (stop.distanceKm != null)
              '${stop.distanceKm} ${strings.get('km')}',
            if (stop.dayOffset > 0) '+${stop.dayOffset}d',
          ].join('  ·  '),
        ),
      ),
    );
  }

  String _classLabel(String travelClass, AppStrings strings) {
    final label = strings.get('fare_class_$travelClass');
    return label.startsWith('fare_class_') ? travelClass : label;
  }

  Widget _fareTile(Fare fare, AppStrings strings) {
    final route = (fare.fromStation != null && fare.toStation != null)
        ? '${fare.fromStationFor(strings.language)} → '
            '${fare.toStationFor(strings.language)}'
        : null;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.confirmation_number),
        title: Text(
          '${_classLabel(fare.travelClass, strings)} — ${strings.get('taka')}${fare.fareBdt.toStringAsFixed(0)}',
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (route != null) Text(route),
            if (fare.isComputed)
              Text(strings.get('fare_computed_label'))
            else if (fare.source == 'published_chart')
              Text(strings.get('fare_published_label')),
            if (fare.fareDistanceKm != null)
              Text(strings.get('fare_distance',
                  {'km': fare.fareDistanceKm!.toStringAsFixed(0)})),
            if (fare.fareUpdatedAt != null && fare.fareUpdatedAt!.isNotEmpty)
              Text(strings.get('fare_updated',
                  {'date': _formatDate(fare.fareUpdatedAt)})),
          ],
        ),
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
      final f =
          await context.read<ApiService>().getCrowdingForecast(widget.trainNumber);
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
