import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../map/estimated_position.dart';
import '../map/map_type.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_report_store.dart';
import '../services/local_data_service.dart';
import '../widgets/live_badge.dart';

/// Live map of trains with real map tiles.
///
/// Four tile styles (standard / satellite / hybrid / terrain, all free
/// and keyless) switchable from the map; the choice is saved in
/// SharedPreferences. Markers show the train NAME and number, and
/// animate smoothly between position updates so trains visibly move
/// along their route polyline.
///
/// Two kinds of markers, never confused:
/// - LIVE (coloured): a recent passenger-shared GPS position.
///   Labelled "সরাসরি" and always carries the
///   "User-reported — not official" badge.
/// - ESTIMATED (grey, dashed ring): timetable-estimated position,
///   computed only between stops with VERIFIED coordinates. Labelled
///   "অনুমান — সময়সূচি অনুযায়ী". Shown only for trains that are
///   running now and have no live report.
///
/// Tiles need internet. When they fail to load, the map falls back to
/// an offline view (markers on a plain background) with a notice.
class LiveMapScreen extends StatefulWidget {
  const LiveMapScreen({super.key});

  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  late final AnimationController _animController;

  List<LiveReport> _reports = [];
  List<_EstimatedTrain> _estimated = [];
  bool _loading = true;
  String? _error;
  Timer? _refreshTimer;

  /// Animated marker positions (live + estimated), keyed by train slug.
  Map<String, LatLng> _displayPositions = {};
  Map<String, LatLng> _animFrom = {};
  Map<String, LatLng> _animTo = {};

  LiveReport? _selectedLive;
  _EstimatedTrain? _selectedEstimated;
  List<LatLng> _routePoints = [];

  /// Whole-route mode: the map zooms out to the full route on the
  /// satellite layer. The previous map type is restored on exit.
  bool _fullRouteMode = false;
  MapType? _previousMapType;

  /// Tile failures this session; at [_tileErrorThreshold] the map
  /// switches to the offline view.
  int _tileErrors = 0;
  bool _tilesFailed = false;
  int _mapKey = 0;

  static const int _tileErrorThreshold = 3;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..addListener(_onAnimationTick);
    _load();
    _refreshTimer = Timer.periodic(
      AppConfig.liveRefreshInterval,
      (_) => _load(),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _animController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _onAnimationTick() {
    final t = _animController.value;
    final next = <String, LatLng>{};
    for (final entry in _animTo.entries) {
      final start = _animFrom[entry.key] ?? entry.value;
      next[entry.key] = LatLng(
        start.latitude + (entry.value.latitude - start.latitude) * t,
        start.longitude + (entry.value.longitude - start.longitude) * t,
      );
    }
    if (mounted) {
      setState(() => _displayPositions = next);
    }
  }

  /// Animates markers from their current positions to [targets].
  /// Trains appearing for the first time start at their target.
  void _animateTo(Map<String, LatLng> targets) {
    final from = Map<String, LatLng>.from(_displayPositions);
    for (final entry in targets.entries) {
      from.putIfAbsent(entry.key, () => entry.value);
    }
    _animFrom = from;
    _animTo = targets;
    _animController.forward(from: 0);
  }

  Future<void> _load() async {
    final api = context.read<ApiService>();
    final local = context.read<LocalDataService>();
    List<LiveReport> reports = _reports;
    String? error;
    try {
      reports = await api.getAllLive();
    } on ApiException catch (e) {
      // Live data is unavailable, but estimated positions from the
      // bundled timetable still work — keep those.
      error = e.message;
    }
    List<RunningTrain> running = [];
    try {
      running = await local.trainsRunningNow();
    } catch (_) {
      running = [];
    }
    if (!mounted) return;
    final now = DateTime.now();
    final liveSlugs = reports.map((r) => r.train.slug).toSet();
    final estimated = <_EstimatedTrain>[];
    for (final rt in running) {
      if (liveSlugs.contains(rt.detail.train.slug)) continue;
      final position = estimateTrainPosition(
        stops: rt.detail.stops,
        journeyDate: rt.journeyDate,
        now: now,
      );
      if (position == null) continue;
      final progress = JourneyProgress.compute(
        stops: rt.detail.stops,
        journeyDate: rt.journeyDate,
        now: now,
      );
      final nextStop = progress.nextStop;
      estimated.add(
        _EstimatedTrain(
          train: rt.detail.train,
          position: position,
          stops: rt.detail.stops,
          journeyDate: rt.journeyDate,
          nextStop: nextStop,
          nextStopTime: nextStop == null
              ? null
              : stopDateTime(nextStop, rt.journeyDate),
        ),
      );
    }
    final targets = <String, LatLng>{};
    for (final report in reports) {
      targets[report.train.slug] =
          LatLng(report.position.lat, report.position.lng);
    }
    for (final est in estimated) {
      targets.putIfAbsent(est.train.slug, () => est.position);
    }
    _animateTo(targets);
    setState(() {
      _reports = reports;
      _estimated = estimated;
      _loading = false;
      // Only a hard error when nothing at all can be shown.
      _error = (reports.isEmpty && estimated.isEmpty) ? error : null;
    });
  }

  void _onTileError() {
    _tileErrors++;
    if (_tileErrors >= _tileErrorThreshold && !_tilesFailed && mounted) {
      setState(() => _tilesFailed = true);
    }
  }

  void _retryTiles() {
    setState(() {
      _tileErrors = 0;
      _tilesFailed = false;
      _mapKey++;
    });
  }

  List<LatLng> _routePointsFor(List<TrainStop> stops) => [
        for (final stop in stops)
          if (stop.station.hasCoordinates)
            LatLng(stop.station.lat!, stop.station.lng!),
      ];

  Future<void> _selectLive(LiveReport report) async {
    final local = context.read<LocalDataService>();
    await local.ensureLoaded();
    if (!mounted) return;
    setState(() {
      _selectedLive = report;
      _selectedEstimated = null;
      _routePoints = _routePointsFor(
        local.stopsForTrain(report.train.id),
      );
    });
  }

  void _selectEstimated(_EstimatedTrain est) {
    setState(() {
      _selectedLive = null;
      _selectedEstimated = est;
      _routePoints = _routePointsFor(est.stops);
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedLive = null;
      _selectedEstimated = null;
      _routePoints = [];
    });
    _exitFullRoute();
  }

  /// Whole-route mode: satellite layer, camera fitted to the entire
  /// route with all stops. The previous map type is restored on exit.
  void _showFullRoute() {
    if (_routePoints.length < 2) return;
    final appState = context.read<AppState>();
    _previousMapType ??= appState.mapType;
    appState.setMapType(MapType.satellite);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(_routePoints),
        padding: const EdgeInsets.all(48),
      ),
    );
    setState(() => _fullRouteMode = true);
  }

  void _exitFullRoute() {
    if (!_fullRouteMode) return;
    final previous = _previousMapType;
    if (previous != null) {
      context.read<AppState>().setMapType(previous);
    }
    _mapController.move(
      const LatLng(AppConfig.defaultMapLat, AppConfig.defaultMapLng),
      AppConfig.defaultMapZoom,
    );
    setState(() {
      _fullRouteMode = false;
      _previousMapType = null;
    });
  }

  Marker _trainMarker({
    required LatLng point,
    required String label,
    required Color color,
    required bool estimated,
    required VoidCallback onTap,
  }) {
    return Marker(
      point: point,
      width: 170,
      height: 64,
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: estimated ? Colors.grey.shade700 : color,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              width: 34,
              height: 34,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: estimated ? Colors.grey.shade600 : color,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(
                      Icons.train,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  if (estimated)
                    CustomPaint(
                      size: const Size(34, 34),
                      painter: _DashedRingPainter(color: Colors.white),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final mapType = appState.mapType;
    final myReport = context.watch<LiveReportStore>().myActiveReport;
    final hasSelection =
        _selectedLive != null || _selectedEstimated != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('live_map')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: strings.get('refresh'),
            onPressed: _load,
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            key: ValueKey(_mapKey),
            mapController: _mapController,
            options: const MapOptions(
              initialCenter: LatLng(
                AppConfig.defaultMapLat,
                AppConfig.defaultMapLng,
              ),
              initialZoom: AppConfig.defaultMapZoom,
            ),
            children: [
              if (!_tilesFailed) ...[
                TileLayer(
                  urlTemplate: mapType.tileUrlTemplate,
                  userAgentPackageName: 'com.mehedi364.traintracker',
                  subdomains: mapType.subdomains,
                  errorTileCallback: (tile, error, stackTrace) =>
                      _onTileError(),
                ),
                if (mapType.overlayUrlTemplate != null)
                  TileLayer(
                    urlTemplate: mapType.overlayUrlTemplate!,
                    userAgentPackageName: 'com.mehedi364.traintracker',
                    errorTileCallback: (tile, error, stackTrace) =>
                        _onTileError(),
                  ),
              ] else
                Container(color: const Color(0xFFF8F7F2)),
              if (_routePoints.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _routePoints,
                      color: appState.trainColor,
                      strokeWidth: 3,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  ..._reports.map((report) {
                    final point =
                        _displayPositions[report.train.slug] ??
                            LatLng(
                              report.position.lat,
                              report.position.lng,
                            );
                    return _trainMarker(
                      point: point,
                      label:
                          '${report.train.nameFor(lang)} ${report.train.trainNumber}',
                      color: appState.trainColor,
                      estimated: false,
                      onTap: () => _selectLive(report),
                    );
                  }),
                  ..._estimated.map((est) {
                    final point = _displayPositions[est.train.slug] ??
                        est.position;
                    return _trainMarker(
                      point: point,
                      label:
                          '${est.train.nameFor(lang)} ${est.train.trainNumber} • ${strings.get('estimated')}',
                      color: Colors.grey.shade600,
                      estimated: true,
                      onTap: () => _selectEstimated(est),
                    );
                  }),
                  // The user's own position (if they are sharing now)
                  // uses a distinct icon — other users see only the
                  // train marker; this one is visible only to the
                  // sharer on their own device.
                  if (myReport != null)
                    Marker(
                      point: LatLng(
                        myReport.position.lat,
                        myReport.position.lng,
                      ),
                      width: 120,
                      height: 64,
                      alignment: Alignment.bottomCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade700,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                            child: Text(
                              strings.get('you_are_here'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.amber.shade700,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2,
                              ),
                            ),
                            child: const Icon(
                              Icons.person_pin_circle,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution(
                    strings.get(mapType.attributionKey),
                  ),
                ],
              ),
            ],
          ),
          // Map-type switcher (standard / satellite / hybrid / terrain).
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: MapType.values.map((type) {
                    final selected = type == mapType;
                    return Expanded(
                      child: InkWell(
                        onTap: () =>
                            context.read<AppState>().setMapType(type),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding:
                              const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : null,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            strings.get(type.labelKey),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: selected ? Colors.white : null,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
          // Offline notice + retry, when tiles fail to load.
          if (_tilesFailed)
            Positioned(
              top: 64,
              left: 12,
              right: 12,
              child: Card(
                color: Colors.amber.shade100,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.get('map_offline'),
                          style: TextStyle(
                            color: Colors.amber.shade900,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _retryTiles,
                        child: Text(strings.retry),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_error != null &&
              _reports.isEmpty &&
              _estimated.isEmpty)
            Center(
              child: Card(
                margin: const EdgeInsets.all(32),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                        label: Text(strings.retry),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (_reports.isEmpty && _estimated.isEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        strings.get('no_live_trains'),
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.get('no_live_trains_detail'),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () =>
                            Navigator.pushNamed(context, '/share'),
                        icon: const Icon(Icons.share_location),
                        label: Text(strings.get('share_location')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // "You are sharing" chip, shown only to the sharer.
          if (myReport != null && !hasSelection)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Chip(
                avatar: const Icon(Icons.person_pin_circle, size: 18),
                label: Text(strings.get('you_are_sharing')),
                backgroundColor:
                    Theme.of(context).colorScheme.primaryContainer,
              ),
            ),
          // Disclaimer footer, when markers are shown but nothing is
          // selected: live positions are user-reported, not official.
          if (!hasSelection &&
              (_reports.isNotEmpty || _estimated.isNotEmpty))
            Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.85),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    strings.userReportedBadge,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ),
          // Selected-train detail card.
          if (hasSelection) _selectedCard(context, strings, lang),
        ],
      ),
    );
  }

  Widget _selectedCard(
    BuildContext context,
    AppStrings strings,
    String lang,
  ) {
    final live = _selectedLive;
    final est = _selectedEstimated;
    final train = live?.train ?? est!.train;
    final reported = live?.position.reportedAt != null
        ? DateFormat.Hm().format(live!.position.reportedAt!.toLocal())
        : null;

    return Positioned(
      left: 12,
      right: 12,
      bottom: 12,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.train),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${train.nameFor(lang)} ${train.trainNumber}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: strings.get('close'),
                    onPressed: _clearSelection,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (live != null)
                const LiveBadge()
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade200,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade500),
                  ),
                  child: Text(
                    strings.get('estimated_schedule'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade800,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              if (live != null) ...[
                if (live.position.speedKmh != null)
                  Text(
                    '${strings.get('speed')}: '
                    '${live.position.speedKmh!.toStringAsFixed(0)} '
                    '${strings.get('kmh')}',
                  ),
                if (reported != null)
                  Text('${strings.get('reported_at')}: $reported'),
              ] else if (est != null) ...[
                if (est.nextStop != null)
                  Text(
                    '${strings.get('next_stop')}: '
                    '${est.nextStop!.station.nameFor(lang)}'
                    '${est.nextStopTime != null ? ' • ${DateFormat.Hm().format(est.nextStopTime!)}' : ''}',
                  ),
                Text(
                  strings.get('estimated_marker_note'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/share',
                        arguments: train.slug,
                      ),
                      child: Text(strings.get('im_inside_train')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/train',
                        arguments: train.slug,
                      ),
                      child: Text(strings.get('view_train')),
                    ),
                  ),
                ],
              ),
              if (_routePoints.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _fullRouteMode ? _exitFullRoute : _showFullRoute,
                    icon: Icon(
                      _fullRouteMode ? Icons.close : Icons.route,
                    ),
                    label: Text(
                      strings.get(
                        _fullRouteMode
                            ? 'exit_full_route'
                            : 'show_full_route',
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One train with a timetable-estimated position on the live map.
class _EstimatedTrain {
  const _EstimatedTrain({
    required this.train,
    required this.position,
    required this.stops,
    required this.journeyDate,
    this.nextStop,
    this.nextStopTime,
  });

  final TrainSummary train;
  final LatLng position;
  final List<TrainStop> stops;
  final DateTime journeyDate;
  final TrainStop? nextStop;
  final DateTime? nextStopTime;
}

/// White dashed ring marking an estimated (grey) train marker.
class _DashedRingPainter extends CustomPainter {
  _DashedRingPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 1;
    const dash = 4.0;
    const gap = 3.0;
    final circumference = 2 * math.pi * radius;
    var covered = 0.0;
    while (covered < circumference) {
      final start = covered / circumference * 2 * math.pi - math.pi / 2;
      final sweep = dash / circumference * 2 * math.pi;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        false,
        paint,
      );
      covered += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
