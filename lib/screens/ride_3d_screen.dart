import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../map/estimated_position.dart';
import '../map/map_type.dart';
import '../models/journey.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/notification_settings_service.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/live_badge.dart';

/// 3D ride view — the train moving on a 3D map (headline feature).
///
/// A perspective (vanishing-point) schematic of the route: the track
/// recedes into the distance, stations sit along it, and the train
/// moves along the track as the journey progresses. Stations are placed
/// by ROUTE DISTANCE (distance_km from the timetable), NOT by real
/// geography — the bundled dataset has no station coordinates, so this
/// is honestly labelled a "3D schematic", not a real map. When a live
/// report exists the train marker uses the live speed; otherwise it
/// follows the timetable.
///
/// v2.0.4 adds: day/night toggle (one tap), two camera views (chase
/// view behind the train, and a side view), zoom +/- buttons, a sound
/// button that toggles the app's alert-sound setting, and a
/// satellite-map background option: Esri World Imagery under the
/// stylised 3D train (a 2D map + a drawn train — NOT a real 3D
/// satellite engine; the UI labels it as such). This is a
/// CustomPainter scene — NOT a real 3D engine — and there is no ambient
/// train audio in this version (the sound button controls alert sounds
/// only).
///
/// Refreshes every 30 seconds while open.
class Ride3DScreen extends StatefulWidget {
  const Ride3DScreen({super.key, required this.slug});

  final String slug;

  @override
  State<Ride3DScreen> createState() => _Ride3DScreenState();
}

enum _RideCamera { chase, side }

/// Background of the 3D ride: the schematic CustomPainter scene, or
/// Esri satellite imagery with the stylised 3D train drawn on top.
/// The satellite view is a 2D map + a drawn train — NOT a real 3D
/// satellite engine; the UI labels it as such.
enum _RideBackground { schematic, satellite }

class _Ride3DScreenState extends State<Ride3DScreen> {
  late Future<TrainDetail> _future;
  Timer? _timer;
  JourneyProgress? _progress;
  double? _speedKmh;
  bool _hasLive = false;
  bool _isNight = false;
  _RideCamera _camera = _RideCamera.chase;
  double _zoom = 1.0;
  _RideBackground _background = _RideBackground.schematic;
  LatLng? _trainPosition;
  final MapController _satelliteMapController = MapController();
  double _satelliteZoom = 13;

  @override
  void initState() {
    super.initState();
    _future = context.read<ApiService>().getTrainDetail(widget.slug);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    _tick();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _satelliteMapController.dispose();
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
      final now = DateTime.now();
      final journeyDate = DateTime(now.year, now.month, now.day);
      final progress = JourneyProgress.compute(
        stops: detail.stops,
        journeyDate: journeyDate,
        now: now,
        live: liveStatus.live,
      );
      // Train position for the satellite background: live GPS when
      // available, otherwise the timetable estimate (verified
      // coordinates only); null when neither can be computed.
      final live = liveStatus.live;
      final position = live != null && live.isActiveAt(now)
          ? LatLng(live.lat, live.lng)
          : estimateTrainPosition(
              stops: detail.stops,
              journeyDate: journeyDate,
              now: now,
            );
      setState(() {
        _progress = progress;
        _speedKmh = liveStatus.live?.speedKmh;
        _hasLive = progress.hasLiveData;
        _trainPosition = position;
      });
      // In satellite mode the map follows the train (the ride view
      // keeps the train centred); the schematic scene recentres
      // itself from the progress fraction.
      if (_background == _RideBackground.satellite && position != null) {
        _satelliteMapController.move(position, _satelliteZoom);
      }
    } catch (_) {
      // Offline: keep the timetable-based view.
    }
  }

  void _reload() {
    setState(() {
      _future = context.read<ApiService>().getTrainDetail(widget.slug);
      _progress = null;
    });
    _tick();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final soundService = context.watch<NotificationSettingsService>();
    final soundOn = soundService.settings.soundEnabled;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('ride_3d'))),
      body: FutureBuilder<TrainDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: snapshot.error is ApiException
                  ? (snapshot.error as ApiException).message
                  : strings.errorGeneric,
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
          final progress = _progress ??
              JourneyProgress.compute(
                stops: detail.stops,
                journeyDate: DateTime.now(),
                now: DateTime.now(),
              );
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${detail.train.nameFor(lang)} '
                      '(${detail.train.trainNumber})',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    if (_hasLive) const LiveBadge(),
                    const SizedBox(height: 8),
                    // Camera view + day/night + sound controls.
                    Row(
                      children: [
                        Expanded(
                          child: SegmentedButton<_RideCamera>(
                            segments: [
                              ButtonSegment(
                                value: _RideCamera.chase,
                                icon: const Icon(Icons.videocam, size: 18),
                                label: Text(strings.get('ride_3d_chase')),
                              ),
                              ButtonSegment(
                                value: _RideCamera.side,
                                icon: const Icon(Icons.photo, size: 18),
                                label: Text(strings.get('ride_3d_side')),
                              ),
                            ],
                            selected: {_camera},
                            onSelectionChanged: (selected) {
                              setState(() => _camera = selected.first);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        _roundButton(
                          icon: _isNight
                              ? Icons.nightlight_round
                              : Icons.wb_sunny,
                          tooltip: _isNight
                              ? strings.get('ride_3d_night')
                              : strings.get('ride_3d_day'),
                          onPressed: () =>
                              setState(() => _isNight = !_isNight),
                        ),
                        const SizedBox(width: 8),
                        _roundButton(
                          icon: soundOn ? Icons.volume_up : Icons.volume_off,
                          tooltip: soundOn
                              ? strings.get('ride_3d_sound_on')
                              : strings.get('ride_3d_sound_off'),
                          onPressed: () => soundService.update(
                            soundService.settings
                                .copyWith(soundEnabled: !soundOn),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Layer switcher: 3D schematic scene, or the
                    // satellite map with the stylised 3D train on top.
                    Row(
                      children: [
                        Expanded(
                          child: SegmentedButton<_RideBackground>(
                            segments: [
                              ButtonSegment(
                                value: _RideBackground.schematic,
                                icon: const Icon(Icons.view_in_ar, size: 18),
                                label: Text(
                                  strings.get('ride_3d_schematic'),
                                ),
                              ),
                              ButtonSegment(
                                value: _RideBackground.satellite,
                                icon: const Icon(Icons.satellite_alt, size: 18),
                                label: Text(
                                  strings.get('ride_3d_satellite'),
                                ),
                              ),
                            ],
                            selected: {_background},
                            onSelectionChanged: (selected) {
                              setState(() => _background = selected.first);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Stack(
                    children: [
                      if (_background == _RideBackground.satellite)
                        _satelliteScene(context, appState, strings)
                      else
                        ClipRect(
                          child: Transform.scale(
                            scale: _zoom,
                            alignment: Alignment.center,
                            child: CustomPaint(
                              painter: _Route3DPainter(
                                stops: detail.stops,
                                progressFraction: progress.progressFraction,
                                nextStopIndex: progress.nextStopIndex,
                                lastPassedIndex: progress.lastPassedIndex,
                                language: lang,
                                trainColor: appState.trainColor,
                                isNight: _isNight,
                                camera: _camera,
                              ),
                              size: Size.infinite,
                            ),
                          ),
                        ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Column(
                          children: [
                            _roundButton(
                              icon: Icons.add,
                              tooltip: strings.get('ride_3d_zoom_in'),
                              onPressed: _zoomIn,
                            ),
                            const SizedBox(height: 8),
                            _roundButton(
                              icon: Icons.remove,
                              tooltip: strings.get('ride_3d_zoom_out'),
                              onPressed: _zoomOut,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: _bottomCard(
                  context,
                  detail,
                  progress,
                  strings,
                  lang,
                  appState,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Text(
                  '${strings.get('ride_3d_note')}\n'
                  '${strings.get('ride_3d_sound_note')}',
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _roundButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      shape: const CircleBorder(),
      child: IconButton(
        icon: Icon(icon),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }

  void _zoomIn() {
    if (_background == _RideBackground.satellite) {
      final center = _trainPosition ??
          const LatLng(AppConfig.defaultMapLat, AppConfig.defaultMapLng);
      setState(() {
        _satelliteZoom = (_satelliteZoom + 1).clamp(10.0, 17.0);
      });
      _satelliteMapController.move(center, _satelliteZoom);
      return;
    }
    setState(() {
      _zoom = (_zoom + 0.2).clamp(0.7, 1.6);
    });
  }

  void _zoomOut() {
    if (_background == _RideBackground.satellite) {
      final center = _trainPosition ??
          const LatLng(AppConfig.defaultMapLat, AppConfig.defaultMapLng);
      setState(() {
        _satelliteZoom = (_satelliteZoom - 1).clamp(10.0, 17.0);
      });
      _satelliteMapController.move(center, _satelliteZoom);
      return;
    }
    setState(() {
      _zoom = (_zoom - 0.2).clamp(0.7, 1.6);
    });
  }

  /// Satellite background: Esri World Imagery under the stylised 3D
  /// train (drawn, not a real 3D satellite engine). The train marker
  /// sits at the live GPS point when available, otherwise at the
  /// timetable estimate; when no position can be computed the map
  /// centres on Bangladesh and says so.
  Widget _satelliteScene(
    BuildContext context,
    AppState appState,
    dynamic strings,
  ) {
    final center = _trainPosition ??
        const LatLng(AppConfig.defaultMapLat, AppConfig.defaultMapLng);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          FlutterMap(
            mapController: _satelliteMapController,
            options: MapOptions(
              initialCenter: center,
              initialZoom: _satelliteZoom,
            ),
            children: [
              TileLayer(
                urlTemplate: MapType.esriImageryUrlTemplate,
                userAgentPackageName: 'com.mehedi364.traintracker',
              ),
              if (_trainPosition != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _trainPosition!,
                      width: 130,
                      height: 64,
                      alignment: Alignment.center,
                      child: CustomPaint(
                        painter: _TrainOnlyPainter(
                          trainColor: appState.trainColor,
                          isNight: _isNight,
                        ),
                        size: const Size(130, 64),
                      ),
                    ),
                  ],
                ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution(strings.get('esri_attribution')),
                ],
              ),
            ],
          ),
          if (_trainPosition == null)
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    strings.get('ride_3d_no_position'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          Positioned(
            left: 12,
            bottom: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                strings.get('ride_3d_satellite_note'),
                style: const TextStyle(color: Colors.white, fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Bottom card: next station, distance, ETA, delay/speed, progress
  /// bar and the Details / Chat buttons.
  Widget _bottomCard(
    BuildContext context,
    TrainDetail detail,
    JourneyProgress progress,
    dynamic strings,
    String lang,
    AppState appState,
  ) {
    final next = progress.nextStop;
    final eta = progress.expectedArrivalNextStop;
    final distanceText = progress.totalDistanceKm == null
        ? strings.get('not_verified')
        : '${(progress.distanceCoveredKm ?? 0).toStringAsFixed(0)}'
            ' / ${progress.totalDistanceKm!.toStringAsFixed(0)} '
            '${strings.get('km')}';
    final delayText = progress.delayMinutes == null
        ? strings.get('not_available')
        : progress.delayMinutes == 0
            ? strings.get('on_time')
            : strings.get('minutes_late', {'n': '${progress.delayMinutes}'});

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.get('next_stop'),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      Text(
                        next?.station.nameFor(lang) ?? '—',
                        style: Theme.of(context).textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        eta != null
                            ? appState.formatTimeOfDay(eta)
                            : (next?.arrivalTime ??
                                next?.departureTime ??
                                '—'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _speedKmh == null
                          ? '—'
                          : '${_speedKmh!.toStringAsFixed(0)} '
                              '${strings.get('kmh')}',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      delayText,
                      style: TextStyle(
                        color: (progress.delayMinutes ?? 0) > 0
                            ? Colors.red.shade700
                            : Colors.green.shade700,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: progress.progressFraction,
              color: appState.trainColor,
            ),
            const SizedBox(height: 4),
            Text(
              '${(progress.progressFraction * 100).toStringAsFixed(0)}%  ·  '
              '$distanceText',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pushNamed(
                      context,
                      '/train',
                      arguments: detail.train.slug,
                    ),
                    icon: const Icon(Icons.info_outline),
                    label: Text(strings.get('ride_3d_details')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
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
                    label: Text(strings.get('ride_3d_chat')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Perspective painter with two camera views.
///
/// Chase view: two rails converge to a vanishing point near the top;
/// stations sit on the centre line at a depth computed from their route
/// distance. Side view: the track runs horizontally across the screen
/// and the train is drawn in profile, moving left to right.
///
/// Day = light sky and fields; night = dark sky with stars, lit train
/// windows and (side view) a headlight beam. This is a CustomPainter
/// schematic — not a real 3D engine.
class _Route3DPainter extends CustomPainter {
  _Route3DPainter({
    required this.stops,
    required this.progressFraction,
    required this.nextStopIndex,
    required this.lastPassedIndex,
    required this.language,
    required this.trainColor,
    required this.isNight,
    required this.camera,
  });

  final List<TrainStop> stops;
  final double progressFraction;
  final int? nextStopIndex;
  final int? lastPassedIndex;
  final String language;
  final Color trainColor;
  final bool isNight;
  final _RideCamera camera;

  /// Depth (0 = near/bottom, 1 = far/top) for a route fraction.
  double _yFor(double fraction, double yNear, double yFar) =>
      yNear - (yNear - yFar) * fraction;

  double _scaleFor(double fraction) => 1.0 - 0.82 * fraction;

  Color get _skyColor =>
      isNight ? const Color(0xFF0B1D33) : const Color(0xFFE8F1EC);
  Color get _groundColor =>
      isNight ? const Color(0xFF16283D) : const Color(0xFFD8E4DA);
  Color get _railColor =>
      isNight ? const Color(0xFF7A8A99) : const Color(0xFF5B6B60);
  Color get _sleeperColor =>
      isNight ? const Color(0xFF4A5A6A) : const Color(0xFF8A9A8E);
  Color get _labelColor =>
      isNight ? Colors.white70 : Colors.black87;
  Color get _windowColor =>
      isNight ? const Color(0xFFFFD98A) : Colors.white70;

  @override
  void paint(Canvas canvas, Size size) {
    if (camera == _RideCamera.side) {
      _paintSide(canvas, size);
    } else {
      _paintChase(canvas, size);
    }
  }

  void _paintChase(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final vanishing = Offset(w / 2, h * 0.10);
    final yNear = h * 0.94;
    final yFar = h * 0.10;

    final totalDistance = stops.isEmpty
        ? 1.0
        : (stops.last.distanceKm ?? 0) > 0
            ? stops.last.distanceKm!
            : stops.length.toDouble();

    // Sky + ground.
    final skyPaint = Paint()..color = _skyColor;
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), skyPaint);
    if (isNight) _paintStars(canvas, size);
    final groundPaint = Paint()..color = _groundColor;
    final groundPath = Path()
      ..moveTo(0, yNear)
      ..lineTo(w, yNear)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(groundPath, groundPaint);

    // Rails converging to the vanishing point.
    final railPaint = Paint()
      ..color = _railColor
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(w * 0.18, yNear), vanishing, railPaint);
    canvas.drawLine(Offset(w * 0.82, yNear), vanishing, railPaint);

    // Sleepers (cross ties) at regular fractions.
    final sleeperPaint = Paint()
      ..color = _sleeperColor
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    for (var i = 0; i <= 20; i++) {
      final f = i / 20;
      final y = _yFor(f, yNear, yFar);
      final halfWidth = (w * 0.32) * _scaleFor(f);
      canvas.drawLine(
        Offset(w / 2 - halfWidth, y),
        Offset(w / 2 + halfWidth, y),
        sleeperPaint,
      );
    }

    // Stations.
    for (var i = 0; i < stops.length; i++) {
      final stop = stops[i];
      final distance = stop.distanceKm ?? i.toDouble();
      final fraction =
          (distance / totalDistance).clamp(0.0, 1.0).toDouble();
      final y = _yFor(fraction, yNear, yFar);
      final scale = _scaleFor(fraction);
      final isPassed =
          lastPassedIndex != null && i <= lastPassedIndex!;
      final isNext = nextStopIndex == i;
      final color = isNext
          ? Colors.amber.shade700
          : isPassed
              ? Colors.green.shade700
              : Colors.grey.shade500;
      final dotPaint = Paint()..color = color;
      canvas.drawCircle(Offset(w / 2, y), 5 * scale + 3, dotPaint);
      // Label, alternating sides so neighbours don't collide.
      final label = stop.station.nameFor(language);
      final textPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: isNext ? Colors.amber.shade700 : _labelColor,
            fontSize: 11 * scale + 4,
            fontWeight: isNext ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final leftSide = i.isEven;
      final labelX = leftSide
          ? w / 2 - 14 * scale - textPainter.width
          : w / 2 + 14 * scale;
      textPainter.paint(
        canvas,
        Offset(labelX.clamp(0.0, w - textPainter.width), y - 8),
      );
    }

    // Train marker at the progress fraction.
    final trainY = _yFor(progressFraction, yNear, yFar);
    final trainScale = _scaleFor(progressFraction);
    final trainPaint = Paint()..color = trainColor;
    final trainRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w / 2, trainY),
        width: 46 * trainScale + 14,
        height: 26 * trainScale + 8,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(trainRect, trainPaint);
    final goldPaint = Paint()
      ..color = const Color(0xFFC9A227)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRRect(trainRect, goldPaint);
    // Window (lit warm at night).
    final windowPaint = Paint()..color = _windowColor;
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(w / 2, trainY - 2),
        width: 20 * trainScale + 6,
        height: 10 * trainScale + 3,
      ),
      windowPaint,
    );
    // Direction arrow above the train.
    final arrowPaint = Paint()
      ..color = trainColor
      ..style = PaintingStyle.fill;
    final arrowPath = Path()
      ..moveTo(w / 2, trainY - 26 * trainScale - 12)
      ..lineTo(w / 2 - 6, trainY - 16 * trainScale - 8)
      ..lineTo(w / 2 + 6, trainY - 16 * trainScale - 8)
      ..close();
    canvas.drawPath(arrowPath, arrowPaint);
  }

  /// Side view: the track runs horizontally; the train is drawn in
  /// profile and moves left to right with progress.
  void _paintSide(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final trackY = h * 0.55;

    final totalDistance = stops.isEmpty
        ? 1.0
        : (stops.last.distanceKm ?? 0) > 0
            ? stops.last.distanceKm!
            : stops.length.toDouble();

    // Sky + ground.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()..color = _skyColor,
    );
    if (isNight) _paintStars(canvas, size);
    canvas.drawRect(
      Rect.fromLTWH(0, trackY + 30, w, h - trackY - 30),
      Paint()..color = _groundColor,
    );

    // Rails (two horizontal lines) + sleepers.
    final railPaint = Paint()
      ..color = _railColor
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(0, trackY - 6), Offset(w, trackY - 6), railPaint);
    canvas.drawLine(Offset(0, trackY + 6), Offset(w, trackY + 6), railPaint);
    final sleeperPaint = Paint()
      ..color = _sleeperColor
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (var i = 0; i <= 24; i++) {
      final x = w * i / 24;
      canvas.drawLine(
        Offset(x, trackY - 10),
        Offset(x, trackY + 10),
        sleeperPaint,
      );
    }

    // Stations along the track.
    for (var i = 0; i < stops.length; i++) {
      final stop = stops[i];
      final distance = stop.distanceKm ?? i.toDouble();
      final fraction =
          (distance / totalDistance).clamp(0.0, 1.0).toDouble();
      final x = (w * 0.06 + fraction * w * 0.88).clamp(8.0, w - 8);
      final isPassed =
          lastPassedIndex != null && i <= lastPassedIndex!;
      final isNext = nextStopIndex == i;
      final color = isNext
          ? Colors.amber.shade700
          : isPassed
              ? Colors.green.shade700
              : Colors.grey.shade500;
      canvas.drawCircle(Offset(x, trackY), 6, Paint()..color = color);
      final label = stop.station.nameFor(language);
      final textPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: isNext ? Colors.amber.shade700 : _labelColor,
            fontSize: 11,
            fontWeight: isNext ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final above = i.isEven;
      textPainter.paint(
        canvas,
        Offset(
          (x - textPainter.width / 2).clamp(0.0, w - textPainter.width),
          above ? trackY - 28 : trackY + 16,
        ),
      );
    }

    // Train in profile, moving left to right with progress.
    final trainW = math.min(w * 0.42, 210.0);
    final trainH = 34.0;
    final trainX =
        (w * 0.06 + progressFraction * w * 0.88).clamp(trainW / 2 + 4, w - trainW / 2 - 4);
    final trainRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(trainX, trackY - 24),
        width: trainW,
        height: trainH,
      ),
      const Radius.circular(8),
    );
    canvas.drawRRect(trainRect, Paint()..color = trainColor);
    canvas.drawRRect(
      trainRect,
      Paint()
        ..color = const Color(0xFFC9A227)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    // Windows (lit warm at night).
    final windowPaint = Paint()..color = _windowColor;
    const windows = 4;
    for (var i = 0; i < windows; i++) {
      final wx = trainX - trainW / 2 + 16 + i * (trainW - 32) / windows;
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(wx, trackY - 28),
          width: (trainW - 32) / windows * 0.6,
          height: 12,
        ),
        windowPaint,
      );
    }
    // Headlight beam at night, from the front (right) of the train.
    if (isNight) {
      final beamPaint = Paint()
        ..color = const Color(0x33FFEB9B)
        ..style = PaintingStyle.fill;
      final beamPath = Path()
        ..moveTo(trainX + trainW / 2, trackY - 24)
        ..lineTo(trainX + trainW / 2 + 90, trackY - 44)
        ..lineTo(trainX + trainW / 2 + 90, trackY - 4)
        ..close();
      canvas.drawPath(beamPath, beamPaint);
      canvas.drawCircle(
        Offset(trainX + trainW / 2 - 2, trackY - 24),
        4,
        Paint()..color = const Color(0xFFFFF3C4),
      );
    }
  }

  /// Deterministic star field for the night scene.
  void _paintStars(Canvas canvas, Size size) {
    final random = math.Random(42);
    final starPaint = Paint()..color = Colors.white70;
    for (var i = 0; i < 36; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height * 0.4;
      canvas.drawCircle(Offset(x, y), 1.2, starPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _Route3DPainter oldDelegate) =>
      oldDelegate.progressFraction != progressFraction ||
      oldDelegate.nextStopIndex != nextStopIndex ||
      oldDelegate.lastPassedIndex != lastPassedIndex ||
      oldDelegate.trainColor != trainColor ||
      oldDelegate.isNight != isNight ||
      oldDelegate.camera != camera ||
      oldDelegate.stops != stops;
}

/// The stylised 3D train on its own, for the satellite background:
/// a profile view (body, gold trim, lit windows at night) centred in
/// the marker. The train is DRAWN — it is not a real 3D model.
class _TrainOnlyPainter extends CustomPainter {
  _TrainOnlyPainter({required this.trainColor, required this.isNight});

  final Color trainColor;
  final bool isNight;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w / 2, h / 2 - 4),
        width: w * 0.86,
        height: 34,
      ),
      const Radius.circular(8),
    );
    canvas.drawRRect(bodyRect, Paint()..color = trainColor);
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..color = const Color(0xFFC9A227)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    // Windows (lit warm at night).
    final windowPaint = Paint()
      ..color = isNight ? const Color(0xFFFFD98A) : Colors.white70;
    const windows = 4;
    for (var i = 0; i < windows; i++) {
      final wx = w / 2 - w * 0.86 / 2 + 14 + i * (w * 0.86 - 28) / windows;
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(wx, h / 2 - 8),
          width: (w * 0.86 - 28) / windows * 0.6,
          height: 12,
        ),
        windowPaint,
      );
    }
    // Wheels.
    final wheelPaint = Paint()..color = Colors.black87;
    for (final wx in [w * 0.28, w * 0.72]) {
      canvas.drawCircle(Offset(wx, h / 2 + 16), 5, wheelPaint);
    }
    // Direction arrow above the train.
    final arrowPaint = Paint()
      ..color = trainColor
      ..style = PaintingStyle.fill;
    final arrowPath = Path()
      ..moveTo(w / 2, h / 2 - 30)
      ..lineTo(w / 2 - 6, h / 2 - 22)
      ..lineTo(w / 2 + 6, h / 2 - 22)
      ..close();
    canvas.drawPath(arrowPath, arrowPaint);
  }

  @override
  bool shouldRepaint(covariant _TrainOnlyPainter oldDelegate) =>
      oldDelegate.trainColor != trainColor ||
      oldDelegate.isNight != isNight;
}
