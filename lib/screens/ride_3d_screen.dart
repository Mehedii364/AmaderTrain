import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../map/estimated_position.dart';
import '../map/map_type.dart';
import '../map/ride_motion.dart';
import '../models/coach_formation.dart';
import '../models/journey.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/notification_settings_service.dart';
import '../widgets/coach_strip.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';
import '../widgets/live_badge.dart';

/// 3D ride view — the train moving like a real train (v2.0.7 rebuild).
///
/// A premium pseudo-3D scene (CustomPainter, no 3D engine): a
/// locomotive and lettered coaches run on a gently curving track.
/// Motion is continuous and physical — the train accelerates away
/// from stations, cruises, brakes into the next stop and stands at
/// the platform during dwells (see ride_motion.dart). Coaches are
/// sampled along the track curve at their own distances, so the
/// train bends through curves with real bogie articulation; scenery
/// (sleepers, poles, trees, signals, stations) flows past with
/// parallax at the train's speed.
///
/// Cameras: chase (behind the train), side (tracking profile — drag
/// to pan along the train) and driver (cab view). Day/night toggle,
/// zoom, alert-sound toggle and the satellite background (Esri
/// imagery + drawn train, labelled as such) are kept from v2.0.4.
///
/// Coach positions: every coach shows its Bangla letter; tap a coach
/// in the scene or in the coach strip to highlight it and see where
/// it sits (সামনে/মাঝখানে/পেছনে). The formation is a TYPICAL
/// intercity rake, labelled as such — the dataset has no verified
/// per-train compositions.
///
/// Honesty: position comes from the timetable (shifted by the live
/// delay estimate when a passenger report exists). This is a
/// schematic ride, not the train's real geographic position; the
/// satellite background uses live GPS / timetable estimate exactly
/// as before.
class Ride3DScreen extends StatefulWidget {
  const Ride3DScreen({super.key, required this.slug});

  final String slug;

  @override
  State<Ride3DScreen> createState() => _Ride3DScreenState();
}

enum _RideCamera { chase, side, driver }

/// Background of the 3D ride: the schematic CustomPainter scene, or
/// Esri satellite imagery with the stylised train drawn on top.
enum _RideBackground { schematic, satellite }

/// Mutable scene state repainted every frame by the ride ticker.
/// The painters read from here; the screen updates it per tick.
class _RideScene extends ChangeNotifier {
  List<TrainStop> stops = const [];
  List<double> fractions = const [];
  double routeLengthMeters = 1;
  RideMotion motion = const RideMotion(
    phase: RidePhase.notStarted,
    routeFraction: 0,
    targetSpeedKmh: 0,
  );

  /// Locomotive-front distance along the route, metres.
  double headDistance = 0;

  /// Smoothed speed for effects (sway, shake, exhaust), km/h.
  double speedKmh = 0;

  /// Seconds since the scene started (drives sway/clouds/stars).
  double elapsed = 0;

  /// Side-camera pan along the train, metres from the locomotive
  /// front toward the rear. Eased toward [sidePanTarget].
  double sidePan = 0;
  double sidePanTarget = 0;

  /// Coach screen rects from the last paint, aligned with the
  /// formation indices (null = off-screen). Filled by the painters
  /// for tap hit-testing.
  List<Rect?> coachRects = const [];

  void tick() => notifyListeners();
}

class _Ride3DScreenState extends State<Ride3DScreen>
    with SingleTickerProviderStateMixin {
  late Future<TrainDetail> _future;
  Timer? _timer;
  JourneyProgress? _progress;
  double? _speedKmh;
  bool _hasLive = false;
  // Offline cache state: when the live position came from the
  // on-device cache, the UI shows the "সর্বশেষ হালনাগাদ" time.
  DateTime? _cachedAt;
  bool _isNight = false;
  _RideCamera _camera = _RideCamera.chase;
  double _zoom = 1.0;
  _RideBackground _background = _RideBackground.schematic;
  LatLng? _trainPosition;
  int? _selectedCoach;
  final MapController _satelliteMapController = MapController();
  double _satelliteZoom = 13;

  final _RideScene _scene = _RideScene();
  final SpeedSmoother _smoother = SpeedSmoother();
  late final AnimationController _ticker;
  DateTime _lastFrame = DateTime.now();
  TrainDetail? _sceneDetail;

  @override
  void initState() {
    super.initState();
    _future = context.read<ApiService>().getTrainDetail(widget.slug);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onFrame)
      ..repeat();
    _tick();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ticker.dispose();
    _scene.dispose();
    _satelliteMapController.dispose();
    super.dispose();
  }

  /// Per-frame scene update: continuous motion from the timetable
  /// (shifted by the live delay when known), smoothed speed for
  /// effects, eased side-camera pan.
  void _onFrame() {
    final detail = _sceneDetail;
    if (detail == null || detail.stops.isEmpty) return;
    final now = DateTime.now();
    final dt = now.difference(_lastFrame).inMilliseconds / 1000.0;
    _lastFrame = now;
    if (dt <= 0 || dt > 1) return;

    final motion = computeRideMotion(
      stops: detail.stops,
      journeyDate: DateTime(now.year, now.month, now.day),
      now: now,
      liveDelayMinutes: _progress?.delayMinutes,
    );
    _scene.motion = motion;
    _scene.headDistance = motion.routeFraction * _scene.routeLengthMeters;

    // Effects speed: prefer the real live speed while running;
    // otherwise the motion model's profile speed. The bottom card
    // keeps its own honest speed readout regardless.
    final targetSpeed = (_hasLive && _speedKmh != null && motion.phase == RidePhase.running)
        ? _speedKmh!
        : motion.targetSpeedKmh;
    _scene.speedKmh = _smoother.advance(dt, targetSpeed);
    _scene.elapsed += dt;

    // Ease the side-camera pan toward its target (selected coach).
    final panDelta = _scene.sidePanTarget - _scene.sidePan;
    if (panDelta.abs() > 0.05) {
      _scene.sidePan += panDelta * math.min(1.0, dt * 3.2);
    } else {
      _scene.sidePan = _scene.sidePanTarget;
    }
    _scene.tick();
  }

  void _syncScene(TrainDetail detail) {
    if (identical(_sceneDetail, detail)) return;
    _sceneDetail = detail;
    _scene.stops = detail.stops;
    _scene.fractions = stopRouteFractions(detail.stops);
    _scene.routeLengthMeters = sceneRouteLengthMeters(detail.stops);
    _smoother.reset();
    _lastFrame = DateTime.now();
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
        _cachedAt = liveStatus.fromCache ? liveStatus.cachedAt : null;
      });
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
      _sceneDetail = null;
    });
    _tick();
  }

  void _selectCoach(int? index, List<CoachUnit> formation) {
    setState(() => _selectedCoach = index);
    if (index != null) {
      // Pan the side camera so the chosen coach is centred.
      _scene.sidePanTarget =
          math.max(0, index * _vehicleLength - _vehicleLength * 2.2);
    }
  }

  static const double _vehicleLength = 24;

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
          _syncScene(detail);
          final formation = formationForTrainType(detail.train.trainType);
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
                    if (_cachedAt != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(Icons.history, size: 16),
                          const SizedBox(width: 6),
                          Text(
                            strings.get('last_updated', {
                              'date': appState.formatTimeOfDay(_cachedAt!),
                            }),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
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
                              ButtonSegment(
                                value: _RideCamera.driver,
                                icon: const Icon(Icons.speed, size: 18),
                                label: Text(strings.get('ride_3d_driver')),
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
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Stack(
                    children: [
                      if (_background == _RideBackground.satellite)
                        _satelliteScene(context, appState, strings, formation)
                      else
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          // GestureDetector sits INSIDE Transform.scale
                          // so tap positions arrive in painter
                          // coordinates (coachRects) at any zoom.
                          child: Transform.scale(
                            scale: _zoom,
                            alignment: Alignment.center,
                            child: GestureDetector(
                              onTapDown: (details) =>
                                  _onSceneTap(details, formation),
                              onHorizontalDragUpdate: _camera == _RideCamera.side
                                  ? (details) {
                                      // Drag pans along the train.
                                      _scene.sidePanTarget =
                                          (_scene.sidePanTarget -
                                                  details.delta.dx * 0.35)
                                              .clamp(
                                        0.0,
                                        formation.length * _vehicleLength,
                                      );
                                    }
                                  : null,
                              child: CustomPaint(
                                painter: _RideScenePainter(
                                  scene: _scene,
                                  formation: formation,
                                  language: lang,
                                  trainColor: appState.trainColor,
                                  isNight: _isNight,
                                  camera: _camera,
                                  selectedCoach: _selectedCoach,
                                ),
                                size: Size.infinite,
                              ),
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
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: CoachPositionCard(
                  formation: formation,
                  strings: strings,
                  selectedIndex: _selectedCoach,
                  onSelect: (index) => _selectCoach(index, formation),
                  trainColor: appState.trainColor,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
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

  /// Tap on the scene: select the coach whose painted rect was hit.
  void _onSceneTap(TapDownDetails details, List<CoachUnit> formation) {
    final rects = _scene.coachRects;
    for (var i = rects.length - 1; i >= 0; i--) {
      final rect = rects[i];
      if (rect != null && rect.contains(details.localPosition)) {
        _selectCoach(_selectedCoach == i ? null : i, formation);
        return;
      }
    }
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

  /// Satellite background: Esri World Imagery under the stylised
  /// train (drawn, not a real 3D satellite engine).
  Widget _satelliteScene(
    BuildContext context,
    AppState appState,
    AppStrings strings,
    List<CoachUnit> formation,
  ) {
    final center = _trainPosition ??
        const LatLng(AppConfig.defaultMapLat, AppConfig.defaultMapLng);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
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
                      width: 170,
                      height: 72,
                      alignment: Alignment.center,
                      child: CustomPaint(
                        painter: _TrainOnlyPainter(
                          formation: formation,
                          trainColor: appState.trainColor,
                          isNight: _isNight,
                          selectedCoach: _selectedCoach,
                        ),
                        size: const Size(170, 72),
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
    AppStrings strings,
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

// ---------------------------------------------------------------------------
// Scene painters
// ---------------------------------------------------------------------------

const double _vehicleLen = 24;
const double _locoLen = 21;
const double _coachWidthM = 3.2;
const double _coachHeightM = 3.9;
const Color _gold = Color(0xFFC9A227);

Color _shade(Color c, double factor) {
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withLightness((hsl.lightness * factor).clamp(0.0, 1.0))
      .toColor();
}

int _hash(int n) => (n * 2654435761) % 1000;

/// Premium pseudo-3D ride scene: chase, side and driver cameras over
/// one shared world model (curved track, articulated coaches,
/// parallax scenery, stations). Repaints from the scene notifier.
class _RideScenePainter extends CustomPainter {
  _RideScenePainter({
    required this.scene,
    required this.formation,
    required this.language,
    required this.trainColor,
    required this.isNight,
    required this.camera,
    required this.selectedCoach,
  }) : super(repaint: scene);

  final _RideScene scene;
  final List<CoachUnit> formation;
  final String language;
  final Color trainColor;
  final bool isNight;
  final _RideCamera camera;
  final int? selectedCoach;

  AppStrings get _strings => AppStrings(language);

  double get _speedFactor => (scene.speedKmh / 90).clamp(0.0, 1.0);

  // Palette ------------------------------------------------------------
  Color get _windowColor =>
      isNight ? const Color(0xFFFFD98A) : const Color(0xFFDCEEF7);
  Color get _roofColor =>
      isNight ? const Color(0xFF39465A) : const Color(0xFFD7DEE6);
  Color get _underColor => const Color(0xFF1D2126);
  Color get _railColor =>
      isNight ? const Color(0xFF8FA3B5) : const Color(0xFF707880);
  Color get _sleeperColor =>
      isNight ? const Color(0xFF46566B) : const Color(0xFF7A6A55);
  Color get _ballastColor =>
      isNight ? const Color(0xFF2A3648) : const Color(0xFF9A9184);
  Color get _labelColor => isNight ? Colors.white : Colors.black87;

  @override
  void paint(Canvas canvas, Size size) {
    scene.coachRects = List<Rect?>.filled(formation.length, null);
    // Subtle camera shake that grows with speed.
    final shake = _speedFactor;
    final dx = math.sin(scene.elapsed * 23.7) * 0.7 * shake;
    final dy = math.sin(scene.elapsed * 29.3) * 0.5 * shake;
    canvas.save();
    canvas.translate(dx, dy);
    switch (camera) {
      case _RideCamera.chase:
        _paintChase(canvas, size);
      case _RideCamera.side:
        _paintSide(canvas, size);
      case _RideCamera.driver:
        _paintDriver(canvas, size);
    }
    canvas.restore();
    _paintVignette(canvas, size);
  }

  // Shared helpers ------------------------------------------------------

  void _drawText(
    Canvas canvas,
    String text,
    Offset center,
    double fontSize,
    Color color, {
    bool bold = false,
  }) {
    if (text.isEmpty || fontSize < 5) return;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          height: 1.05,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  void _paintSky(Canvas canvas, Size size, double horizonY) {
    final rect = Rect.fromLTWH(0, 0, size.width, horizonY + 2);
    final gradient = isNight
        ? const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF07142B), Color(0xFF12294D), Color(0xFF1D3A63)],
          )
        : const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF9FD3EE), Color(0xFFCFEDF7), Color(0xFFFFF1CF)],
          );
    canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
    if (isNight) {
      _paintStars(canvas, size, horizonY);
      // Moon.
      final moonC = Offset(size.width * 0.82, horizonY * 0.34);
      canvas.drawCircle(
        moonC,
        16,
        Paint()..color = const Color(0xFFF5EFCE).withOpacity(0.25),
      );
      canvas.drawCircle(moonC, 11, Paint()..color = const Color(0xFFF8F3D8));
      canvas.drawCircle(
        moonC + const Offset(5, -3),
        9,
        Paint()..color = const Color(0xFF12294D),
      );
    } else {
      // Sun with soft halo.
      final sunC = Offset(size.width * 0.80, horizonY * 0.36);
      canvas.drawCircle(
        sunC,
        30,
        Paint()..color = const Color(0xFFFFE9A8).withOpacity(0.35),
      );
      canvas.drawCircle(sunC, 17, Paint()..color = const Color(0xFFFFDF7E));
      _paintClouds(canvas, size, horizonY);
    }
  }

  void _paintStars(Canvas canvas, Size size, double horizonY) {
    final random = math.Random(42);
    final paint = Paint()..color = Colors.white70;
    for (var i = 0; i < 46; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * horizonY * 0.92;
      final twinkle = 0.7 + 0.3 * math.sin(scene.elapsed * 2 + i);
      canvas.drawCircle(Offset(x, y), 1.1 * twinkle, paint);
    }
  }

  void _paintClouds(Canvas canvas, Size size, double horizonY) {
    final paint = Paint()..color = Colors.white.withOpacity(0.85);
    for (var i = 0; i < 4; i++) {
      final drift = (scene.elapsed * (2.2 + i * 0.7)) % (size.width + 160);
      final x = size.width + 80 - drift;
      final y = horizonY * (0.16 + i * 0.13);
      final s = 0.7 + i * 0.16;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: 74 * s, height: 20 * s),
        paint,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + 22 * s, y - 6 * s),
          width: 46 * s,
          height: 17 * s,
        ),
        paint,
      );
    }
  }

  /// Two soft hill silhouettes at the horizon, parallax-shifted.
  void _paintHills(Canvas canvas, Size size, double horizonY, double parallax) {
    final layers = <(Color, double, double)>[
      (isNight ? const Color(0xFF16304F) : const Color(0xFFA9C7A4), 0.5, 26),
      (isNight ? const Color(0xFF10263F) : const Color(0xFF7FA98C), 1.0, 40),
    ];
    for (final (color, speedFactor, amp) in layers) {
      final path = Path()..moveTo(0, horizonY + 2);
      final phase = parallax * speedFactor;
      for (var x = 0.0; x <= size.width; x += 14) {
        final y = horizonY -
            amp *
                (0.45 +
                    0.55 *
                        (0.5 +
                            0.5 *
                                math.sin(
                                  (x + phase) / 130 + speedFactor * 2,
                                )));
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, horizonY + 2)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  void _paintVignette(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final gradient = RadialGradient(
      center: Alignment.center,
      radius: 1.05,
      colors: [Colors.transparent, Colors.black.withOpacity(0.14)],
      stops: const [0.72, 1.0],
    );
    canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
  }

  // Perspective helpers (chase + driver) --------------------------------

  double _p(double d) => 1 / (1 + math.max(0, d) / 34);

  double _yAt(double d, double horizonY, double h) =>
      horizonY + (h * 1.05 - horizonY) * _p(d);

  double _ppm(double d, double w) => w * 0.30 * _p(d);

  double _xAt(double lateral, double d, double camLat, double w) =>
      w / 2 + (lateral - camLat) * _ppm(d, w);

  /// Station world distance (metres from route start).
  double _stationDistance(int index) =>
      scene.fractions[index] * scene.routeLengthMeters;

  // Chase camera ----------------------------------------------------------

  void _paintChase(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final horizonY = h * 0.40;
    final trainLength = formation.length * _vehicleLen;
    final camDist = scene.headDistance - trainLength - 30;
    final camLat = trackLateralAt(camDist);

    _paintSky(canvas, size, horizonY);
    _paintHills(canvas, size, horizonY, camDist * 0.4);

    // Ground base.
    canvas.drawRect(
      Rect.fromLTWH(0, horizonY, w, h - horizonY),
      Paint()..color = isNight ? const Color(0xFF14273C) : const Color(0xFFB7CF9E),
    );

    _paintFields(canvas, size, horizonY, camDist, camLat);
    _paintTrack(canvas, size, horizonY, camDist, camLat);
    _paintScenery(canvas, size, horizonY, camDist, camLat);
    _paintStations(canvas, size, horizonY, camDist, camLat);

    // Headlight spill on the track ahead (night).
    if (isNight) {
      final locoFrontD = scene.headDistance - camDist;
      final spill = Path()
        ..moveTo(_xAt(trackLateralAt(scene.headDistance) - 1.6, locoFrontD, camLat, w),
            _yAt(locoFrontD, horizonY, h))
        ..lineTo(_xAt(trackLateralAt(scene.headDistance + 60) - 4.5, locoFrontD + 60, camLat, w),
            _yAt(locoFrontD + 60, horizonY, h))
        ..lineTo(_xAt(trackLateralAt(scene.headDistance + 60) + 4.5, locoFrontD + 60, camLat, w),
            _yAt(locoFrontD + 60, horizonY, h))
        ..lineTo(_xAt(trackLateralAt(scene.headDistance) + 1.6, locoFrontD, camLat, w),
            _yAt(locoFrontD, horizonY, h))
        ..close();
      canvas.drawPath(
        spill,
        Paint()..color = const Color(0xFFFFE9A8).withOpacity(0.16),
      );
    }

    // Vehicles far-to-near (locomotive first).
    for (var i = 0; i < formation.length; i++) {
      _paintVehicleChase(canvas, size, horizonY, camDist, camLat, i);
    }

    if (scene.speedKmh > 72) _paintSpeedLines(canvas, size);
  }

  void _paintFields(
    Canvas canvas,
    Size size,
    double horizonY,
    double camDist,
    double camLat,
  ) {
    final w = size.width;
    final h = size.height;
    final shades = isNight
        ? [const Color(0xFF16293F), const Color(0xFF132539)]
        : [const Color(0xFFB7CF9E), const Color(0xFFA5C48B)];
    const slot = 90.0;
    final firstSlot = (camDist / slot).floor();
    for (var s = firstSlot + 4; s >= firstSlot; s--) {
      final d1 = s * slot - camDist;
      final d2 = d1 + slot;
      if (d2 < 0 || d1 > 320) continue;
      final paint = Paint()..color = shades[s.abs() % 2];
      for (final side in [-1, 1]) {
        final lat1 = trackLateralAt(camDist + d1);
        final lat2 = trackLateralAt(camDist + d2);
        final inner1 = lat1 + side * 3.4;
        final inner2 = lat2 + side * 3.4;
        final outer1 = lat1 + side * 90;
        final outer2 = lat2 + side * 90;
        final path = Path()
          ..moveTo(_xAt(inner1, d1, camLat, w), _yAt(d1, horizonY, h))
          ..lineTo(_xAt(outer1, d1, camLat, w), _yAt(d1, horizonY, h))
          ..lineTo(_xAt(outer2, d2, camLat, w), _yAt(d2, horizonY, h))
          ..lineTo(_xAt(inner2, d2, camLat, w), _yAt(d2, horizonY, h))
          ..close();
        canvas.drawPath(path, paint);
      }
    }
  }

  void _paintTrack(
    Canvas canvas,
    Size size,
    double horizonY,
    double camDist,
    double camLat,
  ) {
    final w = size.width;
    final h = size.height;

    // Ballast bed.
    final ballast = Path();
    const samples = [0.0, 8.0, 18.0, 32.0, 52.0, 80.0, 120.0, 180.0, 260.0, 340.0];
    for (var i = 0; i < samples.length; i++) {
      final d = samples[i];
      final lat = trackLateralAt(camDist + d) - 2.7;
      final pt = Offset(_xAt(lat, d, camLat, w), _yAt(d, horizonY, h));
      if (i == 0) {
        ballast.moveTo(pt.dx, pt.dy);
      } else {
        ballast.lineTo(pt.dx, pt.dy);
      }
    }
    for (var i = samples.length - 1; i >= 0; i--) {
      final d = samples[i];
      final lat = trackLateralAt(camDist + d) + 2.7;
      ballast.lineTo(_xAt(lat, d, camLat, w), _yAt(d, horizonY, h));
    }
    ballast.close();
    canvas.drawPath(ballast, Paint()..color = _ballastColor);

    // Sleepers every 5 m.
    final sleeperPaint = Paint()
      ..color = _sleeperColor
      ..style = PaintingStyle.stroke;
    final firstSleeper = (camDist / 5).ceil() * 5.0;
    for (var dist = firstSleeper; dist < camDist + 320; dist += 5) {
      final d = dist - camDist;
      final lat = trackLateralAt(dist);
      final y = _yAt(d, horizonY, h);
      sleeperPaint.strokeWidth = math.max(1.0, 0.28 * _ppm(d, w));
      canvas.drawLine(
        Offset(_xAt(lat - 1.35, d, camLat, w), y),
        Offset(_xAt(lat + 1.35, d, camLat, w), y),
        sleeperPaint,
      );
    }

    // Rails.
    for (final side in [-0.84, 0.84]) {
      final rail = Path();
      for (var i = 0; i < samples.length; i++) {
        final d = samples[i];
        final lat = trackLateralAt(camDist + d) + side;
        final pt = Offset(_xAt(lat, d, camLat, w), _yAt(d, horizonY, h));
        if (i == 0) {
          rail.moveTo(pt.dx, pt.dy);
        } else {
          rail.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        rail,
        Paint()
          ..color = _railColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
    }
  }

  void _paintScenery(
    Canvas canvas,
    Size size,
    double horizonY,
    double camDist,
    double camLat,
  ) {
    final w = size.width;
    final h = size.height;
    const slot = 26.0;
    final firstSlot = (camDist / slot).floor();
    // Far-to-near.
    for (var s = firstSlot + 13; s >= firstSlot; s--) {
      final dist = s * slot;
      final d = dist - camDist;
      if (d < 2 || d > 330) continue;
      final hash = _hash(s);
      final side = s.isEven ? -1 : 1;
      final lat = trackLateralAt(dist) + side * (5.5 + (hash % 5));
      final base = Offset(_xAt(lat, d, camLat, w), _yAt(d, horizonY, h));
      final ppm = _ppm(d, w);
      if (s % 5 == 0) {
        _paintPole(canvas, base, ppm, side);
      } else if (hash % 3 == 0) {
        _paintBush(canvas, base, ppm, hash);
      } else {
        _paintTree(canvas, base, ppm, hash);
      }
    }
    // Signals every ~500 m on the right.
    final firstSignal = (camDist / 500).floor();
    for (var s = firstSignal + 1; s >= firstSignal; s--) {
      final dist = s * 500.0 + 250;
      final d = dist - camDist;
      if (d < 4 || d > 330) continue;
      final lat = trackLateralAt(dist) + 3.4;
      final base = Offset(_xAt(lat, d, camLat, w), _yAt(d, horizonY, h));
      _paintSignal(canvas, base, _ppm(d, w));
    }
  }

  void _paintTree(Canvas canvas, Offset base, double ppm, int hash) {
    final trunkH = 2.6 * ppm;
    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(base.dx, base.dy - trunkH / 2),
        width: math.max(1.5, 0.35 * ppm),
        height: trunkH,
      ),
      Paint()..color = isNight ? const Color(0xFF2E3B2E) : const Color(0xFF6B4A2F),
    );
    final greens = isNight
        ? [const Color(0xFF1E3A2A), const Color(0xFF24452F)]
        : [const Color(0xFF3E7C43), const Color(0xFF4E9455), const Color(0xFF35703B)];
    final color = greens[hash % greens.length];
    final canopyR = (2.4 + (hash % 10) / 6) * ppm;
    final cy = base.dy - trunkH - canopyR * 0.55;
    canvas.drawCircle(Offset(base.dx, cy), canopyR, Paint()..color = color);
    canvas.drawCircle(
      Offset(base.dx - canopyR * 0.55, cy + canopyR * 0.3),
      canopyR * 0.66,
      Paint()..color = _shade(color, 1.12),
    );
    canvas.drawCircle(
      Offset(base.dx + canopyR * 0.55, cy + canopyR * 0.3),
      canopyR * 0.6,
      Paint()..color = _shade(color, 0.9),
    );
  }

  void _paintBush(Canvas canvas, Offset base, double ppm, int hash) {
    final color = isNight ? const Color(0xFF1E3A2A) : const Color(0xFF5C9A52);
    final r = (1.1 + (hash % 7) / 8) * ppm;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(base.dx, base.dy - r * 0.5),
        width: r * 2.2,
        height: r * 1.3,
      ),
      Paint()..color = color,
    );
  }

  void _paintPole(Canvas canvas, Offset base, double ppm, int side) {
    final poleH = 7.5 * ppm;
    final paint = Paint()
      ..color = isNight ? const Color(0xFF54677E) : const Color(0xFF6E6257)
      ..strokeWidth = math.max(1.2, 0.22 * ppm);
    canvas.drawLine(base, Offset(base.dx, base.dy - poleH), paint);
    final armY = base.dy - poleH + 0.7 * ppm;
    canvas.drawLine(
      Offset(base.dx - 1.3 * ppm, armY),
      Offset(base.dx + 1.3 * ppm, armY),
      paint,
    );
  }

  void _paintSignal(Canvas canvas, Offset base, double ppm) {
    final postH = 4.6 * ppm;
    canvas.drawLine(
      base,
      Offset(base.dx, base.dy - postH),
      Paint()
        ..color = isNight ? const Color(0xFF8FA3B5) : const Color(0xFF4B5563)
        ..strokeWidth = math.max(1.2, 0.2 * ppm),
    );
    final headC = Offset(base.dx, base.dy - postH - 0.5 * ppm);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: headC, width: 0.9 * ppm, height: 1.6 * ppm),
        Radius.circular(0.2 * ppm),
      ),
      Paint()..color = const Color(0xFF14181D),
    );
    final running = scene.motion.phase == RidePhase.running;
    final lightColor = running ? const Color(0xFF35D07F) : const Color(0xFFE5484D);
    if (isNight) {
      canvas.drawCircle(
        headC,
        0.85 * ppm,
        Paint()..color = lightColor.withOpacity(0.28),
      );
    }
    canvas.drawCircle(headC, 0.32 * ppm, Paint()..color = lightColor);
  }

  void _paintStations(
    Canvas canvas,
    Size size,
    double horizonY,
    double camDist,
    double camLat,
  ) {
    final w = size.width;
    final h = size.height;
    for (var i = 0; i < scene.stops.length; i++) {
      final stationDist = _stationDistance(i);
      final d = stationDist - camDist;
      if (d < -70 || d > 330) continue;
      final isNext = scene.motion.nextStopIndex == i;
      final isAt = scene.motion.atStationIndex == i;
      // Platform slab on the right of the track, stationDist ± 45 m.
      final d1 = math.max(1.0, d - 45);
      final d2 = d + 45;
      final lat1 = trackLateralAt(camDist + d1);
      final lat2 = trackLateralAt(camDist + d2);
      final platform = Path()
        ..moveTo(_xAt(lat1 + 2.4, d1, camLat, w), _yAt(d1, horizonY, h))
        ..lineTo(_xAt(lat1 + 7.5, d1, camLat, w), _yAt(d1, horizonY, h) - 0.5 * _ppm(d1, w))
        ..lineTo(_xAt(lat2 + 7.5, d2, camLat, w), _yAt(d2, horizonY, h) - 0.5 * _ppm(d2, w))
        ..lineTo(_xAt(lat2 + 2.4, d2, camLat, w), _yAt(d2, horizonY, h))
        ..close();
      canvas.drawPath(
        platform,
        Paint()
          ..color = isNight ? const Color(0xFF33465E) : const Color(0xFFCFC8B8),
      );
      // Name board at the station centre.
      if (d > 3) {
        final lat = trackLateralAt(stationDist) + 4.6;
        final base = Offset(_xAt(lat, d, camLat, w), _yAt(d, horizonY, h));
        _paintStationBoard(
          canvas,
          base,
          _ppm(d, w),
          scene.stops[i].station.nameFor(language),
          highlight: isNext || isAt,
        );
      }
    }
  }

  void _paintStationBoard(
    Canvas canvas,
    Offset base,
    double ppm,
    String name, {
    required bool highlight,
  }) {
    final postH = 3.4 * ppm;
    final postPaint = Paint()
      ..color = isNight ? const Color(0xFF8FA3B5) : const Color(0xFF4B5563)
      ..strokeWidth = math.max(1.2, 0.18 * ppm);
    canvas.drawLine(
      Offset(base.dx - 2.2 * ppm, base.dy),
      Offset(base.dx - 2.2 * ppm, base.dy - postH),
      postPaint,
    );
    canvas.drawLine(
      Offset(base.dx + 2.2 * ppm, base.dy),
      Offset(base.dx + 2.2 * ppm, base.dy - postH),
      postPaint,
    );
    final boardRect = Rect.fromCenter(
      center: Offset(base.dx, base.dy - postH - 0.7 * ppm),
      width: 6.4 * ppm,
      height: 1.5 * ppm,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(boardRect, Radius.circular(0.25 * ppm)),
      Paint()..color = isNight ? const Color(0xFF0F5132) : const Color(0xFF14532D),
    );
    if (highlight) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(boardRect, Radius.circular(0.25 * ppm)),
        Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.4, 0.16 * ppm),
      );
    }
    _drawText(
      canvas,
      name,
      boardRect.center,
      math.max(6, 0.95 * ppm),
      Colors.white,
      bold: true,
    );
    if (isNight) {
      // Lamp glow beside the board.
      canvas.drawCircle(
        Offset(base.dx + 3.4 * ppm, base.dy - postH),
        1.5 * ppm,
        Paint()..color = const Color(0xFFFFD98A).withOpacity(0.22),
      );
      canvas.drawCircle(
        Offset(base.dx + 3.4 * ppm, base.dy - postH),
        0.4 * ppm,
        Paint()..color = const Color(0xFFFFE9A8),
      );
    }
  }

  void _paintVehicleChase(
    Canvas canvas,
    Size size,
    double horizonY,
    double camDist,
    double camLat,
    int index,
  ) {
    final w = size.width;
    final h = size.height;
    final unit = formation[index];
    final isLoco = unit.kind == CoachKind.locomotive;
    final length = isLoco ? _locoLen : _vehicleLen;
    final pose = vehiclePose(
      headDistanceMeters: scene.headDistance,
      vehicleIndex: index,
      vehicleLengthMeters: _vehicleLen,
    );
    final centerWorld = pose.distanceMeters + (isLoco ? 1.5 : 0);
    final rearWorld = centerWorld - length / 2;
    final frontWorld = centerWorld + length / 2;
    final rearD = rearWorld - camDist;
    final frontD = frontWorld - camDist;
    if (frontD < 1 || rearD > 420) return;

    final rearLat = trackLateralAt(rearWorld);
    final frontLat = trackLateralAt(frontWorld);
    final rearPpm = _ppm(rearD, w);
    final frontPpm = _ppm(frontD, w);
    final rearCx = _xAt(rearLat, rearD, camLat, w);
    final frontCx = _xAt(frontLat, frontD, camLat, w);
    final rearBaseY = _yAt(rearD, horizonY, h);
    final frontBaseY = _yAt(frontD, horizonY, h);
    final sway = math.sin(scene.headDistance / 9 + index * 1.15) *
        0.05 *
        _speedFactor *
        rearPpm;
    final rearBottom = rearBaseY - 0.42 * rearPpm + sway;
    final frontBottom = frontBaseY - 0.42 * frontPpm + sway * 0.6;
    final rearTop = rearBottom - _coachHeightM * rearPpm;
    final frontTop = frontBottom - _coachHeightM * frontPpm;
    final rearHalfW = _coachWidthM / 2 * rearPpm;
    final frontHalfW = _coachWidthM / 2 * frontPpm;

    final selected = selectedCoach == index;
    final body = isLoco ? _shade(trainColor, 0.92) : trainColor;
    final sideShade = _shade(body, 0.82);
    final roofShade = _roofColor;

    // Shadow.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(rearCx, rearBaseY + 0.1 * rearPpm),
        width: rearHalfW * 2.5,
        height: 0.5 * rearPpm,
      ),
      Paint()..color = Colors.black.withOpacity(isNight ? 0.35 : 0.20),
    );

    // Visible side: the side facing the camera axis.
    final seesLeft = (pose.lateralMeters - camLat) >= 0;
    final rearSideX = seesLeft ? rearCx - rearHalfW : rearCx + rearHalfW;
    final frontSideX = seesLeft ? frontCx - frontHalfW : frontCx + frontHalfW;
    final side = Path()
      ..moveTo(rearSideX, rearTop)
      ..lineTo(frontSideX, frontTop)
      ..lineTo(frontSideX, frontBottom)
      ..lineTo(rearSideX, rearBottom)
      ..close();
    canvas.drawPath(side, Paint()..color = sideShade);

    // Window band + windows on the side.
    final bandTopRear = rearTop + 0.85 * rearPpm;
    final bandTopFront = frontTop + 0.85 * frontPpm;
    final bandBotRear = rearTop + 1.75 * rearPpm;
    final bandBotFront = frontTop + 1.75 * frontPpm;
    final band = Path()
      ..moveTo(rearSideX, bandTopRear)
      ..lineTo(frontSideX, bandTopFront)
      ..lineTo(frontSideX, bandBotFront)
      ..lineTo(rearSideX, bandBotRear)
      ..close();
    canvas.drawPath(
      band,
      Paint()..color = isNight ? const Color(0xFF2A2118) : const Color(0xFFF3EAD2),
    );
    final windowPaint = Paint()..color = _windowColor;
    const windowCount = 6;
    for (var k = 0; k < windowCount; k++) {
      final t0 = 0.08 + k * 0.155;
      final t1 = t0 + 0.10;
      Offset lerpPt(double t, double topRear, double topFront) {
        final x = rearSideX + (frontSideX - rearSideX) * t;
        final y = topRear + (topFront - topRear) * t;
        return Offset(x, y);
      }

      final win = Path()
        ..moveTo(lerpPt(t0, bandTopRear, bandTopFront).dx,
            lerpPt(t0, bandTopRear, bandTopFront).dy + 0.12 * rearPpm)
        ..lineTo(lerpPt(t1, bandTopRear, bandTopFront).dx,
            lerpPt(t1, bandTopRear, bandTopFront).dy + 0.12 * frontPpm)
        ..lineTo(lerpPt(t1, bandBotRear, bandBotFront).dx,
            lerpPt(t1, bandBotRear, bandBotFront).dy - 0.12 * frontPpm)
        ..lineTo(lerpPt(t0, bandBotRear, bandBotFront).dx,
            lerpPt(t0, bandBotRear, bandBotFront).dy - 0.12 * rearPpm)
        ..close();
      canvas.drawPath(win, windowPaint);
    }

    // Gold stripe along the side.
    canvas.drawLine(
      Offset(rearSideX, rearTop + 2.05 * rearPpm),
      Offset(frontSideX, frontTop + 2.05 * frontPpm),
      Paint()
        ..color = _gold
        ..strokeWidth = math.max(1.2, 0.16 * rearPpm),
    );

    // Coach letter on the side.
    if (unit.letter != null) {
      final letterCenter = Offset(
        (rearSideX + frontSideX) / 2,
        (rearTop + frontTop) / 2 + 2.85 * rearPpm,
      );
      _drawText(
        canvas,
        unit.letter!,
        letterCenter,
        math.max(7, 1.5 * rearPpm),
        Colors.white,
        bold: true,
      );
    }

    // Roof.
    final roof = Path()
      ..moveTo(rearCx - rearHalfW, rearTop)
      ..lineTo(frontCx - frontHalfW, frontTop)
      ..lineTo(frontCx + frontHalfW, frontTop)
      ..lineTo(rearCx + rearHalfW, rearTop)
      ..close();
    canvas.drawPath(roof, Paint()..color = roofShade);
    // Roof AC pods on coaches.
    if (!isLoco) {
      final pod = Path()
        ..moveTo(rearCx - rearHalfW * 0.5, rearTop - 0.22 * rearPpm)
        ..lineTo(frontCx - frontHalfW * 0.5, frontTop - 0.22 * frontPpm)
        ..lineTo(frontCx + frontHalfW * 0.5, frontTop - 0.22 * frontPpm)
        ..lineTo(rearCx + rearHalfW * 0.5, rearTop - 0.22 * rearPpm)
        ..close();
      canvas.drawPath(pod, Paint()..color = _shade(roofShade, 0.88));
    } else {
      // Exhaust stack + puffs while accelerating.
      final stackX = frontCx;
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(stackX, frontTop - 0.3 * frontPpm),
          width: 0.7 * frontPpm,
          height: 0.5 * frontPpm,
        ),
        Paint()..color = _underColor,
      );
      if (scene.motion.targetSpeedKmh > scene.speedKmh + 3) {
        for (var k = 0; k < 4; k++) {
          final phase = (scene.elapsed * 1.4 + k * 0.25) % 1.0;
          canvas.drawCircle(
            Offset(stackX - phase * 2.2 * frontPpm,
                frontTop - (0.8 + phase * 2.4) * frontPpm),
            (0.5 + phase * 1.1) * frontPpm,
            Paint()
              ..color = (isNight ? Colors.white24 : Colors.black26)
                  .withOpacity(0.35 * (1 - phase)),
          );
        }
      }
    }

    // Rear face.
    final rearRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        rearCx - rearHalfW,
        rearTop,
        rearCx + rearHalfW,
        rearBottom,
      ),
      Radius.circular(0.35 * rearPpm),
    );
    canvas.drawRRect(rearRect, Paint()..color = body);
    // Rear window / cab window.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(rearCx, rearTop + 1.15 * rearPpm),
          width: rearHalfW * 1.15,
          height: 0.95 * rearPpm,
        ),
        Radius.circular(0.2 * rearPpm),
      ),
      Paint()..color = _windowColor,
    );
    // Gold stripe + letter on the rear.
    canvas.drawLine(
      Offset(rearCx - rearHalfW, rearTop + 2.05 * rearPpm),
      Offset(rearCx + rearHalfW, rearTop + 2.05 * rearPpm),
      Paint()
        ..color = _gold
        ..strokeWidth = math.max(1.2, 0.16 * rearPpm),
    );
    if (unit.letter != null) {
      _drawText(
        canvas,
        unit.letter!,
        Offset(rearCx, rearTop + 2.85 * rearPpm),
        math.max(7, 1.6 * rearPpm),
        Colors.white,
        bold: true,
      );
    }
    // Tail lights.
    for (final s in [-1, 1]) {
      final lightC = Offset(
        rearCx + s * rearHalfW * 0.72,
        rearBottom - 0.55 * rearPpm,
      );
      if (isNight) {
        canvas.drawCircle(
          lightC,
          0.55 * rearPpm,
          Paint()..color = const Color(0xFFE5484D).withOpacity(0.30),
        );
      }
      canvas.drawCircle(
        lightC,
        0.22 * rearPpm,
        Paint()..color = const Color(0xFFE5484D),
      );
    }
    // Underframe + bogies.
    canvas.drawRect(
      Rect.fromLTRB(
        rearCx - rearHalfW * 0.92,
        rearBottom - 0.35 * rearPpm,
        rearCx + rearHalfW * 0.92,
        rearBottom + 0.05 * rearPpm,
      ),
      Paint()..color = _underColor,
    );

    // Selection highlight.
    final bounds = Rect.fromLTRB(
      math.min(rearCx - rearHalfW, frontCx - frontHalfW),
      math.min(rearTop, frontTop) - 0.3 * rearPpm,
      math.max(rearCx + rearHalfW, frontCx + frontHalfW),
      rearBottom + 0.2 * rearPpm,
    );
    if (selected) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds.inflate(3), const Radius.circular(10)),
        Paint()
          ..color = _gold.withOpacity(0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds, const Radius.circular(8)),
        Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
    }
    scene.coachRects[index] = bounds;
  }

  void _paintSpeedLines(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.10)
      ..strokeWidth = 1.6;
    final random = math.Random((scene.elapsed * 12).floor());
    for (var i = 0; i < 10; i++) {
      final y = random.nextDouble() * size.height;
      final leftSide = random.nextBool();
      final x0 = leftSide ? 0.0 : size.width;
      final len = 26 + random.nextDouble() * 42;
      canvas.drawLine(
        Offset(x0, y),
        Offset(leftSide ? len : size.width - len, y),
        paint,
      );
    }
  }

  // Side camera -----------------------------------------------------------

  void _paintSide(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final trackY = h * 0.64;
    final horizonY = trackY - h * 0.16;
    const ppm = 3.6; // px per metre, side view
    final headX = w * 0.70 + scene.sidePan * ppm;

    _paintSky(canvas, size, horizonY);
    _paintHills(canvas, size, horizonY, scene.headDistance * 0.05);

    // Field band + ground.
    canvas.drawRect(
      Rect.fromLTWH(0, horizonY, w, trackY - horizonY),
      Paint()..color = isNight ? const Color(0xFF16293F) : const Color(0xFFB7CF9E),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, trackY + 10, w, h - trackY - 10),
      Paint()..color = isNight ? const Color(0xFF101F31) : const Color(0xFF9DBE86),
    );

    // Parallax tree line (0.45) and near bushes (0.85).
    _paintSideTrees(canvas, size, trackY, ppm, 0.45, 34, 0.75);
    _paintSideTrees(canvas, size, trackY, ppm, 0.85, 22, 0.42);

    // Station platform when one is in view.
    _paintSideStation(canvas, size, trackY, ppm, headX);

    // Ballast, sleepers, rails.
    canvas.drawRect(
      Rect.fromLTWH(0, trackY - 3, w, 16),
      Paint()..color = _ballastColor,
    );
    final sleeperPaint = Paint()
      ..color = _sleeperColor
      ..strokeWidth = 3;
    final sleeperSpacing = 4 * ppm;
    final sleeperOffset = -(scene.headDistance * ppm) % sleeperSpacing;
    for (var x = sleeperOffset; x < w + sleeperSpacing; x += sleeperSpacing) {
      canvas.drawLine(Offset(x, trackY - 2), Offset(x, trackY + 12), sleeperPaint);
    }
    final railPaint = Paint()
      ..color = _railColor
      ..strokeWidth = 2.6;
    canvas.drawLine(Offset(0, trackY + 2), Offset(w, trackY + 2), railPaint);
    canvas.drawLine(Offset(0, trackY + 9), Offset(w, trackY + 9), railPaint);

    // Poles (fast parallax, 1.0).
    final poleSpacing = 48 * ppm;
    final poleOffset = -(scene.headDistance * ppm) % poleSpacing;
    for (var x = poleOffset - poleSpacing; x < w + poleSpacing; x += poleSpacing) {
      canvas.drawLine(
        Offset(x, trackY + 4),
        Offset(x, trackY - 92),
        Paint()
          ..color = isNight ? const Color(0xFF54677E) : const Color(0xFF6E6257)
          ..strokeWidth = 3,
      );
      canvas.drawLine(
        Offset(x - 13, trackY - 84),
        Offset(x + 13, trackY - 84),
        Paint()
          ..color = isNight ? const Color(0xFF54677E) : const Color(0xFF6E6257)
          ..strokeWidth = 2.4,
      );
    }

    // Foreground grass tufts rushing past.
    final tuftPaint = Paint()
      ..color = isNight ? const Color(0xFF1E3A2A) : const Color(0xFF6FA85C)
      ..strokeWidth = 1.6;
    final tuftSpacing = 3.2 * ppm;
    final tuftOffset = -(scene.headDistance * ppm * 1.15) % tuftSpacing;
    for (var x = tuftOffset; x < w + tuftSpacing; x += tuftSpacing) {
      canvas.drawLine(Offset(x, h - 6), Offset(x - 3, h - 16), tuftPaint);
      canvas.drawLine(Offset(x + 3, h - 6), Offset(x + 5, h - 14), tuftPaint);
    }

    // Train (rear-to-front so the locomotive draws last, on top).
    for (var i = formation.length - 1; i >= 0; i--) {
      _paintVehicleSide(canvas, size, trackY, ppm, headX, i);
    }

    // Headlight beam at night.
    if (isNight) {
      final beam = Path()
        ..moveTo(headX + 2, trackY - 34)
        ..lineTo(headX + 150, trackY - 58)
        ..lineTo(headX + 150, trackY - 2)
        ..close();
      canvas.drawPath(
        beam,
        Paint()..color = const Color(0xFFFFE9A8).withOpacity(0.13),
      );
    }
  }

  void _paintSideTrees(
    Canvas canvas,
    Size size,
    double trackY,
    double ppm,
    double parallax,
    double slotMeters,
    double scale,
  ) {
    final spacing = slotMeters * ppm;
    final offset = -(scene.headDistance * ppm * parallax) % spacing;
    final baseSlot = (scene.headDistance * parallax / slotMeters).floor();
    for (var k = -1; k * spacing < size.width + spacing; k++) {
      final x = offset + k * spacing + (size.width % spacing) * 0;
      final hash = _hash(baseSlot + k);
      final base = Offset(x + (hash % 17), trackY - 4);
      _paintTree(canvas, base, ppm * scale, hash);
    }
  }

  void _paintSideStation(
    Canvas canvas,
    Size size,
    double trackY,
    double ppm,
    double headX,
  ) {
    for (var i = 0; i < scene.stops.length; i++) {
      final stationDist = _stationDistance(i);
      final rel = stationDist - scene.headDistance;
      final cx = headX + rel * ppm;
      if (cx < -260 || cx > size.width + 260) continue;
      final isNext = scene.motion.nextStopIndex == i;
      final isAt = scene.motion.atStationIndex == i;
      // Platform.
      canvas.drawRect(
        Rect.fromLTWH(cx - 170, trackY + 2, 340, 12),
        Paint()
          ..color = isNight ? const Color(0xFF33465E) : const Color(0xFFCFC8B8),
      );
      // Shelter.
      canvas.drawRect(
        Rect.fromLTWH(cx - 60, trackY - 58, 120, 6),
        Paint()..color = isNight ? const Color(0xFF24344A) : const Color(0xFF8A6D4B),
      );
      for (final px in [cx - 52, cx + 52]) {
        canvas.drawLine(
          Offset(px, trackY + 2),
          Offset(px, trackY - 52),
          Paint()
            ..color = isNight ? const Color(0xFF54677E) : const Color(0xFF6E6257)
            ..strokeWidth = 3,
        );
      }
      // Name board.
      final boardRect = Rect.fromCenter(
        center: Offset(cx, trackY - 76),
        width: 150,
        height: 26,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(boardRect, const Radius.circular(5)),
        Paint()..color = isNight ? const Color(0xFF0F5132) : const Color(0xFF14532D),
      );
      if (isNext || isAt) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(boardRect, const Radius.circular(5)),
          Paint()
            ..color = _gold
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      _drawText(
        canvas,
        scene.stops[i].station.nameFor(language),
        boardRect.center,
        14,
        Colors.white,
        bold: true,
      );
      if (isNight) {
        for (final lx in [cx - 120, cx + 120]) {
          canvas.drawCircle(
            Offset(lx, trackY - 44),
            20,
            Paint()..color = const Color(0xFFFFD98A).withOpacity(0.20),
          );
          canvas.drawCircle(
            Offset(lx, trackY - 44),
            4,
            Paint()..color = const Color(0xFFFFE9A8),
          );
        }
      }
    }
  }

  void _paintVehicleSide(
    Canvas canvas,
    Size size,
    double trackY,
    double ppm,
    double headX,
    int index,
  ) {
    final unit = formation[index];
    final isLoco = unit.kind == CoachKind.locomotive;
    final lengthM = isLoco ? _locoLen : _vehicleLen;
    final lengthPx = lengthM * ppm;
    final frontX = headX - index * _vehicleLen * ppm;
    final rearX = frontX - lengthPx;
    if (frontX < -lengthPx || rearX > size.width + lengthPx) {
      return;
    }
    final bodyH = 46.0;
    final sway = math.sin(scene.headDistance / 8 + index * 1.1) *
        1.15 *
        _speedFactor;
    final pitch = math.sin(scene.headDistance / 11 + index * 0.9) *
        0.006 *
        _speedFactor;
    final centerX = (frontX + rearX) / 2;
    final bodyBottom = trackY - 12 + sway;
    final bodyTop = bodyBottom - bodyH;
    final selected = selectedCoach == index;
    final body = isLoco ? _shade(trainColor, 0.92) : trainColor;

    canvas.save();
    canvas.translate(centerX, bodyBottom);
    canvas.rotate(pitch);
    canvas.translate(-centerX, -bodyBottom);

    // Shadow.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(centerX, trackY + 8),
        width: lengthPx * 0.96,
        height: 8,
      ),
      Paint()..color = Colors.black.withOpacity(isNight ? 0.35 : 0.18),
    );

    // Bogies + wheels (rotating with travel).
    for (final bogieT in [0.18, 0.82]) {
      final bogieX = rearX + lengthPx * bogieT;
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(bogieX, trackY - 6),
          width: 26,
          height: 9,
        ),
        Paint()..color = _underColor,
      );
      for (final wheelOff in [-8.0, 8.0]) {
        final wheelC = Offset(bogieX + wheelOff, trackY - 1);
        canvas.drawCircle(wheelC, 6.5, Paint()..color = const Color(0xFF15181C));
        canvas.drawCircle(wheelC, 2.2, Paint()..color = const Color(0xFF9AA5B1));
        final angle = scene.headDistance / 0.45;
        final spokePaint = Paint()
          ..color = const Color(0xFF5B6672)
          ..strokeWidth = 1.4;
        canvas.drawLine(
          wheelC + Offset(math.cos(angle) * 5.4, math.sin(angle) * 5.4),
          wheelC - Offset(math.cos(angle) * 5.4, math.sin(angle) * 5.4),
          spokePaint,
        );
        canvas.drawLine(
          wheelC +
              Offset(math.cos(angle + math.pi / 2) * 5.4,
                  math.sin(angle + math.pi / 2) * 5.4),
          wheelC -
              Offset(math.cos(angle + math.pi / 2) * 5.4,
                  math.sin(angle + math.pi / 2) * 5.4),
          spokePaint,
        );
      }
    }

    // Body.
    final Path bodyPath;
    if (isLoco) {
      // Sloped nose at the front (right).
      bodyPath = Path()
        ..moveTo(rearX, bodyBottom)
        ..lineTo(rearX, bodyTop + 6)
        ..quadraticBezierTo(rearX, bodyTop, rearX + 8, bodyTop)
        ..lineTo(frontX - 20, bodyTop)
        ..lineTo(frontX, bodyTop + 18)
        ..lineTo(frontX, bodyBottom)
        ..close();
    } else {
      bodyPath = Path()
        ..addRRect(RRect.fromRectAndRadius(
          Rect.fromLTRB(rearX, bodyTop, frontX, bodyBottom),
          const Radius.circular(7),
        ));
    }
    canvas.drawPath(bodyPath, Paint()..color = body);

    // Roof + AC pods.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(rearX + 3, bodyTop - 5, frontX - (isLoco ? 22 : 3), bodyTop + 2),
        const Radius.circular(4),
      ),
      Paint()..color = _roofColor,
    );
    if (!isLoco) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(centerX, bodyTop - 7),
            width: 30,
            height: 6,
          ),
          const Radius.circular(3),
        ),
        Paint()..color = _shade(_roofColor, 0.88),
      );
    } else {
      // Exhaust stack + puffs while accelerating.
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(frontX - 30, bodyTop - 8),
          width: 9,
          height: 7,
        ),
        Paint()..color = _underColor,
      );
      if (scene.motion.targetSpeedKmh > scene.speedKmh + 3) {
        for (var k = 0; k < 5; k++) {
          final phase = (scene.elapsed * 1.5 + k * 0.2) % 1.0;
          canvas.drawCircle(
            Offset(frontX - 30 - phase * 46, bodyTop - 14 - phase * 26),
            4 + phase * 9,
            Paint()
              ..color = (isNight ? Colors.white : Colors.black)
                  .withOpacity(0.28 * (1 - phase)),
          );
        }
      }
      // Headlight.
      canvas.drawCircle(
        Offset(frontX - 3, bodyTop + 26),
        3.6,
        Paint()..color = const Color(0xFFFFF3C4),
      );
    }

    // Window band + windows.
    canvas.drawRect(
      Rect.fromLTRB(rearX + 4, bodyTop + 9, frontX - (isLoco ? 24 : 4), bodyTop + 23),
      Paint()..color = isNight ? const Color(0xFF2A2118) : const Color(0xFFF3EAD2),
    );
    final windowPaint = Paint()..color = _windowColor;
    if (isLoco) {
      // Cab window.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(frontX - 34, bodyTop + 10, frontX - 24, bodyTop + 22),
          const Radius.circular(2),
        ),
        windowPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(rearX + 8, bodyTop + 11, rearX + 20, bodyTop + 21),
          const Radius.circular(2),
        ),
        windowPaint,
      );
    } else {
      const windows = 6;
      final usable = lengthPx - 22;
      for (var k = 0; k < windows; k++) {
        final wx = rearX + 11 + usable * k / windows;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(wx, bodyTop + 11, usable / windows * 0.62, 10),
            const Radius.circular(2),
          ),
          windowPaint,
        );
      }
      // Doors near both ends.
      final doorPaint = Paint()
        ..color = _shade(body, 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawRect(Rect.fromLTWH(rearX + 3, bodyTop + 8, 7, bodyH - 10), doorPaint);
      canvas.drawRect(Rect.fromLTWH(frontX - 10, bodyTop + 8, 7, bodyH - 10), doorPaint);
    }

    // Gold stripe.
    canvas.drawLine(
      Offset(rearX + 3, bodyTop + 27),
      Offset(frontX - (isLoco ? 8 : 3), bodyTop + 27),
      Paint()
        ..color = _gold
        ..strokeWidth = 2.2,
    );

    // Coach letter + class.
    if (unit.letter != null) {
      _drawText(
        canvas,
        unit.letter!,
        Offset(centerX - 14, bodyTop + 37),
        17,
        Colors.white,
        bold: true,
      );
      _drawText(
        canvas,
        _strings.get(unit.classKey),
        Offset(centerX + 16, bodyTop + 38),
        9.5,
        Colors.white.withOpacity(0.92),
      );
    } else if (isLoco) {
      _drawText(
        canvas,
        _strings.get('coach_locomotive'),
        Offset(centerX - 6, bodyTop + 37),
        11,
        Colors.white,
        bold: true,
      );
    } else {
      _drawText(
        canvas,
        _strings.get(unit.classKey),
        Offset(centerX, bodyTop + 37),
        10.5,
        Colors.white.withOpacity(0.92),
      );
    }

    canvas.restore();

    final bounds = Rect.fromLTRB(rearX, bodyTop - 12, frontX, trackY + 6);
    if (selected) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds.inflate(3), const Radius.circular(10)),
        Paint()
          ..color = _gold.withOpacity(0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bounds, const Radius.circular(8)),
        Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
    }
    scene.coachRects[index] = bounds;
  }

  // Driver camera -----------------------------------------------------------

  void _paintDriver(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final horizonY = h * 0.44;
    final camDist = scene.headDistance - 2;
    final camLat = trackLateralAt(camDist);

    _paintSky(canvas, size, horizonY);
    _paintHills(canvas, size, horizonY, camDist * 0.4);
    canvas.drawRect(
      Rect.fromLTWH(0, horizonY, w, h - horizonY),
      Paint()..color = isNight ? const Color(0xFF14273C) : const Color(0xFFB7CF9E),
    );
    _paintFields(canvas, size, horizonY, camDist, camLat);
    _paintTrack(canvas, size, horizonY, camDist, camLat);
    _paintScenery(canvas, size, horizonY, camDist, camLat);
    _paintStations(canvas, size, horizonY, camDist, camLat);

    // Locomotive hood hint at the bottom centre.
    final hood = Path()
      ..moveTo(w * 0.40, h)
      ..lineTo(w * 0.46, h * 0.80)
      ..lineTo(w * 0.54, h * 0.80)
      ..lineTo(w * 0.60, h)
      ..close();
    canvas.drawPath(hood, Paint()..color = _shade(trainColor, 0.85));
    canvas.drawLine(
      Offset(w * 0.46, h * 0.80),
      Offset(w * 0.54, h * 0.80),
      Paint()
        ..color = _gold
        ..strokeWidth = 2,
    );
    if (isNight) {
      final spill = Path()
        ..moveTo(w * 0.44, h * 0.82)
        ..lineTo(w * 0.34, horizonY + (h - horizonY) * 0.32)
        ..lineTo(w * 0.66, horizonY + (h - horizonY) * 0.32)
        ..lineTo(w * 0.56, h * 0.82)
        ..close();
      canvas.drawPath(
        spill,
        Paint()..color = const Color(0xFFFFE9A8).withOpacity(0.14),
      );
    }

    // Cab frame: pillars + dashboard with speed gauge.
    final framePaint = Paint()..color = const Color(0xFF14181D);
    final pillarL = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.10, 0)
      ..lineTo(w * 0.045, h)
      ..lineTo(0, h)
      ..close();
    final pillarR = Path()
      ..moveTo(w, 0)
      ..lineTo(w * 0.90, 0)
      ..lineTo(w * 0.955, h)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(pillarL, framePaint);
    canvas.drawPath(pillarR, framePaint);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h * 0.045), framePaint);
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.90, w, h * 0.10),
      Paint()..color = const Color(0xFF1D2126),
    );

    // Speed gauge (scene speed; labelled estimate when no live data —
    // the honest readout stays on the bottom card).
    final gaugeC = Offset(w * 0.5, h * 0.955);
    const gaugeR = 26.0;
    canvas.drawCircle(gaugeC, gaugeR, Paint()..color = const Color(0xFF0D1117));
    canvas.drawCircle(
      gaugeC,
      gaugeR,
      Paint()
        ..color = _gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    final needleAngle = math.pi * 0.75 +
        (scene.speedKmh.clamp(0, 120) / 120) * math.pi * 1.5;
    canvas.drawLine(
      gaugeC,
      gaugeC + Offset(math.cos(needleAngle), math.sin(needleAngle)) * (gaugeR - 5),
      Paint()
        ..color = const Color(0xFFE5484D)
        ..strokeWidth = 2.2,
    );
    _drawText(
      canvas,
      '${scene.speedKmh.round()}',
      gaugeC + const Offset(0, 13),
      10,
      Colors.white,
      bold: true,
    );
    // Signal aspect lamp on the dash.
    final running = scene.motion.phase == RidePhase.running;
    canvas.drawCircle(
      Offset(w * 0.5 + gaugeR + 18, h * 0.955),
      6,
      Paint()
        ..color = running ? const Color(0xFF35D07F) : const Color(0xFFE5484D),
    );
  }

  @override
  bool shouldRepaint(covariant _RideScenePainter oldDelegate) =>
      oldDelegate.trainColor != trainColor ||
      oldDelegate.isNight != isNight ||
      oldDelegate.camera != camera ||
      oldDelegate.selectedCoach != selectedCoach ||
      oldDelegate.formation != formation ||
      oldDelegate.language != language;
}

/// The stylised train for the satellite background: locomotive +
/// lettered coaches in profile, selected coach highlighted gold.
class _TrainOnlyPainter extends CustomPainter {
  _TrainOnlyPainter({
    required this.formation,
    required this.trainColor,
    required this.isNight,
    required this.selectedCoach,
  });

  final List<CoachUnit> formation;
  final Color trainColor;
  final bool isNight;
  final int? selectedCoach;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final count = formation.length;
    final vehicleW = (w - 8) / count;
    final bodyH = 30.0;
    final bodyTop = h / 2 - bodyH / 2 - 4;
    final bodyBottom = bodyTop + bodyH;

    for (var i = count - 1; i >= 0; i--) {
      final unit = formation[i];
      final isLoco = unit.kind == CoachKind.locomotive;
      // Locomotive at the right (front), coaches trail left.
      final frontX = w - 4 - i * vehicleW;
      final rearX = frontX - vehicleW + 1.5;
      final selected = selectedCoach == i;
      final body = selected
          ? _gold
          : isLoco
              ? _shade(trainColor, 0.92)
              : trainColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(rearX, bodyTop, frontX, bodyBottom),
          const Radius.circular(3),
        ),
        Paint()..color = body,
      );
      canvas.drawRect(
        Rect.fromLTRB(rearX + 1.5, bodyTop + 5, frontX - 1.5, bodyTop + 13),
        Paint()..color = isNight ? const Color(0xFFFFD98A) : Colors.white70,
      );
      canvas.drawLine(
        Offset(rearX + 1, bodyTop + 17),
        Offset(frontX - 1, bodyTop + 17),
        Paint()
          ..color = selected ? Colors.black54 : _gold
          ..strokeWidth = 1.4,
      );
      if (unit.letter != null) {
        final tp = TextPainter(
          text: TextSpan(
            text: unit.letter,
            style: TextStyle(
              color: selected ? Colors.black87 : Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(
          canvas,
          Offset((rearX + frontX) / 2 - tp.width / 2, bodyTop + 19),
        );
      }
      // Wheels.
      final wheelPaint = Paint()..color = Colors.black87;
      canvas.drawCircle(Offset(rearX + vehicleW * 0.25, bodyBottom + 3), 2.6, wheelPaint);
      canvas.drawCircle(Offset(rearX + vehicleW * 0.75, bodyBottom + 3), 2.6, wheelPaint);
    }
    // Direction arrow above the locomotive.
    final arrowPaint = Paint()
      ..color = trainColor
      ..style = PaintingStyle.fill;
    final arrowPath = Path()
      ..moveTo(w - 12, 4)
      ..lineTo(w - 20, 12)
      ..lineTo(w - 4, 12)
      ..close();
    canvas.drawPath(arrowPath, arrowPaint);
  }

  @override
  bool shouldRepaint(covariant _TrainOnlyPainter oldDelegate) =>
      oldDelegate.trainColor != trainColor ||
      oldDelegate.isNight != isNight ||
      oldDelegate.selectedCoach != selectedCoach ||
      oldDelegate.formation != formation;
}
