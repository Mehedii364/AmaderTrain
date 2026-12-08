import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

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
import '../services/local_data_service.dart';
import '../services/notification_settings_service.dart';
import '../services/ride_sound_service.dart';
import '../services/weather_service.dart';
import '../widgets/coach_info_card.dart';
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
/// to pan along the train), driver (cab view) and orbit (v2.0.9:
/// drag to orbit around the train, pinch or +/- to dolly; preset
/// <-> orbit changes tween through matching keyframes instead of
/// jumping). Day/night toggle, zoom, alert-sound toggle and the
/// satellite background (Esri imagery + drawn train, labelled as
/// such) are kept from v2.0.4.
///
/// Coach positions: every coach shows its Bangla letter; tap a coach
/// in the scene or in the coach strip to highlight it and see where
/// it sits (সামনে/মাঝখানে/পেছনে); tapping empty space clears the
/// selection. The formation is a TYPICAL intercity rake, labelled
/// as such — the dataset has no verified per-train compositions.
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

enum _RideCamera { chase, side, driver, orbit, inside }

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

  /// Visual travel distance (metres) integrated from [speedKmh].
  /// Drives scenery scroll (sleepers, poles, trees) so the world
  /// rushes past at the train's real speed — GPS speed when the
  /// user is riding, passenger-report speed, or the timetable
  /// profile — instead of the timetable position alone (v2.1.0).
  double visualDistance = 0;

  /// Seconds since the scene started (drives sway/clouds/stars).
  double elapsed = 0;

  /// Side-camera pan along the train, metres from the locomotive
  /// front toward the rear. Eased toward [sidePanTarget].
  double sidePan = 0;
  double sidePanTarget = 0;

  /// Train length on the uniform vehicle grid, metres. Set when
  /// the scene syncs to a train; bounds the orbit focus.
  double trainLengthMeters = 0;

  /// Orbit camera state (v2.0.9): current values the painter
  /// reads, eased each frame toward the targets the gestures and
  /// preset transitions write. Yaw/pitch in radians, distance and
  /// focus in metres (focus = metres behind the locomotive front
  /// the camera orbits). See ride_motion.dart for the math.
  double orbitYaw = orbitDefaultYaw;
  double orbitYawTarget = orbitDefaultYaw;
  double orbitPitch = orbitDefaultPitch;
  double orbitPitchTarget = orbitDefaultPitch;
  double orbitDistance = orbitDefaultDistance;
  double orbitDistanceTarget = orbitDefaultDistance;
  double orbitFocus = 0;
  double orbitFocusTarget = 0;
  bool orbitInitialized = false;

  /// Coach screen rects from the last paint, aligned with the
  /// formation indices (null = off-screen). Filled by the painters
  /// for tap hit-testing.
  List<Rect?> coachRects = const [];

  /// Formation indices nearest-camera first, from the last paint.
  /// Tap hit-testing walks this order so overlapping coach bounds
  /// (common in orbit three-quarter views) resolve to the coach
  /// actually on top. Chase/side keep the historical
  /// rear-first order; orbit sorts by view depth.
  List<int> coachHitOrder = const [];

  /// Bridge segments on this route (v2.5.0): [startM, endM]
  /// pairs along the route where the train crosses a major
  /// river bridge (Hardinge, Jamuna, Meghna, Teesta, Rupsa).
  /// [onBridge] is true while the locomotive is within the
  /// middle of one; drives bridge visuals + bridge sound.
  List<List<double>> bridgeSegments = const [];
  List<String> bridgeNames = const [];
  bool onBridge = false;
  String? bridgeName;

  /// Real weather at the train (v2.10.0, Open-Meteo WMO
  /// code). Null = unknown: painter shows clear sky and the
  /// HUD shows no weather chip — never invented.
  int? weatherCode;
  double? weatherTempC;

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
  double _zoomTarget = 1.0;
  double _scaleStartZoom = 1.0;
  _RideBackground _background = _RideBackground.schematic;
  LatLng? _trainPosition;
  int? _selectedCoach;
  final MapController _satelliteMapController = MapController();
  double _satelliteZoom = 14.5;

  /// Realistic train sprites (v2.13.2): BR Class 2900-style loco +
  /// LHB-style coach, decoded once for the painters.
  ui.Image? _locoSprite;
  ui.Image? _coachSprite;

  Future<ui.Image> _decodeAsset(String path) async {
    final data = await rootBundle.load(path);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  Future<void> _loadSprites() async {
    try {
      final loco = await _decodeAsset('assets/images/sprites/loco.png');
      final coach = await _decodeAsset('assets/images/sprites/coach.png');
      if (mounted) {
        setState(() {
          _locoSprite = loco;
          _coachSprite = coach;
        });
      }
    } catch (_) {
      // Painters fall back to vector drawing without sprites.
    }
  }

  /// Own-device GPS speed (v2.1.0): when the user is riding the
  /// train, the phone's GPS speed is the real speed. Used only
  /// while fresh and actually moving (or just stopped after
  /// moving), so a stationary phone at home never freezes the
  /// ride — passenger reports / timetable take over then.
  StreamSubscription<Position>? _gpsSub;
  double? _gpsSpeedKmh;
  DateTime? _gpsSpeedAt;
  DateTime? _gpsLastMovingAt;

  /// Smoothed satellite camera position + heading (v2.1.0): the
  /// real-area map glides with the train instead of jumping on
  /// each 30 s tick, and the train marker turns with the route.
  LatLng? _displayPosition;
  double _headingDeg = 0;

  /// True once the user taps the background toggle; until then
  /// the real-area satellite view becomes the default as soon as
  /// a train position exists (v2.1.0).
  bool _backgroundTouched = false;

  final _RideScene _scene = _RideScene();
  final RideSoundService _rideSound = RideSoundService();
  bool _announcedAtStation = false;
  final SpeedSmoother _smoother = SpeedSmoother();
  late final AnimationController _ticker;
  DateTime _lastFrame = DateTime.now();
  TrainDetail? _sceneDetail;

  /// Preset the orbit camera is tweening back to, or null. While
  /// set, the orbit painter keeps rendering and [_onFrame] flips
  /// [_camera] to the preset once the orbit framing is close
  /// enough to the preset keyframe — no visual jump.
  _RideCamera? _pendingPreset;

  /// Scale-gesture bookkeeping: orbit distance and pinch scale
  /// captured when the pinch (or orbit entry mid-pinch) started,
  /// plus the last focal point for drag deltas.
  double _scaleStartDistance = orbitDefaultDistance;
  double _scaleStartScale = 1;
  Offset _lastFocal = Offset.zero;

  /// Last satellite-train tap, so the map's own tap handler does
  /// not immediately clear a selection the marker tap just made.
  DateTime? _lastMarkerTapAt;

  @override
  void initState() {
    super.initState();
    _loadSprites();
    _future = context.read<ApiService>().getTrainDetail(widget.slug);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )
      ..addListener(_onFrame)
      ..repeat();
    _startGpsSpeed();
    _tick();
  }

  /// Own-GPS speed stream (v2.1.0). Best-effort: any permission
  /// or service problem silently leaves the ride on passenger
  /// reports / timetable speed.
  Future<void> _startGpsSpeed() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
        ),
      ).listen((position) {
        if (!mounted) return;
        final speed = position.speed; // m/s, -1 when unknown
        if (speed < 0) return;
        final kmh = speed * 3.6;
        _gpsSpeedKmh = kmh;
        _gpsSpeedAt = DateTime.now();
        if (kmh > 3) _gpsLastMovingAt = _gpsSpeedAt;
      }, onError: (_) {});
    } catch (_) {
      // No GPS speed — fall back gracefully.
    }
  }

  /// True when own-GPS speed should drive the ride: fresh
  /// (< 15 s) and either moving now or stopped within the last
  /// 2 minutes after moving (a station stop mid-ride).
  bool get _gpsSpeedUsable {
    final at = _gpsSpeedAt;
    if (_gpsSpeedKmh == null || at == null) return false;
    if (DateTime.now().difference(at) > const Duration(seconds: 15)) {
      return false;
    }
    if (_gpsSpeedKmh! > 3) return true;
    final moving = _gpsLastMovingAt;
    return moving != null &&
        DateTime.now().difference(moving) < const Duration(minutes: 2);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _gpsSub?.cancel();
    _rideSound.dispose();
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

    // Effects speed (v2.1.0 priority): own GPS speed while
    // riding > real passenger-report speed > timetable profile.
    // The bottom card keeps its own honest speed readout, and
    // the speedometer HUD labels which source is driving.
    final double targetSpeed;
    if (_gpsSpeedUsable) {
      targetSpeed = _gpsSpeedKmh!;
    } else if (_hasLive &&
        _speedKmh != null &&
        motion.phase == RidePhase.running) {
      targetSpeed = _speedKmh!;
    } else {
      targetSpeed = motion.targetSpeedKmh;
    }
    _scene.speedKmh = _smoother.advance(dt, targetSpeed);
    _scene.visualDistance += _scene.speedKmh / 3.6 * dt;
    _scene.elapsed += dt;

    // Bridge state (v2.5.0): locomotive inside a bridge segment.
    _scene.onBridge = false;
    _scene.bridgeName = null;
    for (var bi = 0; bi < _scene.bridgeSegments.length; bi++) {
      final seg = _scene.bridgeSegments[bi];
      if (_scene.headDistance >= seg[0] && _scene.headDistance <= seg[1]) {
        _scene.onBridge = true;
        _scene.bridgeName = _scene.bridgeNames[bi];
        break;
      }
    }

    // Ride sound engine (v2.5.0): follows the same sound
    // toggle as alerts; real speed drives tempo/pitch.
    final soundOn =
        context.read<NotificationSettingsService>().settings.soundEnabled;
    if (soundOn != _rideSound.enabled) {
      _rideSound.setEnabled(soundOn);
    }
    final dwelling = motion.phase == RidePhase.dwelling;
    final braking = motion.phase == RidePhase.running &&
        targetSpeed < _scene.speedKmh - 2;
    _rideSound.update(
      speedKmh: _scene.speedKmh,
      visualDistance: _scene.visualDistance,
      dwelling: dwelling,
      onBridge: _scene.onBridge,
      braking: braking,
    );
    // Arrival announcement once per station dwell.
    if (dwelling && !_announcedAtStation) {
      _announcedAtStation = true;
      final at = motion.atStationIndex;
      if (at != null && at >= 0 && at < _scene.stops.length) {
        _rideSound.announce(_scene.stops[at].station.nameFor('bn'));
      }
    } else if (!dwelling) {
      _announcedAtStation = false;
    }
    // Smooth scene zoom toward its target (v2.2.0).
    if ((_zoomTarget - _zoom).abs() > 0.001) {
      _zoom += (_zoomTarget - _zoom) * (1 - math.exp(-dt * 7));
      if (mounted) setState(() {});
    }

    // Real-area camera (v2.1.0): glide toward the latest train
    // position and track its heading, so the satellite view
    // moves continuously at the train's speed.
    final target = _trainPosition;
    if (target != null) {
      final current = _displayPosition;
      if (current == null) {
        _displayPosition = target;
      } else {
        final dLat = target.latitude - current.latitude;
        final dLng = target.longitude - current.longitude;
        final distM = math.sqrt(dLat * dLat + dLng * dLng) * 111320;
        if (distM > 1.5) {
          _headingDeg = (math.atan2(dLng, dLat) * 180 / math.pi + 360) % 360;
        }
        final k = math.min(1.0, dt * 1.6);
        _displayPosition = LatLng(
          current.latitude + dLat * k,
          current.longitude + dLng * k,
        );
      }
      if (_background == _RideBackground.satellite) {
        _satelliteMapController.move(_displayPosition!, _satelliteZoom);
      }
    }

    // Ease the side-camera pan toward its target (selected coach).
    final panDelta = _scene.sidePanTarget - _scene.sidePan;
    if (panDelta.abs() > 0.05) {
      _scene.sidePan += panDelta * math.min(1.0, dt * 3.2);
    } else {
      _scene.sidePan = _scene.sidePanTarget;
    }

    // Ease the orbit camera toward its targets. Drags write the
    // targets directly, so this gives smooth, slightly damped
    // orbiting; preset transitions tween through the same path.
    _scene.orbitYaw = easeAngle(_scene.orbitYaw, _scene.orbitYawTarget, dt, 7);
    _scene.orbitPitch =
        easeValue(_scene.orbitPitch, _scene.orbitPitchTarget, dt, 7);
    _scene.orbitDistance =
        easeValue(_scene.orbitDistance, _scene.orbitDistanceTarget, dt, 5);
    _scene.orbitFocus =
        easeValue(_scene.orbitFocus, _scene.orbitFocusTarget, dt, 4);

    // Orbit -> preset return: once the framing matches the preset
    // keyframe, hand over to the preset painter.
    final pending = _pendingPreset;
    if (pending != null && _camera == _RideCamera.orbit) {
      final keyframe = _keyframeFor(pending);
      final close = angleDelta(_scene.orbitYaw, keyframe.yaw).abs() < 0.03 &&
          (_scene.orbitPitch - keyframe.pitch).abs() < 0.03 &&
          (_scene.orbitDistance - keyframe.distance).abs() < 3;
      if (close && mounted) {
        setState(() {
          _camera = pending;
          _pendingPreset = null;
        });
      }
    }
    _scene.tick();
  }

  void _syncScene(TrainDetail detail) {
    if (identical(_sceneDetail, detail)) return;
    _sceneDetail = detail;
    _scene.stops = detail.stops;
    _scene.fractions = stopRouteFractions(detail.stops);
    _scene.routeLengthMeters = sceneRouteLengthMeters(detail.stops);
    _computeBridgeSegments(detail.stops);
    final vehicleCount =
        formationForTrainType(detail.train.trainType).length;
    _scene.trainLengthMeters = trainLengthMeters(vehicleCount);
    if (!_scene.orbitInitialized) {
      // First sync: orbit the middle of the train.
      _scene.orbitFocus = _scene.trainLengthMeters / 2;
      _scene.orbitFocusTarget = _scene.orbitFocus;
      _scene.orbitInitialized = true;
    }
    _smoother.reset();
    _lastFrame = DateTime.now();
  }

  /// Major river-bridge segments (v2.5.0) matched by station
  /// slug pairs on consecutive stops. Only well-known bridges
  /// are listed; the bridge occupies the middle of its segment.
  void _computeBridgeSegments(List<TrainStop> stops) {
    const bridges = <List<String>>[
      ['paksey', 'bheramara', 'হার্ডিঞ্জ ব্রিজ'],
      ['ibrahimabad', 'bhuiyapur', 'যমুনা ব্রিজ'],
      ['bhairab', 'ashuganj', 'মেঘনা ব্রিজ'],
      ['kaunia', 'teesta', 'তিস্তা ব্রিজ'],
      ['khulna', 'rupsa', 'রূপসা ব্রিজ'],
    ];
    final segments = <List<double>>[];
    final names = <String>[];
    bool has(String slug, String key) => slug.toLowerCase().contains(key);
    for (var i = 0; i + 1 < stops.length; i++) {
      final a = stops[i].station.slug;
      final b = stops[i + 1].station.slug;
      for (final br in bridges) {
        if ((has(a, br[0]) && has(b, br[1])) ||
            (has(a, br[1]) && has(b, br[0]))) {
          final start = _scene.fractions[i] * _scene.routeLengthMeters;
          final end = _scene.fractions[i + 1] * _scene.routeLengthMeters;
          final mid = (start + end) / 2;
          final half = (end - start) * 0.22;
          segments.add([mid - half, mid + half]);
          names.add(br[2]);
        }
      }
    }
    _scene.bridgeSegments = segments;
    _scene.bridgeNames = names;
  }

  Future<void> _tick() async {
    if (!mounted) return;
    final local = context.read<LocalDataService>();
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
              geometry: local.trackGeometry,
            );
      setState(() {
        _progress = progress;
        _speedKmh = liveStatus.live?.speedKmh;
        _hasLive = progress.hasLiveData;
        _trainPosition = position;
        _cachedAt = liveStatus.fromCache ? liveStatus.cachedAt : null;
        // Real-area background by default once a position
        // exists, until the user picks a background themselves.
        if (!_backgroundTouched && position != null) {
          _background = _RideBackground.satellite;
        }
      });
      if (_background == _RideBackground.satellite && position != null) {
        _satelliteMapController.move(position, _satelliteZoom);
      }
      if (position != null) _fetchWeather(position);
    } catch (_) {
      // Offline: keep the timetable-based view.
    }
  }

  LatLng? _weatherAt;

  /// Real weather at the train's position (v2.10.0).
  /// Refetches only after moving ~20 km; failures keep the
  /// previous reading (or none) — weather is never invented.
  Future<void> _fetchWeather(LatLng pos) async {
    final last = _weatherAt;
    if (last != null &&
        (last.latitude - pos.latitude).abs() < 0.2 &&
        (last.longitude - pos.longitude).abs() < 0.2) {
      return;
    }
    _weatherAt = pos;
    try {
      final reading = await WeatherService().weatherFor(
        latitude: pos.latitude,
        longitude: pos.longitude,
      );
      if (reading == null || !mounted) return;
      _scene.weatherCode = reading.weatherCode;
      _scene.weatherTempC = reading.temperatureC;
      setState(() {});
    } catch (_) {
      // Offline: no weather chip, clear-sky visuals.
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
      // Centre the orbit camera on the chosen coach too.
      _scene.orbitFocusTarget =
          orbitFocusForVehicle(index, formation.length);
    } else {
      // Back to orbiting the middle of the train.
      _scene.orbitFocusTarget = _scene.trainLengthMeters / 2;
    }
  }

  /// Orbit keyframe matching a preset camera, for tweened
  /// preset <-> orbit transitions.
  OrbitKeyframe _keyframeFor(_RideCamera camera) => switch (camera) {
        _RideCamera.chase => orbitChaseKeyframe,
        _RideCamera.side => orbitSideKeyframe,
        _RideCamera.driver => orbitFrontKeyframe,
        _RideCamera.orbit => orbitDefaultKeyframe,
        _RideCamera.inside => orbitSideKeyframe,
      };

  /// Orbit focus that best matches a preset's framing, so entering
  /// or leaving orbit does not slide along the train. A selected
  /// coach always wins (the orbit stays centred on it).
  double _focusForPreset(_RideCamera camera) {
    final selectedFocus =
        _selectedCoach != null ? _scene.orbitFocusTarget : null;
    return switch (camera) {
      _RideCamera.side =>
        (_scene.sidePanTarget + 25).clamp(0.0, _scene.trainLengthMeters),
      _RideCamera.inside =>
        (_scene.sidePanTarget + 25).clamp(0.0, _scene.trainLengthMeters),
      _RideCamera.driver => _vehicleLength / 2,
      // Chase framing centres the rear coach (train receding).
      _RideCamera.chase =>
        selectedFocus ?? math.max(0.0, _scene.trainLengthMeters - 12),
      _RideCamera.orbit => selectedFocus ?? _scene.trainLengthMeters / 2,
    };
  }

  /// Switches cameras. Preset -> orbit starts from the preset's
  /// keyframe (no jump; from the driver cab it sweeps in from the
  /// front keyframe to the default framing). Orbit -> chase/side
  /// tweens to the keyframe first, then flips painters in
  /// [_onFrame]. Orbit -> driver and preset -> preset switch
  /// immediately, as before.
  void _selectCamera(_RideCamera next) {
    if (next == _RideCamera.orbit) {
      if (_camera == _RideCamera.orbit) {
        setState(() => _pendingPreset = null);
        return;
      }
      final from = _camera;
      final keyframe = _keyframeFor(from);
      _scene.orbitYaw = keyframe.yaw;
      _scene.orbitPitch = keyframe.pitch;
      _scene.orbitDistance = keyframe.distance;
      _scene.orbitFocus = _focusForPreset(from);
      if (from == _RideCamera.driver) {
        _scene.orbitYawTarget = orbitDefaultKeyframe.yaw;
        _scene.orbitPitchTarget = orbitDefaultKeyframe.pitch;
        _scene.orbitDistanceTarget = orbitDefaultKeyframe.distance;
        _scene.orbitFocusTarget = _focusForPreset(_RideCamera.orbit);
      } else {
        _scene.orbitYawTarget = keyframe.yaw;
        _scene.orbitPitchTarget = keyframe.pitch;
        _scene.orbitDistanceTarget = keyframe.distance;
        _scene.orbitFocusTarget = _scene.orbitFocus;
      }
      setState(() {
        _camera = _RideCamera.orbit;
        _pendingPreset = null;
      });
      return;
    }
    if (_camera == _RideCamera.orbit) {
      if (next == _RideCamera.driver || next == _RideCamera.inside) {
        setState(() {
          _camera = next;
          _pendingPreset = null;
        });
        return;
      }
      final keyframe = _keyframeFor(next);
      _scene.orbitYawTarget = keyframe.yaw;
      _scene.orbitPitchTarget = keyframe.pitch;
      _scene.orbitDistanceTarget = keyframe.distance;
      _scene.orbitFocusTarget = _focusForPreset(next);
      setState(() => _pendingPreset = next);
      return;
    }
    setState(() => _camera = next);
  }

  /// Enters orbit from a drag/pinch in a preset view, starting at
  /// that preset's keyframe so the scene does not jump.
  void _ensureOrbit() {
    if (_camera == _RideCamera.orbit || _camera == _RideCamera.driver) {
      return;
    }
    _selectCamera(_RideCamera.orbit);
  }

  /// Applies a drag delta (screen pixels) to the orbit targets.
  /// Dragging right rotates the train right (camera swings left);
  /// dragging up raises the viewpoint. Grabbing the scene cancels
  /// any preset-return tween.
  void _applyOrbitDrag(Offset delta) {
    _scene.orbitYawTarget =
        normalizeAngle(_scene.orbitYawTarget - delta.dx * 0.008);
    _scene.orbitPitchTarget =
        clampOrbitPitch(_scene.orbitPitchTarget - delta.dy * 0.006);
    _pendingPreset = null;
  }

  /// Tweens the orbit camera back to the default framing, centred
  /// on the selected coach (or the train middle).
  void _resetOrbitView() {
    _scene.orbitYawTarget = orbitDefaultKeyframe.yaw;
    _scene.orbitPitchTarget = orbitDefaultKeyframe.pitch;
    _scene.orbitDistanceTarget = orbitDefaultKeyframe.distance;
    _scene.orbitFocusTarget = _focusForPreset(_RideCamera.orbit);
    _pendingPreset = null;
  }

  void _onScaleStart(ScaleStartDetails details) {
    _scaleStartDistance = _scene.orbitDistanceTarget;
    _scaleStartScale = 1;
    _scaleStartZoom = _zoomTarget;
    _lastFocal = details.focalPoint;
  }

  /// Unified drag/pinch handling. One finger: orbit drag in orbit
  /// and chase views; in the side view a mostly-horizontal drag
  /// keeps the existing pan-along-the-train, while a
  /// vertical-dominant drag enters orbit. Two fingers: pinch
  /// dollies the orbit camera (entering orbit first outside the
  /// driver view). The driver cab stays fixed.
  void _onScaleUpdate(ScaleUpdateDetails details, List<CoachUnit> formation) {
    // Gesture deltas arrive in painter coordinates (the detector
    // sits inside Transform.scale); rescale to screen pixels so
    // orbit speed feels the same at every zoom.
    final delta = (details.focalPoint - _lastFocal) * _zoom;
    _lastFocal = details.focalPoint;

    if (details.pointerCount >= 2) {
      if (_camera == _RideCamera.driver) return;
      // Side/chase: pinch zooms the scene smoothly toward the
      // train (v2.2.0) — the train stays locked on the line,
      // only the view scale changes. Orbit: pinch dollies.
      if (_camera == _RideCamera.side || _camera == _RideCamera.chase) {
        _zoomTarget = (_scaleStartZoom *
                details.scale /
                _scaleStartScale.clamp(0.2, 5.0))
            .clamp(0.6, 2.5);
        return;
      }
      final wasOrbit = _camera == _RideCamera.orbit;
      _ensureOrbit();
      if (!wasOrbit) {
        // Orbit entry reset the distance to the preset keyframe;
        // rebase the pinch there so the dolly does not jump.
        _scaleStartDistance = _scene.orbitDistanceTarget;
        _scaleStartScale = details.scale;
      }
      _scene.orbitDistanceTarget = clampOrbitDistance(
        _scaleStartDistance *
            _scaleStartScale /
            details.scale.clamp(0.2, 5.0),
      );
      _applyOrbitDrag(delta);
      return;
    }

    switch (_camera) {
      case _RideCamera.orbit:
        _applyOrbitDrag(delta);
      case _RideCamera.chase:
        _ensureOrbit();
        _applyOrbitDrag(delta);
      case _RideCamera.side:
        if (delta.dy.abs() > delta.dx.abs() * 1.4 && delta.dy.abs() > 2) {
          _ensureOrbit();
          _applyOrbitDrag(delta);
        } else {
          // Existing side pan (local-pixel delta, as before).
          _scene.sidePanTarget =
              (_scene.sidePanTarget - delta.dx / _zoom * 0.35).clamp(
            0.0,
            formation.length * _vehicleLength,
          );
        }
      case _RideCamera.driver:
        break;
      case _RideCamera.inside:
        // Inside the coach: drag looks around the window view.
        _ensureOrbit();
        _applyOrbitDrag(delta);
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
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment(
                                value: _RideCamera.chase,
                                icon: const Icon(Icons.videocam, size: 18),
                                label: Text(
                                  strings.get('ride_3d_chase'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ButtonSegment(
                                value: _RideCamera.side,
                                icon: const Icon(Icons.photo, size: 18),
                                label: Text(
                                  strings.get('ride_3d_side'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ButtonSegment(
                                value: _RideCamera.orbit,
                                icon: const Icon(Icons.threed_rotation, size: 18),
                                label: Text(
                                  strings.get('ride_3d_orbit'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ButtonSegment(
                                value: _RideCamera.driver,
                                icon: const Icon(Icons.speed, size: 18),
                                label: Text(
                                  strings.get('ride_3d_driver'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ButtonSegment(
                                value: _RideCamera.inside,
                                icon: const Icon(
                                    Icons.airline_seat_recline_normal,
                                    size: 18),
                                label: Text(
                                  strings.get('ride_3d_inside'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            selected: {_camera},
                            onSelectionChanged: (selected) {
                              _selectCamera(selected.first);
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
                              setState(() {
                                _backgroundTouched = true;
                                _background = selected.first;
                              });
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
                              // Tap fires on finger-up so it never
                              // fights the orbit/pan drag: the tap
                              // recognizer wins only when the finger
                              // stays within touch slop.
                              onTapUp: (details) =>
                                  _onSceneTap(details, formation),
                              onScaleStart: _onScaleStart,
                              onScaleUpdate: (details) =>
                                  _onScaleUpdate(details, formation),
                              child: CustomPaint(
                                painter: _RideScenePainter(
                                  scene: _scene,
                                  formation: formation,
                                  language: lang,
                                  trainColor: appState.trainColor,
                                  isNight: _isNight,
                                  camera: _camera,
                                  selectedCoach: _selectedCoach,
                                  locoSprite: _locoSprite,
                                  coachSprite: _coachSprite,
                                ),
                                size: Size.infinite,
                              ),
                            ),
                          ),
                        ),
                      // Concept glass HUD (v2.14.0): speedometer
                      // gauge + honest source label + position
                      // line in one bottom glass bar, like the
                      // approved concept design.
                      Positioned(
                        left: 8,
                        right: 64,
                        bottom: 8,
                        child: AnimatedBuilder(
                          animation: _scene,
                          builder: (context, _) =>
                              _glassHud(strings, lang),
                        ),
                      ),
                      // Station banner (v2.4.0): next station name
                      // floats above the train as it approaches,
                      // with distance remaining; while dwelling it
                      // shows the current station.
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 10,
                        child: Center(
                          child: AnimatedBuilder(
                            animation: _scene,
                            builder: (context, _) =>
                                _stationBanner(strings, lang),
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
                      // Orbit controls (schematic only): toggle +
                      // reset view, top-left of the scene.
                      if (_background == _RideBackground.schematic)
                        Positioned(
                          left: 8,
                          top: 8,
                          child: Column(
                            children: [
                              _roundButton(
                                icon: Icons.threed_rotation,
                                tooltip: strings.get('ride_3d_orbit'),
                                active: _camera == _RideCamera.orbit,
                                onPressed: () => _selectCamera(
                                  _camera == _RideCamera.orbit
                                      ? _RideCamera.chase
                                      : _RideCamera.orbit,
                                ),
                              ),
                              if (_camera == _RideCamera.orbit) ...[
                                const SizedBox(height: 8),
                                _roundButton(
                                  icon: Icons.center_focus_strong,
                                  tooltip: strings.get('ride_3d_reset_view'),
                                  onPressed: _resetOrbitView,
                                ),
                              ],
                            ],
                          ),
                        ),
                      // Contextual gesture hint, bottom-left.
                      if (_background == _RideBackground.schematic)
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.55),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              strings.get(switch (_camera) {
                                _RideCamera.orbit => 'ride_3d_orbit_hint',
                                _RideCamera.chase =>
                                  'ride_3d_drag_orbit_hint',
                                _RideCamera.side => 'ride_3d_side_pan_hint',
                                _RideCamera.driver => 'ride_3d_driver_hint',
                                _RideCamera.inside => 'ride_3d_inside_hint',
                              }),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ),
                      // Selected-coach info card over the scene
                      // (tap-a-coach result). The coach strip below
                      // stays in sync through _selectedCoach.
                      Positioned(
                        left: 8,
                        right: 64,
                        bottom: 140,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 0.08),
                                end: Offset.zero,
                              ).animate(animation),
                              child: child,
                            ),
                          ),
                          child: _selectedCoach == null
                              ? const SizedBox.shrink(
                                  key: ValueKey('no-coach'),
                                )
                              : ConstrainedBox(
                                  key: ValueKey('coach-$_selectedCoach'),
                                  constraints:
                                      const BoxConstraints(maxHeight: 260),
                                  child: SingleChildScrollView(
                                    child: CoachInfoCard(
                                      formation: formation,
                                      index: _selectedCoach!,
                                      strings: strings,
                                      trainColor: appState.trainColor,
                                      onClose: () =>
                                          _selectCoach(null, formation),
                                    ),
                                  ),
                                ),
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

  /// Tap on the scene: select the coach whose painted rect was
  /// hit (front-most last-painted wins, as before); tapping empty
  /// space clears the selection. Rects are the painter's projected
  /// coach bounds from the last frame, in painter coordinates —
  /// the detector sits inside Transform.scale, so tap positions
  /// arrive in the same space at any zoom.
  void _onSceneTap(TapUpDetails details, List<CoachUnit> formation) {
    final rects = _scene.coachRects;
    // Nearest coach first (painter-supplied order), falling back
    // to rear-first before the first paint.
    final order = _scene.coachHitOrder.isNotEmpty
        ? _scene.coachHitOrder
        : [for (var i = rects.length - 1; i >= 0; i--) i];
    for (final i in order) {
      if (i < 0 || i >= rects.length) continue;
      final rect = rects[i];
      if (rect != null && rect.contains(details.localPosition)) {
        _selectCoach(_selectedCoach == i ? null : i, formation);
        return;
      }
    }
    if (_selectedCoach != null) {
      _selectCoach(null, formation);
    }
  }

  Widget _roundButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool active = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: active ? scheme.primaryContainer : scheme.surfaceContainerHighest,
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
    if (_camera == _RideCamera.orbit) {
      // Dolly the orbit camera closer (eased in _onFrame).
      _scene.orbitDistanceTarget =
          clampOrbitDistance(_scene.orbitDistanceTarget * 0.82);
      _pendingPreset = null;
      return;
    }
    setState(() {
      _zoomTarget = (_zoomTarget + 0.25).clamp(0.6, 2.5);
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
    if (_camera == _RideCamera.orbit) {
      _scene.orbitDistanceTarget =
          clampOrbitDistance(_scene.orbitDistanceTarget * 1.22);
      _pendingPreset = null;
      return;
    }
    setState(() {
      _zoomTarget = (_zoomTarget - 0.25).clamp(0.6, 2.5);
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
              // Tapping empty map space clears the coach selection,
              // matching the schematic scene. A marker tap in the
              // same instant wins (guarded by _lastMarkerTapAt).
              onTap: (_, __) {
                final markerTap = _lastMarkerTapAt;
                if (markerTap != null &&
                    DateTime.now().difference(markerTap) <
                        const Duration(milliseconds: 400)) {
                  return;
                }
                if (_selectedCoach != null) {
                  _selectCoach(null, formation);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: MapType.esriImageryUrlTemplate,
                userAgentPackageName: 'com.mehedi364.traintracker',
              ),
              // Real place names over the imagery (v2.1.0).
              TileLayer(
                urlTemplate:
                    'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
                userAgentPackageName: 'com.mehedi364.traintracker',
              ),
              if (_trainPosition != null)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _displayPosition ?? _trainPosition!,
                      width: 230,
                      height: 96,
                      alignment: Alignment.center,
                      child: Transform.rotate(
                        // Train artwork points right (east); turn
                        // it onto the route heading (v2.1.0).
                        angle: (_headingDeg - 90) * math.pi / 180,
                        child: GestureDetector(
                        // Tap-a-coach on the satellite train: the
                        // painter lays vehicles out evenly with the
                        // locomotive at the right, so the tapped
                        // fraction gives the formation index. Tap-up
                        // (not down) so map drags starting on the
                        // train still pan the map.
                        onTapUp: (details) {
                          _lastMarkerTapAt = DateTime.now();
                          const markerW = 230.0;
                          final count = formation.length;
                          if (count == 0) return;
                          final vehicleW = (markerW - 8) / count;
                          final index =
                              ((markerW - 4 - details.localPosition.dx) /
                                      vehicleW)
                                  .floor()
                                  .clamp(0, count - 1);
                          _selectCoach(
                            _selectedCoach == index ? null : index,
                            formation,
                          );
                        },
                        child: CustomPaint(
                          painter: _TrainOnlyPainter(
                            formation: formation,
                            trainColor: appState.trainColor,
                            isNight: _isNight,
                            selectedCoach: _selectedCoach,
                            locoSprite: _locoSprite,
                            coachSprite: _coachSprite,
                          ),
                          size: const Size(280, 110),
                        ),
                        ),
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

  /// Station banner (v2.4.0): floats above the train. Within
  /// 2.5 km of the next station it shows the station name big
  /// with the distance remaining; while dwelling it shows the
  /// current station; farther away only a small chip remains.
  Widget _stationBanner(AppStrings strings, String lang) {
    final stops = _scene.stops;
    final fractions = _scene.fractions;
    if (stops.isEmpty || fractions.length != stops.length) {
      return const SizedBox.shrink();
    }
    final head = _scene.headDistance;
    final routeLen = _scene.routeLengthMeters;
    String fmtKm(double meters) {
      final km = meters / 1000;
      final text = km >= 10 ? km.toStringAsFixed(0) : km.toStringAsFixed(1);
      return lang == 'bn' ? _toBnDigits(text) : text;
    }

    // On a bridge (v2.5.0): name the bridge above the train.
    if (_scene.onBridge && _scene.bridgeName != null) {
      return _stationPill(
        icon: Icons.waves,
        label: strings.get('ride_bridge_crossing'),
        name: _scene.bridgeName!,
        detail: null,
        big: true,
        opacity: 1,
      );
    }

    // Dwelling at a station: name the station we are standing at.
    if (_scene.motion.phase == RidePhase.dwelling) {
      var best = -1;
      var bestDist = double.infinity;
      for (var i = 0; i < stops.length; i++) {
        final d = (fractions[i] * routeLen - head).abs();
        if (d < bestDist) {
          bestDist = d;
          best = i;
        }
      }
      if (best >= 0 && bestDist < 400) {
        return _stationPill(
          icon: Icons.train,
          label: strings.get('ride_now_at'),
          name: stops[best].station.nameFor(lang),
          detail: null,
          big: true,
          opacity: 1,
        );
      }
    }

    // Next station ahead of the locomotive front.
    var next = -1;
    for (var i = 0; i < stops.length; i++) {
      if (fractions[i] * routeLen > head + 10) {
        next = i;
        break;
      }
    }
    if (next < 0) return const SizedBox.shrink();
    final distMeters = fractions[next] * routeLen - head;
    final name = stops[next].station.nameFor(lang);
    if (distMeters <= 2500) {
      // Fade/scale in between 2.5 km and 2.0 km.
      final t = ((2500 - distMeters) / 500).clamp(0.0, 1.0);
      return Transform.scale(
        scale: 0.85 + 0.15 * t,
        child: _stationPill(
          icon: Icons.location_on,
          label: strings.get('ride_next_station'),
          name: name,
          detail: '${fmtKm(distMeters)} ${strings.get('ride_km_away')}',
          big: true,
          opacity: 0.35 + 0.65 * t,
        ),
      );
    }
    return _stationPill(
      icon: Icons.location_on,
      label: strings.get('ride_next_station'),
      name: name,
      detail: '${fmtKm(distMeters)} ${strings.get('ride_km_away')}',
      big: false,
      opacity: 0.85,
    );
  }

  String _toBnDigits(String s) {
    const bn = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    return s.replaceAllMapped(RegExp(r'[0-9]'), (m) => bn[int.parse(m[0]!)]);
  }

  Widget _stationPill({
    required IconData icon,
    required String label,
    required String name,
    required String? detail,
    required bool big,
    required double opacity,
  }) {
    return Opacity(
      opacity: opacity,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: big ? 16 : 10,
          vertical: big ? 8 : 4,
        ),
        decoration: BoxDecoration(
          color: const Color(0xE61B4332),
          borderRadius: BorderRadius.circular(big ? 18 : 12),
          border: Border.all(color: const Color(0xFFC9A227), width: 1.4),
          boxShadow: const [
            BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: const Color(0xFFC9A227), size: big ? 20 : 14),
            const SizedBox(width: 6),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: big ? 10 : 8,
                    height: 1.1,
                  ),
                ),
                Text(
                  detail == null ? name : '$name · $detail',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: big ? 17 : 12,
                    fontWeight: FontWeight.bold,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Concept glass HUD (v2.14.0): arc speedometer + big km/h +
  /// honest source label + position line (nearest passed
  /// station and km covered), in one deep-green glass bar.
  Widget _glassHud(AppStrings strings, String lang) {
    final stops = _scene.stops;
    final fractions = _scene.fractions;
    final head = _scene.headDistance;
    final routeLen = _scene.routeLengthMeters;
    String positionLine = '';
    if (stops.isNotEmpty && fractions.length == stops.length && routeLen > 0) {
      var passed = -1;
      for (var i = 0; i < stops.length; i++) {
        if (fractions[i] * routeLen <= head + 10) passed = i;
      }
      final coveredKm = head / 1000;
      final coveredText = coveredKm >= 10
          ? coveredKm.toStringAsFixed(0)
          : coveredKm.toStringAsFixed(1);
      final covered = lang == 'bn' ? _toBnDigits(coveredText) : coveredText;
      if (passed >= 0) {
        positionLine =
            '${strings.get('position')}: ${stops[passed].station.nameFor(lang)} · $covered ${strings.get('ride_km_covered')}';
      } else {
        positionLine = '$covered ${strings.get('ride_km_covered')}';
      }
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xE60B3D26),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFC9A227), width: 1.2),
        boxShadow: const [
          BoxShadow(color: Colors.black45, blurRadius: 14, offset: Offset(0, 5)),
        ],
      ),
      child: Row(
        children: [
          _speedometer(strings),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _hasLive
                      ? strings.get('ride_3d_live')
                      : strings.get('ride_3d_estimate'),
                  style: const TextStyle(
                    color: Color(0xFFE3B341),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (positionLine.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    positionLine,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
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

  /// Speedometer HUD (v2.1.0): arc gauge + big km/h readout +
  /// honest source label (GPS / passenger report / estimate).
  Widget _speedometer(AppStrings strings) {
    final speed = _scene.speedKmh;
    final String sourceLabel;
    final Color sourceColor;
    if (_gpsSpeedUsable) {
      sourceLabel = strings.get('ride_speed_gps');
      sourceColor = const Color(0xFF7BE495);
    } else if (_hasLive && _speedKmh != null) {
      sourceLabel = strings.get('ride_speed_passenger');
      sourceColor = const Color(0xFFFFD98A);
    } else {
      sourceLabel = strings.get('ride_speed_estimate');
      sourceColor = Colors.white70;
    }
    return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 92,
            height: 54,
            child: CustomPaint(
              painter: _SpeedGaugePainter(speedKmh: speed),
            ),
          ),
          Text(
            '${speed.round()}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
          Text(
            strings.get('ride_speed_kmh'),
            style: const TextStyle(color: Colors.white70, fontSize: 10.5),
          ),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: sourceColor.withOpacity(0.18),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              sourceLabel,
              style: TextStyle(
                color: sourceColor,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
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
              '${appState.formatNumber((progress.progressFraction * 100).round())}%  ·  '
              '$distanceText',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      final url =
                          'https://amadertrain.site.je/live-journey.php?train=${detail.train.slug}';
                      Share.share(
                        '${strings.get('share_journey_text', {
                              'train':
                                  '${detail.train.trainNumber} ${detail.train.nameFor(lang)}',
                            })}\n$url',
                        subject: strings.get('share_journey'),
                      );
                    },
                    icon: const Icon(Icons.share),
                    label: Text(strings.get('share_journey')),
                  ),
                ),
              ],
            ),
            if (_scene.weatherCode != null) ...[
              const SizedBox(height: 8),
              Text(
                '${strings.get('ride_weather')}: '
                '${strings.get(weatherConditionKey(_scene.weatherCode!))}'
                '${_scene.weatherTempC != null ? ' · ${_scene.weatherTempC!.toStringAsFixed(0)}°C' : ''}'
                ' · Open-Meteo',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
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
/// Arc speed gauge for the ride HUD (v2.1.0): 0–120 km/h sweep
/// with a gold needle and tick marks.
class _SpeedGaugePainter extends CustomPainter {
  const _SpeedGaugePainter({required this.speedKmh});

  final double speedKmh;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.92);
    final radius = size.width * 0.46;
    const start = math.pi * 0.95;
    const sweep = math.pi * 1.1;
    final arcRect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(
      arcRect,
      start,
      sweep,
      false,
      Paint()
        ..color = Colors.white24
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    final fraction = (speedKmh / 120).clamp(0.0, 1.0);
    canvas.drawArc(
      arcRect,
      start,
      sweep * fraction,
      false,
      Paint()
        ..color = const Color(0xFFC9A227)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    for (var i = 0; i <= 6; i++) {
      final a = start + sweep * i / 6;
      final p1 = center + Offset(math.cos(a), math.sin(a)) * (radius - 7);
      final p2 = center + Offset(math.cos(a), math.sin(a)) * (radius - 2);
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = Colors.white54
          ..strokeWidth = 1.4,
      );
    }
    final needleA = start + sweep * fraction;
    canvas.drawLine(
      center,
      center + Offset(math.cos(needleA), math.sin(needleA)) * (radius - 9),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(center, 3.2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _SpeedGaugePainter oldDelegate) =>
      oldDelegate.speedKmh != speedKmh;
}

class _RideScenePainter extends CustomPainter {
  _RideScenePainter({
    required this.scene,
    required this.formation,
    required this.language,
    required this.trainColor,
    required this.isNight,
    required this.camera,
    required this.selectedCoach,
    this.locoSprite,
    this.coachSprite,
  }) : super(repaint: scene);

  final _RideScene scene;
  final List<CoachUnit> formation;
  final String language;
  final Color trainColor;
  final bool isNight;
  final _RideCamera camera;
  final int? selectedCoach;
  final ui.Image? locoSprite;
  final ui.Image? coachSprite;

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
    // Default hit order (chase/side): rear coach first, matching
    // the historical tap behaviour. Orbit overwrites this with a
    // depth-sorted order; driver leaves rects null (no coaches to
    // tap in the cab view).
    scene.coachHitOrder = [
      for (var i = formation.length - 1; i >= 0; i--) i,
    ];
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
      case _RideCamera.orbit:
        _paintOrbit(canvas, size);
      case _RideCamera.inside:
        _paintInside(canvas, size);
    }
    canvas.restore();
    _paintWeather(canvas, size);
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
    // Time-of-day sky (v2.1.1): dawn/dusk warmth from the real
    // clock when in day mode; night toggle keeps the night sky.
    final hour = DateTime.now().hour + DateTime.now().minute / 60;
    final isDawn = !isNight && hour >= 5 && hour < 7.5;
    final isDusk = !isNight && hour >= 17 && hour < 19.5;
    final gradient = isNight
        ? const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF07142B), Color(0xFF12294D), Color(0xFF1D3A63)],
          )
        : (isDawn || isDusk)
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF7FA8D9),
                  Color(0xFFF2B880),
                  Color(0xFFFFD9A0),
                ],
              )
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF9FD3EE), Color(0xFFCFEDF7), Color(0xFFFFF1CF)],
              );
    canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
    // Atmospheric haze band near the horizon (v2.2.0).
    final hazeRect = Rect.fromLTWH(0, horizonY - 26, size.width, 28);
    canvas.drawRect(
      hazeRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withOpacity(0),
            Colors.white.withOpacity(isNight ? 0.06 : 0.30),
          ],
        ).createShader(hazeRect),
    );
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

    if (scene.speedKmh > 60) _paintSpeedLines(canvas, size);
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

    // BR livery skirt (v2.13.2): green lower band on coaches,
    // red skirt + roundel on the locomotive — real BR colours.
    final skirt = Path()
      ..moveTo(rearSideX, rearBottom - 0.55 * rearPpm)
      ..lineTo(frontSideX, frontBottom - 0.55 * frontPpm)
      ..lineTo(frontSideX, frontBottom)
      ..lineTo(rearSideX, rearBottom)
      ..close();
    canvas.drawPath(
      skirt,
      Paint()
        ..color = isLoco
            ? const Color(0xFFB3232A)
            : const Color(0xFF0E7A3E),
    );
    if (isLoco) {
      final roundelC = Offset(
        rearSideX + (frontSideX - rearSideX) * 0.42,
        rearTop + 1.3 * rearPpm,
      );
      final rr = math.max(2.0, 0.34 * rearPpm);
      canvas.drawCircle(roundelC, rr, Paint()..color = Colors.white);
      canvas.drawCircle(
        roundelC,
        rr * 0.82,
        Paint()..color = const Color(0xFFC8102E),
      );
      canvas.drawCircle(
        roundelC,
        rr * 0.4,
        Paint()..color = Colors.white,
      );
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

    // Village houses (v2.1.1, parallax 0.6) + birds.
    _paintSideHouses(canvas, size, trackY, ppm);
    _paintBirds(canvas, size, horizonY);

    // Bridge (v2.5.0): river water + far truss behind the train.
    if (scene.onBridge) _paintSideBridgeFar(canvas, size, trackY, ppm);

    // Station platform when one is in view.
    _paintSideStation(canvas, size, trackY, ppm, headX);

    // Level crossing (v2.1.1): barrier + flashing lights every
    // ~900 m of travel.
    _paintSideCrossing(canvas, size, trackY, ppm);

    // Ballast, sleepers, rails. Scroll uses visualDistance
    // (integrated from real speed, v2.1.0) so the track rushes
    // past at GPS/passenger speed, not just timetable pace.
    // v2.2.0: ballast speckle texture + sleeper tone variation
    // + bright rail-top shine for a realistic track bed.
    canvas.drawRect(
      Rect.fromLTWH(0, trackY - 3, w, 16),
      Paint()..color = _ballastColor,
    );
    // Ballast bed shading: darker shoulders, lighter crown.
    canvas.drawRect(
      Rect.fromLTWH(0, trackY - 3, w, 3),
      Paint()..color = Colors.white.withOpacity(isNight ? 0.05 : 0.14),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, trackY + 10, w, 3),
      Paint()..color = Colors.black.withOpacity(0.18),
    );
    final speckPaint = Paint()
      ..color = (isNight ? Colors.white : Colors.black).withOpacity(0.16);
    final speckLight = Paint()
      ..color = Colors.white.withOpacity(isNight ? 0.10 : 0.28);
    final speckSpacing = 1.1 * ppm;
    final speckOffset = -(scene.visualDistance * ppm) % speckSpacing;
    final speckBase = (scene.visualDistance / 1.1).floor();
    for (var x = speckOffset, k = 0; x < w + speckSpacing; x += speckSpacing, k++) {
      final hh = _hash(speckBase + k * 13);
      canvas.drawCircle(
        Offset(x + (hh % 3), trackY + 1 + (hh % 9)),
        0.9 + (hh % 2) * 0.5,
        hh.isEven ? speckPaint : speckLight,
      );
    }
    final sleeperSpacing = 4 * ppm;
    final sleeperOffset = -(scene.visualDistance * ppm) % sleeperSpacing;
    final sleeperBase = (scene.visualDistance / 4).floor();
    for (var x = sleeperOffset, k = 0; x < w + sleeperSpacing; x += sleeperSpacing, k++) {
      final tone = 0.85 + (_hash(sleeperBase + k * 7) % 30) / 100;
      canvas.drawLine(
        Offset(x, trackY - 2),
        Offset(x, trackY + 12),
        Paint()
          ..color = _shade(_sleeperColor, tone)
          ..strokeWidth = 3,
      );
      // Sleeper top face highlight (slight 3D).
      canvas.drawLine(
        Offset(x - 1.2, trackY - 2),
        Offset(x - 1.2, trackY + 12),
        Paint()
          ..color = Colors.white.withOpacity(isNight ? 0.06 : 0.14)
          ..strokeWidth = 0.9,
      );
    }
    // Steel rails with profile: bright head, darker web, foot.
    for (final ry in [trackY + 2, trackY + 9]) {
      canvas.drawLine(
        Offset(0, ry + 1.6),
        Offset(w, ry + 1.6),
        Paint()
          ..color = _shade(_railColor, 0.62)
          ..strokeWidth = 1.4,
      );
      canvas.drawLine(
        Offset(0, ry),
        Offset(w, ry),
        Paint()
          ..color = _railColor
          ..strokeWidth = 2.4,
      );
    }
    // Rail-top shine (polished steel where wheels run).
    final shinePaint = Paint()
      ..color = Colors.white.withOpacity(isNight ? 0.35 : 0.65)
      ..strokeWidth = 0.9;
    canvas.drawLine(Offset(0, trackY + 1), Offset(w, trackY + 1), shinePaint);
    canvas.drawLine(Offset(0, trackY + 8), Offset(w, trackY + 8), shinePaint);
    // Rail joints (fishplates) every ~12 m.
    final jointSpacing = 12 * ppm;
    final jointOffset = -(scene.visualDistance * ppm) % jointSpacing;
    for (var x = jointOffset; x < w + jointSpacing; x += jointSpacing) {
      for (final ry in [trackY + 2, trackY + 9]) {
        canvas.drawRect(
          Rect.fromCenter(center: Offset(x, ry + 0.6), width: 7, height: 3),
          Paint()..color = _shade(_railColor, 0.5),
        );
        canvas.drawCircle(
          Offset(x - 2, ry + 0.6),
          0.7,
          Paint()..color = _shade(_railColor, 1.2),
        );
        canvas.drawCircle(
          Offset(x + 2, ry + 0.6),
          0.7,
          Paint()..color = _shade(_railColor, 1.2),
        );
      }
    }

    // Poles (fast parallax, 1.0) + overhead wires with sag.
    final poleSpacing = 48 * ppm;
    final poleOffset = -(scene.visualDistance * ppm) % poleSpacing;
    final wirePaint = Paint()
      ..color = isNight ? const Color(0xFF3D4E63) : const Color(0xFF4A4A4A)
      ..strokeWidth = 1.3;
    for (final wireY in [trackY - 88, trackY - 80]) {
      final wirePath = Path();
      for (var x = poleOffset - poleSpacing;
          x < w + poleSpacing;
          x += poleSpacing) {
        wirePath.moveTo(x, wireY);
        wirePath.quadraticBezierTo(
          x + poleSpacing / 2,
          wireY + 5,
          x + poleSpacing,
          wireY,
        );
      }
      canvas.drawPath(wirePath, wirePaint);
    }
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
    final tuftOffset = -(scene.visualDistance * ppm * 1.15) % tuftSpacing;
    for (var x = tuftOffset; x < w + tuftSpacing; x += tuftSpacing) {
      canvas.drawLine(Offset(x, h - 6), Offset(x - 3, h - 16), tuftPaint);
      canvas.drawLine(Offset(x + 3, h - 6), Offset(x + 5, h - 14), tuftPaint);
    }

    // Train (rear-to-front so the locomotive draws last, on top).
    for (var i = formation.length - 1; i >= 0; i--) {
      _paintVehicleSide(canvas, size, trackY, ppm, headX, i);
    }

    // Dust kicked up at the wheels at speed (v2.2.0).
    if (scene.speedKmh > 18) {
      final dustBase = headX - formation.length * _vehicleLen * ppm;
      for (var k = 0; k < 26; k++) {
        final phase = (scene.elapsed * 2.2 + k * 0.37) % 1.0;
        final dx = dustBase +
            (k * 53) % (formation.length * _vehicleLen * ppm) -
            phase * 60;
        if (dx < -20 || dx > w + 20) continue;
        canvas.drawCircle(
          Offset(dx, trackY + 2 - phase * 9),
          2.5 + phase * 7,
          Paint()
            ..color = (isNight ? const Color(0xFF8FA3B8) : const Color(0xFFB9A888))
                .withOpacity(0.16 * (1 - phase)),
        );
      }
    }

    // Headlight beam (v2.2.0: soft cone + glow, day and night).
    {
      final beam = Path()
        ..moveTo(headX + 2, trackY - 34)
        ..lineTo(headX + 150, trackY - 58)
        ..lineTo(headX + 150, trackY - 2)
        ..close();
      canvas.drawPath(
        beam,
        Paint()
          ..color =
              const Color(0xFFFFE9A8).withOpacity(isNight ? 0.15 : 0.06),
      );
      canvas.drawCircle(
        Offset(headX + 3, trackY - 34),
        isNight ? 14 : 8,
        Paint()
          ..color =
              const Color(0xFFFFE9A8).withOpacity(isNight ? 0.30 : 0.15),
      );
    }

    if (scene.speedKmh > 55) _paintSpeedLines(canvas, size);

    // Bridge near railing in front of the train (v2.5.0).
    if (scene.onBridge) _paintSideBridgeNear(canvas, size, trackY, ppm);
  }

  /// Far side of a river bridge: water below, steel truss
  /// behind the train, girder under the track (v2.5.0).
  /// Inside-coach window view (v2.10.0): the same living
  /// scenery seen from a passenger seat — window frame,
  /// glass reflection, seat backs, luggage rack and a
  /// gentle sway that grows with speed. The train itself
  /// is not drawn; you ARE in it.
  void _paintInside(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final trackY = h * 0.80;
    final horizonY = trackY - h * 0.20;
    const ppm = 3.6;
    final headX = w * 0.70 + scene.sidePan * ppm;
    final sway = math.sin(scene.elapsed * 1.7) * 3.2 * _speedFactor;
    final bob = math.sin(scene.elapsed * 9.0) * 0.8 * _speedFactor;

    canvas.save();
    canvas.translate(sway, bob);
    _paintSky(canvas, size, horizonY);
    _paintHills(canvas, size, horizonY, scene.headDistance * 0.05);
    canvas.drawRect(
      Rect.fromLTWH(0, horizonY, w, trackY - horizonY),
      Paint()..color = isNight ? const Color(0xFF16293F) : const Color(0xFFB7CF9E),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, trackY + 10, w, h - trackY - 10),
      Paint()..color = isNight ? const Color(0xFF101F31) : const Color(0xFF9DBE86),
    );
    _paintSideTrees(canvas, size, trackY, ppm, 0.45, 34, 0.75);
    _paintSideTrees(canvas, size, trackY, ppm, 0.85, 22, 0.42);
    _paintSideHouses(canvas, size, trackY, ppm);
    _paintBirds(canvas, size, horizonY);
    if (scene.onBridge) _paintSideBridgeFar(canvas, size, trackY, ppm);
    _paintSideStation(canvas, size, trackY, ppm, headX);
    _paintSideCrossing(canvas, size, trackY, ppm);
    // Near track edge rushing past the window sill.
    canvas.drawRect(
      Rect.fromLTWH(0, trackY, w, 12),
      Paint()..color = _ballastColor,
    );
    final sleeperPaint = Paint()..color = _sleeperColor;
    final off = (scene.visualDistance * ppm) % 26;
    for (var x = -off; x < w; x += 26) {
      canvas.drawRect(Rect.fromLTWH(x, trackY + 3, 14, 5), sleeperPaint);
    }
    canvas.drawRect(
      Rect.fromLTWH(0, trackY + 1, w, 2.5),
      Paint()..color = _railColor,
    );
    if (scene.onBridge) _paintSideBridgeNear(canvas, size, trackY, ppm);
    canvas.restore();

    // Cabin frame around the window.
    final win = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.07, h * 0.09, w * 0.93, h * 0.80),
      const Radius.circular(26),
    );
    final cabin = Path()
      ..addRect(Rect.fromLTWH(0, 0, w, h))
      ..addRRect(win)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      cabin,
      Paint()
        ..color = isNight ? const Color(0xFF14181D) : const Color(0xFF2E3A34),
    );
    canvas.drawRRect(
      win,
      Paint()
        ..color = isNight ? const Color(0xFF3A4654) : const Color(0xFF54655B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );
    // Window centre bar + glass reflection.
    canvas.drawRect(
      Rect.fromLTWH(w * 0.495, h * 0.09, 5, h * 0.71),
      Paint()..color = isNight ? const Color(0xFF3A4654) : const Color(0xFF54655B),
    );
    canvas.save();
    canvas.clipRRect(win);
    final glass = Path()
      ..moveTo(w * 0.18, h * 0.80)
      ..lineTo(w * 0.42, h * 0.09)
      ..lineTo(w * 0.56, h * 0.09)
      ..lineTo(w * 0.32, h * 0.80)
      ..close();
    canvas.drawPath(
      glass,
      Paint()..color = Colors.white.withOpacity(isNight ? 0.05 : 0.13),
    );
    canvas.restore();

    // Luggage rack with bag silhouettes (top).
    final rackY = h * 0.045;
    canvas.drawRect(
      Rect.fromLTWH(w * 0.10, rackY + 16, w * 0.80, 4),
      Paint()..color = const Color(0xFF6B7A70),
    );
    final bagPaint = Paint()
      ..color = isNight ? const Color(0xFF232B33) : const Color(0xFF3E5648);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.16, rackY - 2, 46, 18),
          const Radius.circular(5)),
      bagPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.62, rackY - 4, 58, 20),
          const Radius.circular(5)),
      Paint()
        ..color = isNight ? const Color(0xFF2C3540) : const Color(0xFF7A5C3E),
    );

    // Seat backs (bottom) + hanging strap.
    final seatPaint = Paint()
      ..color = isNight ? const Color(0xFF1E2A3A) : const Color(0xFF274E63);
    for (final sx in [w * 0.16, w * 0.58]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(sx, h * 0.84, w * 0.26, h * 0.16),
            const Radius.circular(14)),
        seatPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(sx + w * 0.05, h * 0.815, w * 0.16, h * 0.05),
            const Radius.circular(9)),
        seatPaint,
      );
    }
    final strapX = w * 0.50 + math.sin(scene.elapsed * 2.3) * 4 * _speedFactor;
    canvas.drawLine(
      Offset(w * 0.50, 0),
      Offset(strapX, h * 0.075),
      Paint()
        ..color = const Color(0xFF8A97A5)
        ..strokeWidth = 2.5,
    );
    canvas.drawCircle(
      Offset(strapX, h * 0.085),
      6,
      Paint()
        ..color = const Color(0xFF8A97A5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  /// Real-weather overlay (v2.10.0): rain streaks slant
  /// with speed, fog bands drift, storm flashes rarely.
  /// Unknown weather (null code) draws nothing.
  void _paintWeather(Canvas canvas, Size size) {
    final code = scene.weatherCode;
    if (code == null) return;
    final w = size.width;
    final h = size.height;
    final isRain = (code >= 51 && code <= 67) ||
        (code >= 80 && code <= 82) ||
        code >= 95;
    final isFog = code == 45 || code == 48;
    final isCloudy = code == 2 || code == 3;
    if (isCloudy) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = const Color(0xFF5A6B7A).withOpacity(0.10),
      );
      final cloudPaint = Paint()
        ..color = (isNight ? const Color(0xFF2A3648) : Colors.white)
            .withOpacity(0.5);
      for (var i = 0; i < 4; i++) {
        final cx = (i * 173 + scene.elapsed * 7) % (w + 160) - 80;
        final cy = 18.0 + i * 13;
        canvas.drawOval(Rect.fromLTWH(cx, cy, 110, 22), cloudPaint);
        canvas.drawOval(Rect.fromLTWH(cx + 30, cy - 8, 70, 20), cloudPaint);
      }
    }
    if (isFog) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = Colors.white.withOpacity(0.16),
      );
      for (var i = 0; i < 4; i++) {
        final y = h * (0.30 + i * 0.16);
        final xoff = math.sin(scene.elapsed * 0.3 + i * 1.7) * 30;
        canvas.drawOval(
          Rect.fromLTWH(-60 + xoff, y, w + 120, 26),
          Paint()..color = Colors.white.withOpacity(0.20),
        );
      }
    }
    if (isRain) {
      final slant = -scene.speedKmh * 0.14;
      final dropPaint = Paint()
        ..color = const Color(0xFFBCD8F5).withOpacity(0.75)
        ..strokeWidth = 1.6;
      for (var i = 0; i < 90; i++) {
        final speed = 620.0 + (i % 5) * 90;
        final x = (i * 97.3 + scene.elapsed * (speed * 0.35)) % (w + 60) - 30;
        final y = (i * 61.7 + scene.elapsed * speed) % (h + 30) - 15;
        canvas.drawLine(
          Offset(x, y),
          Offset(x + slant, y + 13),
          dropPaint,
        );
      }
      if (code >= 95 && (scene.elapsed % 7) < 0.12) {
        canvas.drawRect(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = Colors.white.withOpacity(0.22),
        );
      }
    }
  }

  void _paintSideBridgeFar(
    Canvas canvas,
    Size size,
    double trackY,
    double ppm,
  ) {
    final w = size.width;
    final h = size.height;
    // River water.
    final water = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isNight
            ? [const Color(0xFF14304A), const Color(0xFF0B1E30)]
            : [const Color(0xFF5E9CC4), const Color(0xFF2F6B96)],
      ).createShader(Rect.fromLTWH(0, trackY + 26, w, h - trackY - 26));
    canvas.drawRect(Rect.fromLTWH(0, trackY + 26, w, h - trackY - 26), water);
    // Moving wave sparkles.
    final wavePaint = Paint()
      ..color = Colors.white.withOpacity(isNight ? 0.18 : 0.4)
      ..strokeWidth = 1.4;
    final waveSpacing = 26.0;
    final waveOff = -(scene.visualDistance * ppm * 0.35) % waveSpacing;
    for (var x = waveOff; x < w; x += waveSpacing) {
      for (var r = 0; r < 3; r++) {
        final y = trackY + 40 + r * 22 + ((x * 7 + r * 13) % 7);
        if (y > h - 8) continue;
        canvas.drawLine(Offset(x, y), Offset(x + 12, y), wavePaint);
      }
    }
    // Girder under track.
    canvas.drawRect(
      Rect.fromLTWH(0, trackY + 13, w, 12),
      Paint()..color = isNight ? const Color(0xFF3A4656) : const Color(0xFF5B6B7C),
    );
    // Far truss: posts + diagonals above the train.
    final truss = Paint()
      ..color = (isNight ? const Color(0xFF54677E) : const Color(0xFF7A8CA0))
          .withOpacity(0.85)
      ..strokeWidth = 3;
    final postSpacing = 22 * ppm;
    final postOff = -(scene.visualDistance * ppm) % postSpacing;
    final topY = trackY - 118;
    canvas.drawLine(Offset(0, topY), Offset(w, topY), truss);
    for (var x = postOff - postSpacing; x < w + postSpacing; x += postSpacing) {
      canvas.drawLine(Offset(x, trackY + 10), Offset(x, topY), truss);
      canvas.drawLine(Offset(x, trackY + 10), Offset(x + postSpacing, topY), truss);
    }
  }

  /// Near railing of the bridge, drawn over the train's lower
  /// edge so the train reads as *on* the bridge (v2.5.0).
  void _paintSideBridgeNear(
    Canvas canvas,
    Size size,
    double trackY,
    double ppm,
  ) {
    final w = size.width;
    final rail = Paint()
      ..color = isNight ? const Color(0xFF6E8299) : const Color(0xFF93A7BC)
      ..strokeWidth = 2.6;
    canvas.drawLine(Offset(0, trackY - 26), Offset(w, trackY - 26), rail);
    canvas.drawLine(Offset(0, trackY - 8), Offset(w, trackY - 8), rail);
    final postSpacing = 11 * ppm;
    final postOff = -(scene.visualDistance * ppm) % postSpacing;
    for (var x = postOff; x < w + postSpacing; x += postSpacing) {
      canvas.drawLine(Offset(x, trackY + 12), Offset(x, trackY - 26), rail);
    }
  }

  /// Village houses with tin roofs (v2.1.1), parallax 0.6.
  void _paintSideHouses(Canvas canvas, Size size, double trackY, double ppm) {
    const slotMeters = 55.0;
    final spacing = slotMeters * ppm;
    final offset = -(scene.visualDistance * ppm * 0.6) % spacing;
    final baseSlot = (scene.visualDistance * 0.6 / slotMeters).floor();
    for (var k = -1; k * spacing < size.width + spacing; k++) {
      final hash = _hash(baseSlot + k * 7);
      if (hash % 3 == 0) continue; // gaps between homesteads
      final x = offset + k * spacing + (hash % 23);
      final hw = 34.0 + (hash % 3) * 8;
      final hh = 20.0 + (hash % 2) * 6;
      final baseY = trackY - 6;
      // Walls.
      canvas.drawRect(
        Rect.fromLTWH(x, baseY - hh, hw, hh),
        Paint()
          ..color = isNight
              ? const Color(0xFF24344A)
              : const Color(0xFFE8DCC3),
      );
      // Tin roof.
      final roof = Path()
        ..moveTo(x - 3, baseY - hh)
        ..lineTo(x + hw / 2, baseY - hh - 10)
        ..lineTo(x + hw + 3, baseY - hh)
        ..close();
      canvas.drawPath(
        roof,
        Paint()
          ..color = isNight
              ? const Color(0xFF31435C)
              : const Color(0xFF9FB4C7),
      );
      // Door + window (lit at night).
      canvas.drawRect(
        Rect.fromLTWH(x + hw * 0.42, baseY - 12, 7, 12),
        Paint()..color = const Color(0xFF5A4632),
      );
      canvas.drawRect(
        Rect.fromLTWH(x + hw * 0.12, baseY - hh + 6, 8, 7),
        Paint()
          ..color =
              isNight ? const Color(0xFFFFD98A) : const Color(0xFFBFE3F2),
      );
    }
  }

  /// A few birds gliding across the sky (v2.1.1).
  void _paintBirds(Canvas canvas, Size size, double horizonY) {
    if (isNight) return;
    final paint = Paint()
      ..color = const Color(0xFF33506B)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < 5; i++) {
      final drift = (scene.elapsed * (14 + i * 3) + i * 160) %
          (size.width + 120);
      final x = size.width + 60 - drift;
      final y = horizonY * (0.22 + (i % 3) * 0.1) +
          math.sin(scene.elapsed * 2 + i * 1.7) * 3;
      final flap = math.sin(scene.elapsed * 9 + i * 2.1) * 3;
      final path = Path()
        ..moveTo(x - 7, y + flap)
        ..quadraticBezierTo(x - 2, y - 2, x, y)
        ..quadraticBezierTo(x + 2, y - 2, x + 7, y + flap);
      canvas.drawPath(path, paint);
    }
  }

  /// Level crossing with lowered barrier + flashing lights
  /// (v2.1.1), one every ~900 m of visual travel.
  void _paintSideCrossing(Canvas canvas, Size size, double trackY, double ppm) {
    const slotMeters = 900.0;
    final spacing = slotMeters * ppm;
    final offset = -(scene.visualDistance * ppm) % spacing;
    for (var k = 0; k * spacing < size.width + spacing; k++) {
      final x = offset + k * spacing;
      if (x < -80 || x > size.width + 80) continue;
      // Road crossing the track.
      canvas.drawRect(
        Rect.fromLTWH(x - 16, trackY - 4, 32, 22),
        Paint()
          ..color = isNight
              ? const Color(0xFF2A3648)
              : const Color(0xFF8D8578),
      );
      // Signal post + flashing red lights.
      final postX = x + 22;
      canvas.drawLine(
        Offset(postX, trackY + 2),
        Offset(postX, trackY - 46),
        Paint()
          ..color = const Color(0xFF3A3A3A)
          ..strokeWidth = 3,
      );
      final flashOn = (scene.elapsed * 1.6).floor().isEven;
      for (final (lx, on) in [(postX - 5, flashOn), (postX + 5, !flashOn)]) {
        canvas.drawCircle(
          Offset(lx, trackY - 50),
          4,
          Paint()
            ..color = on
                ? const Color(0xFFFF3B30)
                : const Color(0xFF7A2A26),
        );
        if (on) {
          canvas.drawCircle(
            Offset(lx, trackY - 50),
            9,
            Paint()..color = const Color(0xFFFF3B30).withOpacity(0.25),
          );
        }
      }
      // Barrier arm (down while the train passes).
      final moving = scene.speedKmh > 1;
      final armEnd = moving
          ? Offset(postX - 34, trackY - 34)
          : Offset(postX - 10, trackY - 62);
      canvas.drawLine(
        Offset(postX, trackY - 30),
        armEnd,
        Paint()
          ..color = const Color(0xFFFF3B30)
          ..strokeWidth = 3.4,
      );
      canvas.drawLine(
        Offset(postX, trackY - 30),
        armEnd,
        Paint()
          ..color = Colors.white
          ..strokeWidth = 1.4,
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
    final offset = -(scene.visualDistance * ppm * parallax) % spacing;
    final baseSlot = (scene.visualDistance * parallax / slotMeters).floor();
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
      // Waiting passengers on the platform (v2.1.1).
      final peoplePaint = Paint()
        ..color = isNight ? const Color(0xFF0E1622) : const Color(0xFF33475B);
      for (var pi = 0; pi < 6; pi++) {
        final px = cx - 120 + pi * 44 + (_hash(i * 31 + pi) % 13);
        final bob = math.sin(scene.elapsed * 2 + pi * 1.9) * 0.8;
        canvas.drawCircle(Offset(px, trackY - 16 + bob), 3.2, peoplePaint);
        canvas.drawRect(
          Rect.fromLTWH(px - 2.4, trackY - 13 + bob, 4.8, 11),
          peoplePaint,
        );
      }

      // Boarding guidance (v2.5.0): while the train stands at
      // this station, platform-edge green lights pulse and
      // coach-position markers show where each coach stops,
      // with a boarding arrow toward the platform side.
      if (isAt) {
        final pulse = 0.55 + 0.45 * math.sin(scene.elapsed * 4);
        for (var lx = cx - 165; lx < cx + 165; lx += 22) {
          canvas.drawCircle(
            Offset(lx, trackY + 4),
            3.4,
            Paint()
              ..color = const Color(0xFF2EE66B).withOpacity(0.35 + 0.5 * pulse),
          );
          canvas.drawCircle(
            Offset(lx, trackY + 4),
            1.6,
            Paint()..color = const Color(0xFFB9FFD2),
          );
        }
        // Coach markers above the platform at coach centres.
        for (var ci = 0; ci < formation.length; ci++) {
          final unit = formation[ci];
          final frontX = headX - ci * _vehicleLen * ppm;
          final lenPx = (unit.kind == CoachKind.locomotive
                  ? _locoLen
                  : _vehicleLen) *
              ppm;
          final mx = frontX - lenPx / 2;
          if (mx < cx - 175 || mx > cx + 175) continue;
          final markerRect = Rect.fromCenter(
            center: Offset(mx, trackY - 96),
            width: 26,
            height: 18,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(markerRect, const Radius.circular(4)),
            Paint()..color = _gold,
          );
          _drawText(
            canvas,
            unit.letter ?? (language == 'bn' ? 'ইঞ্জিন' : 'Loco'),
            markerRect.center,
            11,
            const Color(0xFF1B4332),
            bold: true,
          );
          canvas.drawLine(
            Offset(mx, trackY - 86),
            Offset(mx, trackY - 62),
            Paint()
              ..color = _gold.withOpacity(0.8)
              ..strokeWidth = 1.6,
          );
        }
        // Boarding arrow toward the platform (down = this side).
        final arrowY = trackY - 112 + math.sin(scene.elapsed * 3) * 2;
        final arrow = Path()
          ..moveTo(cx - 9, arrowY)
          ..lineTo(cx + 9, arrowY)
          ..lineTo(cx, arrowY + 12)
          ..close();
        canvas.drawPath(
          arrow,
          Paint()..color = const Color(0xFF2EE66B).withOpacity(0.9),
        );
        _drawText(
          canvas,
          language == 'bn' ? 'এই দিকে উঠুন · নামুন' : 'Board / alight this side',
          Offset(cx, arrowY - 12),
          11,
          Colors.white,
          bold: true,
        );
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
    final sway = math.sin(scene.visualDistance / 8 + index * 1.1) *
        0.8 *
        _speedFactor;
    final pitch = math.sin(scene.visualDistance / 11 + index * 0.9) *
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

    // Soft layered contact shadow (v2.2.0).
    for (final (sw, so) in [(1.05, 0.10), (0.98, 0.14), (0.9, 0.20)]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(centerX, trackY + 8),
          width: lengthPx * sw,
          height: 9,
        ),
        Paint()
          ..color =
              Colors.black.withOpacity((isNight ? so * 1.6 : so)),
      );
    }

    // Realistic sprite (v2.13.2): photo-art BR loco / LHB coach
    // replaces the vector vehicle in the side view.
    final sprite = isLoco ? locoSprite : coachSprite;
    if (sprite != null) {
      final dst = Rect.fromLTRB(
        rearX,
        bodyTop - 16,
        frontX,
        trackY + 2,
      );
      canvas.drawImageRect(
        sprite,
        Rect.fromLTWH(
          0,
          0,
          sprite.width.toDouble(),
          sprite.height.toDouble(),
        ),
        dst,
        Paint()..filterQuality = FilterQuality.medium,
      );
      // Night: warm window glow strip over the sprite.
      if (isNight && !isLoco) {
        canvas.drawRect(
          Rect.fromLTRB(
            rearX + lengthPx * 0.12,
            bodyTop + 2,
            frontX - lengthPx * 0.12,
            bodyTop + 16,
          ),
          Paint()..color = const Color(0xFFFFD98A).withOpacity(0.18),
        );
      }
      if (selected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(dst.inflate(3), const Radius.circular(10)),
          Paint()
            ..color = _gold.withOpacity(0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(dst, const Radius.circular(8)),
          Paint()
            ..color = _gold
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4,
        );
      }
      if (unit.letter != null) {
        _drawText(
          canvas,
          unit.letter!,
          Offset(centerX, bodyTop + 26),
          13,
          Colors.white,
          bold: true,
        );
      }
      scene.coachRects[index] = dst;
      canvas.restore();
      return;
    }

    // Bogies + wheels (v2.2.0: frames, coil springs, axle
    // boxes, brake discs, flanged wheels with hub bolts).
    for (final bogieT in [0.18, 0.82]) {
      final bogieX = rearX + lengthPx * bogieT;
      // Frame beams.
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(bogieX, trackY - 7),
          width: 30,
          height: 4,
        ),
        Paint()..color = _underColor,
      );
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(bogieX, trackY - 3.5),
          width: 24,
          height: 3,
        ),
        Paint()..color = _shade(_underColor, 1.25),
      );
      // Coil springs (zigzag) above each axle box.
      final springPaint = Paint()
        ..color = const Color(0xFF6E7B88)
        ..strokeWidth = 1.1
        ..style = PaintingStyle.stroke;
      for (final wheelOff in [-9.0, 9.0]) {
        final sx = bogieX + wheelOff;
        final spring = Path()..moveTo(sx - 2.5, trackY - 12.8);
        for (var s = 0; s < 3; s++) {
          spring.lineTo(sx + 2.5, trackY - 12.8 + s * 1.6 + 0.8);
          spring.lineTo(sx - 2.5, trackY - 12.8 + (s + 1) * 1.6);
        }
        canvas.drawPath(spring, springPaint);
        // Axle box centred on the wheel axle.
        canvas.drawRect(
          Rect.fromCenter(center: Offset(sx, trackY - 4.8), width: 6, height: 6),
          Paint()..color = _shade(_underColor, 1.35),
        );
        canvas.drawCircle(
          Offset(sx, trackY - 4.8),
          1.6,
          Paint()..color = const Color(0xFF9AA5B1),
        );
      }
      for (final wheelOff in [-9.0, 9.0]) {
        // Wheel centre sits so the tyre tread rests exactly on
        // the rail head (trackY + 2) — the train never leaves
        // the line (v2.2.0 line-lock).
        final wheelC = Offset(bogieX + wheelOff, trackY - 4.8);
        // Tyre + flange highlight + brake disc.
        canvas.drawCircle(wheelC, 6.8, Paint()..color = const Color(0xFF15181C));
        canvas.drawArc(
          Rect.fromCircle(center: wheelC, radius: 6.8),
          -2.4,
          1.5,
          false,
          Paint()
            ..color = Colors.white.withOpacity(isNight ? 0.18 : 0.35)
            ..strokeWidth = 1.1
            ..style = PaintingStyle.stroke,
        );
        canvas.drawCircle(wheelC, 4.4, Paint()..color = const Color(0xFF3E4750));
        canvas.drawCircle(wheelC, 2.2, Paint()..color = const Color(0xFF9AA5B1));
        final angle = scene.headDistance / 0.45;
        final spokePaint = Paint()
          ..color = const Color(0xFF707D8A)
          ..strokeWidth = 1.3;
        canvas.drawLine(
          wheelC + Offset(math.cos(angle) * 5.6, math.sin(angle) * 5.6),
          wheelC - Offset(math.cos(angle) * 5.6, math.sin(angle) * 5.6),
          spokePaint,
        );
        canvas.drawLine(
          wheelC +
              Offset(math.cos(angle + math.pi / 2) * 5.6,
                  math.sin(angle + math.pi / 2) * 5.6),
          wheelC -
              Offset(math.cos(angle + math.pi / 2) * 5.6,
                  math.sin(angle + math.pi / 2) * 5.6),
          spokePaint,
        );
        // Hub bolts.
        for (var b = 0; b < 4; b++) {
          final ba = angle + b * math.pi / 2 + 0.4;
          canvas.drawCircle(
            wheelC + Offset(math.cos(ba) * 1.5, math.sin(ba) * 1.5),
            0.55,
            Paint()..color = const Color(0xFF39424C),
          );
        }
      }
    }
    // Underframe equipment boxes between bogies.
    if (!isLoco) {
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(centerX - lengthPx * 0.08, trackY - 8),
          width: lengthPx * 0.2,
          height: 6,
        ),
        Paint()..color = _shade(_underColor, 1.15),
      );
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(centerX + lengthPx * 0.14, trackY - 8),
          width: lengthPx * 0.12,
          height: 6,
        ),
        Paint()..color = _shade(_underColor, 1.05),
      );
    } else {
      // Loco fuel tank.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(centerX, trackY - 8),
            width: lengthPx * 0.34,
            height: 7,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = _shade(_underColor, 1.2),
      );
    }

    // 3D extrusion (v2.1.0): depth vector up-right; draw the
    // far-side copy, roof plane and front end face so each
    // coach reads as a solid 3D box, not a flat cut-out.
    const depthX = 10.0;
    const depthY = -8.0;
    final farPaint = Paint()..color = _shade(body, 0.72);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          rearX + depthX,
          bodyTop + depthY,
          frontX + depthX,
          bodyBottom + depthY,
        ),
        const Radius.circular(7),
      ),
      farPaint,
    );
    // Roof plane.
    final roofPlane = Path()
      ..moveTo(rearX + 2, bodyTop)
      ..lineTo(frontX - (isLoco ? 18 : 2), bodyTop)
      ..lineTo(frontX - (isLoco ? 18 : 2) + depthX, bodyTop + depthY)
      ..lineTo(rearX + 2 + depthX, bodyTop + depthY)
      ..close();
    canvas.drawPath(roofPlane, Paint()..color = _shade(_roofColor, 0.94));
    // Front end face (gangway end) with a small window.
    final endFace = Path()
      ..moveTo(frontX, bodyTop + (isLoco ? 16 : 2))
      ..lineTo(frontX + depthX, bodyTop + (isLoco ? 16 : 2) + depthY)
      ..lineTo(frontX + depthX, bodyBottom + depthY)
      ..lineTo(frontX, bodyBottom)
      ..close();
    canvas.drawPath(endFace, Paint()..color = _shade(body, 0.82));
    if (!isLoco) {
      canvas.drawRect(
        Rect.fromLTRB(
          frontX + depthX * 0.35,
          bodyTop + 12 + depthY * 0.4,
          frontX + depthX * 0.75,
          bodyTop + 22 + depthY * 0.4,
        ),
        Paint()..color = _windowColor,
      );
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

    // Realistic body shading (v2.2.0): multi-stop gradient,
    // panel seams, waist line, rivets and weathering grime.
    final shadeRect = Rect.fromLTRB(rearX, bodyTop, frontX, bodyBottom);
    canvas.save();
    canvas.clipPath(bodyPath);
    canvas.drawRect(
      shadeRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withOpacity(isNight ? 0.06 : 0.20),
            Colors.white.withOpacity(0.03),
            Colors.transparent,
            Colors.black.withOpacity(0.10),
            Colors.black.withOpacity(0.30),
          ],
          stops: const [0.0, 0.18, 0.45, 0.78, 1.0],
        ).createShader(shadeRect),
    );
    // Horizontal waist + lower panel lines.
    final panelPaint = Paint()
      ..color = Colors.black.withOpacity(0.16)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(rearX, bodyTop + 25),
      Offset(frontX, bodyTop + 25),
      panelPaint,
    );
    canvas.drawLine(
      Offset(rearX, bodyBottom - 6),
      Offset(frontX, bodyBottom - 6),
      panelPaint,
    );
    // Vertical panel seams per window bay.
    final seamPaint = Paint()
      ..color = Colors.black.withOpacity(0.12)
      ..strokeWidth = 0.9;
    const bays = 6;
    for (var bIdx = 1; bIdx < bays; bIdx++) {
      final sx = rearX + lengthPx * bIdx / bays;
      canvas.drawLine(
        Offset(sx, bodyTop + 3),
        Offset(sx, bodyBottom - 3),
        seamPaint,
      );
    }
    // Rivets along the lower seam.
    final rivetPaint = Paint()
      ..color = Colors.white.withOpacity(0.22);
    for (var rx = rearX + 6; rx < frontX - 4; rx += 7) {
      canvas.drawCircle(Offset(rx, bodyBottom - 3.4), 0.7, rivetPaint);
    }
    // Weathering: grime streaks under windows + bottom edge.
    final grimePaint = Paint()
      ..color = Colors.black.withOpacity(0.10);
    for (var gIdx = 0; gIdx < 5; gIdx++) {
      final gx = rearX + 14 + gIdx * lengthPx / 5.5;
      canvas.drawRect(
        Rect.fromLTWH(gx, bodyTop + 23, 3.5, 9),
        grimePaint,
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(rearX, bodyBottom - 3, lengthPx, 3),
      Paint()..color = Colors.black.withOpacity(0.18),
    );
    canvas.restore();

    // Coupler + air hose to the vehicle behind (v2.2.0).
    if (index < formation.length - 1) {
      final gapPx = _vehicleLen * ppm - lengthPx;
      final cy = bodyBottom - 6;
      canvas.drawLine(
        Offset(rearX, cy),
        Offset(rearX - gapPx * 0.55, cy),
        Paint()
          ..color = _underColor
          ..strokeWidth = 3,
      );
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(rearX - gapPx * 0.62, cy),
          width: 5,
          height: 6,
        ),
        Paint()..color = _shade(_underColor, 1.3),
      );
      final hose = Path()
        ..moveTo(rearX - 2, cy + 2)
        ..quadraticBezierTo(
          rearX - gapPx * 0.5,
          cy + 9,
          rearX - gapPx + 2,
          cy + 2,
        );
      canvas.drawPath(
        hose,
        Paint()
          ..color = const Color(0xFF22262B)
          ..strokeWidth = 1.8
          ..style = PaintingStyle.stroke,
      );
    }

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
      // Roof vents + rain gutter (v2.2.0).
      for (final vt in [0.22, 0.5, 0.78]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(rearX + lengthPx * vt, bodyTop - 6),
              width: 9,
              height: 4.5,
            ),
            const Radius.circular(2),
          ),
          Paint()..color = _shade(_roofColor, 0.8),
        );
      }
      canvas.drawLine(
        Offset(rearX + 3, bodyTop + 2.5),
        Offset(frontX - 3, bodyTop + 2.5),
        Paint()
          ..color = Colors.black.withOpacity(0.20)
          ..strokeWidth = 1,
      );
    } else {
      // Side grilles (vertical slats) + handrail (v2.2.0).
      final grillePaint = Paint()
        ..color = Colors.black.withOpacity(0.35)
        ..strokeWidth = 1.2;
      for (var gx = rearX + 26; gx < rearX + 62; gx += 4) {
        canvas.drawLine(
          Offset(gx, bodyTop + 12),
          Offset(gx, bodyTop + 30),
          grillePaint,
        );
      }
      canvas.drawRect(
        Rect.fromLTRB(rearX + 24, bodyTop + 11, rearX + 64, bodyTop + 31),
        Paint()
          ..color = Colors.black.withOpacity(0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      // Handrail with stanchions.
      final railY = bodyTop + 33;
      canvas.drawLine(
        Offset(rearX + 6, railY),
        Offset(frontX - 14, railY),
        Paint()
          ..color = const Color(0xFFD8DEE6)
          ..strokeWidth = 1.3,
      );
      for (var hx = rearX + 10; hx < frontX - 16; hx += 16) {
        canvas.drawLine(
          Offset(hx, railY),
          Offset(hx, railY + 4),
          Paint()
            ..color = const Color(0xFFD8DEE6)
            ..strokeWidth = 1,
        );
      }
      // Number plate.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(rearX + 44, bodyTop + 38),
            width: 22,
            height: 9,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = const Color(0xFF1B4332),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(rearX + 44, bodyTop + 38),
            width: 22,
            height: 9,
          ),
          const Radius.circular(2),
        ),
        Paint()
          ..color = _gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      // Cab steps.
      for (var st = 0; st < 3; st++) {
        canvas.drawRect(
          Rect.fromLTWH(frontX - 30 + st * 2, bodyBottom + st * 3, 12, 2.2),
          Paint()..color = _shade(_underColor, 1.3),
        );
      }
      // Exhaust stack + speed-based smoke (v2.2.0: continuous
      // haze at speed, darker puffs while accelerating).
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(frontX - 30, bodyTop - 8),
          width: 9,
          height: 7,
        ),
        Paint()..color = _underColor,
      );
      final accelerating = scene.motion.targetSpeedKmh > scene.speedKmh + 3;
      if (scene.speedKmh > 4 || accelerating) {
        final puffCount = accelerating ? 7 : 4;
        for (var k = 0; k < puffCount; k++) {
          final phase = (scene.elapsed * (accelerating ? 1.6 : 1.0) + k * 0.19) % 1.0;
          canvas.drawCircle(
            Offset(
              frontX - 30 - phase * (60 + scene.speedKmh * 0.6),
              bodyTop - 14 - phase * 30,
            ),
            3.5 + phase * 11,
            Paint()
              ..color = (accelerating
                      ? const Color(0xFF2B2F36)
                      : const Color(0xFF9AA5B1))
                  .withOpacity((accelerating ? 0.30 : 0.16) * (1 - phase)),
          );
        }
      }
      // Headlight with glow.
      canvas.drawCircle(
        Offset(frontX - 3, bodyTop + 26),
        6.5,
        Paint()..color = const Color(0xFFFFF3C4).withOpacity(0.35),
      );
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
      // Cab windows with glass gradient + wiper (v2.2.0).
      for (final cabRect in [
        Rect.fromLTRB(frontX - 34, bodyTop + 10, frontX - 24, bodyTop + 22),
        Rect.fromLTRB(rearX + 8, bodyTop + 11, rearX + 20, bodyTop + 21),
      ]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(cabRect, const Radius.circular(2)),
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _shade(_windowColor, 1.35),
                _windowColor,
                _shade(_windowColor, 0.7),
              ],
            ).createShader(cabRect),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(cabRect, const Radius.circular(2)),
          Paint()
            ..color = Colors.black.withOpacity(0.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
      }
      // Wiper on the front cab window.
      canvas.drawLine(
        Offset(frontX - 29, bodyTop + 21),
        Offset(frontX - 25.5, bodyTop + 13),
        Paint()
          ..color = const Color(0xFF22262B)
          ..strokeWidth = 1.2,
      );
    } else {
      const windows = 6;
      final usable = lengthPx - 22;
      for (var k = 0; k < windows; k++) {
        final wx = rearX + 11 + usable * k / windows;
        final winRect =
            Rect.fromLTWH(wx, bodyTop + 11, usable / windows * 0.62, 10);
        final winR = RRect.fromRectAndRadius(winRect, const Radius.circular(2));
        // Glass: sky-reflection gradient (v2.2.0).
        canvas.drawRRect(
          winR,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isNight
                  ? [
                      const Color(0xFFFFD98A),
                      const Color(0xFFE8B96A),
                      const Color(0xFF8A6A3A),
                    ]
                  : [
                      _shade(_windowColor, 1.4),
                      _windowColor,
                      _shade(_windowColor, 0.65),
                    ],
            ).createShader(winRect),
        );
        // Interior: seat backs + passenger silhouettes
        // (deterministic per coach/window, v2.2.0).
        canvas.save();
        canvas.clipRRect(winR);
        final interiorPaint = Paint()
          ..color = Colors.black.withOpacity(isNight ? 0.35 : 0.28);
        canvas.drawRect(
          Rect.fromLTWH(
            winRect.left + 1,
            winRect.bottom - 3.4,
            winRect.width - 2,
            3.4,
          ),
          interiorPaint,
        );
        final seed = _hash(index * 61 + k * 17);
        if (seed % 3 != 0) {
          final headX = winRect.left + winRect.width * (0.3 + (seed % 40) / 100);
          canvas.drawCircle(
            Offset(headX, winRect.bottom - 4.6),
            2.1,
            interiorPaint,
          );
          canvas.drawRect(
            Rect.fromLTWH(headX - 2.2, winRect.bottom - 3.2, 4.4, 3.2),
            interiorPaint,
          );
        }
        // Diagonal reflection streak.
        if (!isNight) {
          canvas.drawLine(
            Offset(winRect.left + 2, winRect.bottom - 1.5),
            Offset(winRect.left + winRect.width * 0.45, winRect.top + 1.5),
            Paint()
              ..color = Colors.white.withOpacity(0.5)
              ..strokeWidth = 1.6,
          );
        }
        canvas.restore();
        // Rubber seal frame.
        canvas.drawRRect(
          winR,
          Paint()
            ..color = Colors.black.withOpacity(0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
      }
      // Doors near both ends — open with a dark doorway and a
      // step while dwelling at a station (v2.1.1).
      final atStation = scene.motion.atStationIndex != null;
      if (atStation) {
        final doorwayPaint = Paint()..color = const Color(0xFF14181D);
        canvas.drawRect(
          Rect.fromLTWH(rearX + 3, bodyTop + 8, 8, bodyH - 8),
          doorwayPaint,
        );
        canvas.drawRect(
          Rect.fromLTWH(frontX - 11, bodyTop + 8, 8, bodyH - 8),
          doorwayPaint,
        );
        final stepPaint = Paint()..color = _underColor;
        canvas.drawRect(
          Rect.fromLTWH(rearX + 2, bodyBottom, 10, 3),
          stepPaint,
        );
        canvas.drawRect(
          Rect.fromLTWH(frontX - 12, bodyBottom, 10, 3),
          stepPaint,
        );
      } else {
        final doorPaint = Paint()
          ..color = _shade(body, 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        canvas.drawRect(Rect.fromLTWH(rearX + 3, bodyTop + 8, 7, bodyH - 10), doorPaint);
        canvas.drawRect(Rect.fromLTWH(frontX - 10, bodyTop + 8, 7, bodyH - 10), doorPaint);
      }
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

  // Orbit camera ----------------------------------------------------------

  /// Free-orbit camera (v2.0.9): a pinhole projection of the same
  /// world the chase camera draws (curved track, articulated
  /// coaches, stations, scenery), so the user can swing around
  /// the train. Vehicles are boxes projected corner-by-corner
  /// with painter's-algorithm face sorting; coach screen rects
  /// are the projected corner bounds, feeding the same tap
  /// hit-test as the other cameras. Orbit state lives in the
  /// scene (eased in _onFrame), so repaint flows through the
  /// existing scene notifier — no extra repaint triggers.
  void _paintOrbit(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final focal = orbitFocal(h);
    final focus = scene.orbitFocus;
    final eye = orbitEyePosition(
      yaw: scene.orbitYaw,
      pitch: scene.orbitPitch,
      distance: scene.orbitDistance,
    );
    final view = OrbitView.lookAt(
      eye,
      const Vec3(0, orbitTargetHeightMeters, 0),
    );
    final horizonY = orbitHorizonY(
      pitch: scene.orbitPitch,
      height: h,
      focal: focal,
    );

    _paintSky(canvas, size, horizonY);
    _paintHills(
      canvas,
      size,
      horizonY,
      scene.orbitYaw * 140 + scene.headDistance * 0.05,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, horizonY, w, h - horizonY),
      Paint()..color = isNight ? const Color(0xFF14273C) : const Color(0xFFB7CF9E),
    );

    // Track-relative world point: [behindFront] metres behind the
    // locomotive front, [lateralOffset] metres right of the track
    // centre there, [y] metres up. Sampling the lateral curve per
    // point makes track and train bend together.
    final focusLat = trackLateralAt(scene.headDistance - focus);
    Vec3 trackPoint(double behindFront, double lateralOffset, double y) {
      final worldDist = scene.headDistance - behindFront;
      return Vec3(
        trackLateralAt(worldDist) - focusLat + lateralOffset,
        y,
        focus - behindFront,
      );
    }

    OrbitProjection? proj(Vec3 p) =>
        view.project(p, width: w, height: h, focal: focal);

    void quad(Vec3 a, Vec3 b, Vec3 c, Vec3 d, Paint paint) {
      final pa = proj(a);
      final pb = proj(b);
      final pc = proj(c);
      final pd = proj(d);
      if (pa == null || pb == null || pc == null || pd == null) return;
      canvas.drawPath(
        Path()
          ..moveTo(pa.x, pa.y)
          ..lineTo(pb.x, pb.y)
          ..lineTo(pc.x, pc.y)
          ..lineTo(pd.x, pd.y)
          ..close(),
        paint,
      );
    }

    // Fields: longitudinal strips either side of the track,
    // alternating shades every 30 m (as in the chase view).
    final fieldPaints = [
      Paint()..color = isNight ? const Color(0xFF16293F) : const Color(0xFFB7CF9E),
      Paint()..color = isNight ? const Color(0xFF132539) : const Color(0xFFA5C48B),
    ];
    for (var k = 0; k < 16; k++) {
      final b = focus - 240 + k * 30.0;
      final paint = fieldPaints[k % 2];
      quad(
        trackPoint(b, -90, 0),
        trackPoint(b, -3.4, 0),
        trackPoint(b + 30, -3.4, 0),
        trackPoint(b + 30, -90, 0),
        paint,
      );
      quad(
        trackPoint(b, 3.4, 0),
        trackPoint(b, 90, 0),
        trackPoint(b + 30, 90, 0),
        trackPoint(b + 30, 3.4, 0),
        paint,
      );
    }

    // Ballast, sleepers and rails along the curve.
    final ballastPaint = Paint()..color = _ballastColor;
    for (var k = 0; k < 48; k++) {
      final b = focus - 240 + k * 10.0;
      quad(
        trackPoint(b, -2.7, 0.02),
        trackPoint(b, 2.7, 0.02),
        trackPoint(b + 10, 2.7, 0.02),
        trackPoint(b + 10, -2.7, 0.02),
        ballastPaint,
      );
    }
    final sleeperPaint = Paint()
      ..color = _sleeperColor
      ..style = PaintingStyle.stroke;
    for (var b = focus - 240; b < focus + 240; b += 5) {
      final p1 = proj(trackPoint(b, -1.35, 0.05));
      final p2 = proj(trackPoint(b, 1.35, 0.05));
      if (p1 == null || p2 == null) continue;
      sleeperPaint.strokeWidth = math.max(1.0, 0.28 * focal / p1.depth);
      canvas.drawLine(Offset(p1.x, p1.y), Offset(p2.x, p2.y), sleeperPaint);
    }
    for (final side in [-0.84, 0.84]) {
      final rail = Path();
      var started = false;
      for (var b = focus - 240; b <= focus + 240; b += 12) {
        final p = proj(trackPoint(b, side, 0.08));
        if (p == null) {
          started = false;
          continue;
        }
        if (!started) {
          rail.moveTo(p.x, p.y);
          started = true;
        } else {
          rail.lineTo(p.x, p.y);
        }
      }
      canvas.drawPath(
        rail,
        Paint()
          ..color = _railColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }

    // Stations: platform slab + name board billboard.
    for (var i = 0; i < scene.stops.length; i++) {
      final stationBehind = scene.headDistance - _stationDistance(i);
      if ((stationBehind - focus).abs() > 260) continue;
      quad(
        trackPoint(stationBehind - 45, 2.4, 0.6),
        trackPoint(stationBehind - 45, 7.5, 0.6),
        trackPoint(stationBehind + 45, 7.5, 0.6),
        trackPoint(stationBehind + 45, 2.4, 0.6),
        Paint()
          ..color = isNight ? const Color(0xFF33465E) : const Color(0xFFCFC8B8),
      );
      final baseP = proj(trackPoint(stationBehind, 4.6, 0.6));
      if (baseP != null && baseP.depth > 3) {
        _paintStationBoard(
          canvas,
          Offset(baseP.x, baseP.y),
          focal / baseP.depth,
          scene.stops[i].station.nameFor(language),
          highlight: scene.motion.nextStopIndex == i ||
              scene.motion.atStationIndex == i,
        );
      }
    }

    // Scenery billboards (trees, bushes, poles, signals),
    // far-to-near by view depth. Slots mirror the chase view.
    final scenery = <({
      double depth,
      Offset base,
      double ppm,
      int hash,
      int side,
      int kind,
    })>[];
    void addBillboard(double behindFront, double lateral, int hash, int side, int kind) {
      final p = proj(trackPoint(behindFront, lateral, 0));
      if (p == null || p.depth < 2) return;
      if (p.x < -140 || p.x > w + 140 || p.y < -100 || p.y > h + 80) return;
      scenery.add((
        depth: p.depth,
        base: Offset(p.x, p.y),
        ppm: focal / p.depth,
        hash: hash,
        side: side,
        kind: kind,
      ));
    }

    final slotMin = ((scene.headDistance - (focus + 250)) / 26).floor();
    final slotMax = ((scene.headDistance - (focus - 250)) / 26).ceil();
    for (var s = slotMin; s <= slotMax; s++) {
      final behindFront = scene.headDistance - s * 26.0;
      final hash = _hash(s);
      final side = s.isEven ? -1 : 1;
      final kind = s % 5 == 0 ? 0 : (hash % 3 == 0 ? 1 : 2);
      addBillboard(behindFront, side * (5.5 + (hash % 5)), hash, side, kind);
    }
    final signalMin = ((scene.headDistance - (focus + 250)) / 500).floor();
    final signalMax = ((scene.headDistance - (focus - 250)) / 500).ceil();
    for (var s = signalMin; s <= signalMax; s++) {
      addBillboard(scene.headDistance - (s * 500.0 + 250), 3.4, 0, 1, 3);
    }
    scenery.sort((a, b) => b.depth.compareTo(a.depth));
    for (final item in scenery) {
      switch (item.kind) {
        case 0:
          _paintPole(canvas, item.base, item.ppm, item.side);
        case 1:
          _paintBush(canvas, item.base, item.ppm, item.hash);
        case 3:
          _paintSignal(canvas, item.base, item.ppm);
        default:
          _paintTree(canvas, item.base, item.ppm, item.hash);
      }
    }

    // Vehicles far-to-near by centre depth. The reverse (nearest
    // first) becomes the tap hit order, so overlapping bounds in
    // three-quarter views pick the coach on top.
    final depths = <double>[
      for (var i = 0; i < formation.length; i++)
        view.depthOf(trackPoint(vehicleCentreBehindFrontMeters(i), 0, 2)),
    ];
    final order = <int>[for (var i = 0; i < formation.length; i++) i]
      ..sort((a, b) => depths[b].compareTo(depths[a]));
    scene.coachHitOrder = order.reversed.toList();
    for (final i in order) {
      _paintVehicleOrbit(canvas, size, view, focal, focusLat, i);
    }

    if (scene.speedKmh > 60) _paintSpeedLines(canvas, size);
  }

  void _paintVehicleOrbit(
    Canvas canvas,
    Size size,
    OrbitView view,
    double focal,
    double focusLat,
    int index,
  ) {
    final unit = formation[index];
    final isLoco = unit.kind == CoachKind.locomotive;
    final length = isLoco ? _locoLen : _vehicleLen;
    final halfL = length / 2;
    const halfW = _coachWidthM / 2;
    const bottomY = 0.45;
    const topY = bottomY + _coachHeightM;
    const midY = (bottomY + topY) / 2;

    final centreBehind = vehicleCentreBehindFrontMeters(index);
    final worldDist = scene.headDistance - centreBehind;
    final centre = Vec3(
      trackLateralAt(worldDist) - focusLat,
      0,
      scene.orbitFocus - centreBehind,
    );
    final heading = trackHeadingAt(worldDist);
    final cosH = math.cos(heading);
    final sinH = math.sin(heading);
    final sway = math.sin(scene.headDistance / 9 + index * 1.15) *
        0.05 *
        _speedFactor;

    // Local axes: right = (cosH, 0, -sinH), forward = (sinH, 0, cosH).
    Vec3 corner(double lx, double y, double lz) => Vec3(
          centre.x + lx * cosH + lz * sinH,
          y + sway,
          centre.z - lx * sinH + lz * cosH,
        );

    // Project the 8 box corners; the orbit distance limits keep
    // the focused train in front of the near plane, so a null
    // corner means the vehicle is safely skippable.
    final projected = <OrbitProjection>[];
    for (final lx in [-halfW, halfW]) {
      for (final y in [bottomY, topY]) {
        for (final lz in [-halfL, halfL]) {
          final p = view.project(
            corner(lx, y, lz),
            width: size.width,
            height: size.height,
            focal: focal,
          );
          if (p == null) return;
          projected.add(p);
        }
      }
    }
    var minX = projected.first.x;
    var maxX = projected.first.x;
    var minY = projected.first.y;
    var maxY = projected.first.y;
    for (final p in projected) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    final bounds = Rect.fromLTRB(minX, minY, maxX, maxY);
    if (bounds.right < -40 ||
        bounds.left > size.width + 40 ||
        bounds.bottom < -40 ||
        bounds.top > size.height + 40) {
      return;
    }

    final depthC = view.depthOf(corner(0, midY, 0));
    final ppm = depthC > 1 ? focal / depthC : focal;
    final selected = selectedCoach == index;
    final body = isLoco ? _shade(trainColor, 0.92) : trainColor;
    final sideShade = _shade(body, 0.82);

    // Shadow.
    final groundP = view.project(
      Vec3(centre.x, 0, centre.z),
      width: size.width,
      height: size.height,
      focal: focal,
    );
    if (groundP != null) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(groundP.x, groundP.y),
          width: bounds.width * 0.92,
          height: math.max(3.0, bounds.width * 0.07),
        ),
        Paint()..color = Colors.black.withOpacity(isNight ? 0.35 : 0.20),
      );
    }

    void faceQuad(List<Vec3> points, Paint paint) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final p = view.project(
          points[i],
          width: size.width,
          height: size.height,
          focal: focal,
        );
        if (p == null) return;
        if (i == 0) {
          path.moveTo(p.x, p.y);
        } else {
          path.lineTo(p.x, p.y);
        }
      }
      path.close();
      canvas.drawPath(path, paint);
    }

    // Visible faces of the convex box (backface-culled), drawn
    // far-to-near. Kind: 0 roof, 1 right side, 2 left side,
    // 3 front, 4 rear.
    final rightN = Vec3(cosH, 0, -sinH);
    final faces = <({int kind, List<Vec3> points, Color color, double depth})>[];
    void addFace(
      int kind,
      List<Vec3> points,
      Vec3 normal,
      Vec3 faceCentre,
      Color color,
    ) {
      if (normal.dot(view.eye - faceCentre) <= 0) return;
      faces.add((
        kind: kind,
        points: points,
        color: color,
        depth: view.depthOf(faceCentre),
      ));
    }

    addFace(
      0,
      [
        corner(-halfW, topY, -halfL),
        corner(halfW, topY, -halfL),
        corner(halfW, topY, halfL),
        corner(-halfW, topY, halfL),
      ],
      const Vec3(0, 1, 0),
      corner(0, topY, 0),
      _roofColor,
    );
    addFace(
      1,
      [
        corner(halfW, bottomY, -halfL),
        corner(halfW, bottomY, halfL),
        corner(halfW, topY, halfL),
        corner(halfW, topY, -halfL),
      ],
      rightN,
      corner(halfW, midY, 0),
      sideShade,
    );
    addFace(
      2,
      [
        corner(-halfW, bottomY, halfL),
        corner(-halfW, bottomY, -halfL),
        corner(-halfW, topY, -halfL),
        corner(-halfW, topY, halfL),
      ],
      Vec3(-cosH, 0, sinH),
      corner(-halfW, midY, 0),
      sideShade,
    );
    addFace(
      3,
      [
        corner(-halfW, bottomY, halfL),
        corner(halfW, bottomY, halfL),
        corner(halfW, topY, halfL),
        corner(-halfW, topY, halfL),
      ],
      Vec3(sinH, 0, cosH),
      corner(0, midY, halfL),
      body,
    );
    addFace(
      4,
      [
        corner(halfW, bottomY, -halfL),
        corner(-halfW, bottomY, -halfL),
        corner(-halfW, topY, -halfL),
        corner(halfW, topY, -halfL),
      ],
      Vec3(-sinH, 0, -cosH),
      corner(0, midY, -halfL),
      body,
    );
    faces.sort((a, b) => b.depth.compareTo(a.depth));
    for (final face in faces) {
      faceQuad(face.points, Paint()..color = face.color);
    }

    bool faceVisible(int kind) => faces.any((f) => f.kind == kind);

    // Side details (window band, windows, gold stripe, letter,
    // underframe) on whichever side faces the camera.
    for (final side in [1, -1]) {
      final kind = side > 0 ? 1 : 2;
      if (!faceVisible(kind)) continue;
      final lx = side * (halfW + 0.03);
      faceQuad(
        [
          corner(side * halfW * 0.92, 0.08, -halfL),
          corner(side * halfW * 0.92, 0.08, halfL),
          corner(side * halfW * 0.92, bottomY, halfL),
          corner(side * halfW * 0.92, bottomY, -halfL),
        ],
        Paint()..color = _underColor,
      );
      faceQuad(
        [
          corner(lx, 2.55, -halfL + 0.8),
          corner(lx, 2.55, halfL - 0.8),
          corner(lx, 3.45, halfL - 0.8),
          corner(lx, 3.45, -halfL + 0.8),
        ],
        Paint()
          ..color = isNight ? const Color(0xFF2A2118) : const Color(0xFFF3EAD2),
      );
      final windowPaint = Paint()..color = _windowColor;
      for (var k = 0; k < 6; k++) {
        final lz0 = -halfL + length * (0.08 + k * 0.155);
        final lz1 = lz0 + length * 0.10;
        faceQuad(
          [
            corner(lx, 2.67, lz0),
            corner(lx, 2.67, lz1),
            corner(lx, 3.33, lz1),
            corner(lx, 3.33, lz0),
          ],
          windowPaint,
        );
      }
      final stripeA = view.project(
        corner(lx, 2.3, -halfL + 0.5),
        width: size.width,
        height: size.height,
        focal: focal,
      );
      final stripeB = view.project(
        corner(lx, 2.3, halfL - 0.5),
        width: size.width,
        height: size.height,
        focal: focal,
      );
      if (stripeA != null && stripeB != null) {
        canvas.drawLine(
          Offset(stripeA.x, stripeA.y),
          Offset(stripeB.x, stripeB.y),
          Paint()
            ..color = _gold
            ..strokeWidth = math.max(1.2, 0.16 * ppm),
        );
      }
      if (unit.letter != null && depthC < 260) {
        final letterP = view.project(
          corner(side * (halfW + 0.05), 1.55, 0),
          width: size.width,
          height: size.height,
          focal: focal,
        );
        if (letterP != null) {
          _drawText(
            canvas,
            unit.letter!,
            Offset(letterP.x, letterP.y),
            (bounds.height * 0.30).clamp(6.0, 24.0),
            Colors.white,
            bold: true,
          );
        }
      }
    }

    // Roof details: AC pod on coaches; exhaust + puffs on the
    // locomotive while accelerating (as in the chase view).
    if (faceVisible(0)) {
      if (!isLoco) {
        faceQuad(
          [
            corner(-halfW * 0.5, topY + 0.22, -halfL * 0.65),
            corner(halfW * 0.5, topY + 0.22, -halfL * 0.65),
            corner(halfW * 0.5, topY + 0.22, halfL * 0.65),
            corner(-halfW * 0.5, topY + 0.22, halfL * 0.65),
          ],
          Paint()..color = _shade(_roofColor, 0.88),
        );
      } else {
        final stackP = view.project(
          corner(0, topY + 0.25, halfL * 0.55),
          width: size.width,
          height: size.height,
          focal: focal,
        );
        if (stackP != null) {
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset(stackP.x, stackP.y),
              width: 0.7 * ppm,
              height: 0.5 * ppm,
            ),
            Paint()..color = _underColor,
          );
          if (scene.motion.targetSpeedKmh > scene.speedKmh + 3) {
            for (var k = 0; k < 4; k++) {
              final phase = (scene.elapsed * 1.4 + k * 0.25) % 1.0;
              canvas.drawCircle(
                Offset(
                  stackP.x - phase * 2.2 * ppm,
                  stackP.y - (0.4 + phase * 2.4) * ppm,
                ),
                (0.5 + phase * 1.1) * ppm,
                Paint()
                  ..color = (isNight ? Colors.white24 : Colors.black26)
                      .withOpacity(0.35 * (1 - phase)),
              );
            }
          }
        }
      }
    }

    // Front face: locomotive headlight; coach end window.
    if (faceVisible(3)) {
      if (isLoco) {
        final lightP = view.project(
          corner(0, 2.2, halfL + 0.05),
          width: size.width,
          height: size.height,
          focal: focal,
        );
        if (lightP != null) {
          if (isNight) {
            canvas.drawCircle(
              Offset(lightP.x, lightP.y),
              0.8 * ppm,
              Paint()..color = const Color(0xFFFFE9A8).withOpacity(0.30),
            );
          }
          canvas.drawCircle(
            Offset(lightP.x, lightP.y),
            math.max(1.5, 0.24 * ppm),
            Paint()..color = const Color(0xFFFFF3C4),
          );
        }
      } else {
        faceQuad(
          [
            corner(-halfW * 0.55, 2.6, halfL + 0.03),
            corner(halfW * 0.55, 2.6, halfL + 0.03),
            corner(halfW * 0.55, 3.4, halfL + 0.03),
            corner(-halfW * 0.55, 3.4, halfL + 0.03),
          ],
          Paint()..color = _windowColor,
        );
      }
    }

    // Rear face: window, gold stripe, letter, tail lights
    // (mirrors the chase view's rear treatment).
    if (faceVisible(4)) {
      faceQuad(
        [
          corner(-halfW * 0.55, 2.7, -halfL - 0.03),
          corner(halfW * 0.55, 2.7, -halfL - 0.03),
          corner(halfW * 0.55, 3.55, -halfL - 0.03),
          corner(-halfW * 0.55, 3.55, -halfL - 0.03),
        ],
        Paint()..color = _windowColor,
      );
      final stripeA = view.project(
        corner(-halfW, 2.3, -halfL - 0.03),
        width: size.width,
        height: size.height,
        focal: focal,
      );
      final stripeB = view.project(
        corner(halfW, 2.3, -halfL - 0.03),
        width: size.width,
        height: size.height,
        focal: focal,
      );
      if (stripeA != null && stripeB != null) {
        canvas.drawLine(
          Offset(stripeA.x, stripeA.y),
          Offset(stripeB.x, stripeB.y),
          Paint()
            ..color = _gold
            ..strokeWidth = math.max(1.2, 0.16 * ppm),
        );
      }
      if (unit.letter != null && depthC < 260) {
        final letterP = view.project(
          corner(0, 1.55, -halfL - 0.05),
          width: size.width,
          height: size.height,
          focal: focal,
        );
        if (letterP != null) {
          _drawText(
            canvas,
            unit.letter!,
            Offset(letterP.x, letterP.y),
            (bounds.height * 0.30).clamp(6.0, 24.0),
            Colors.white,
            bold: true,
          );
        }
      }
      for (final s in [-1, 1]) {
        final lightP = view.project(
          corner(s * halfW * 0.72, 0.95, -halfL - 0.05),
          width: size.width,
          height: size.height,
          focal: focal,
        );
        if (lightP == null) continue;
        if (isNight) {
          canvas.drawCircle(
            Offset(lightP.x, lightP.y),
            0.55 * ppm,
            Paint()..color = const Color(0xFFE5484D).withOpacity(0.30),
          );
        }
        canvas.drawCircle(
          Offset(lightP.x, lightP.y),
          math.max(1.2, 0.22 * ppm),
          Paint()..color = const Color(0xFFE5484D),
        );
      }
    }

    // Selection highlight + tap rect (projected corner bounds).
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

  @override
  bool shouldRepaint(covariant _RideScenePainter oldDelegate) =>
      oldDelegate.trainColor != trainColor ||
      oldDelegate.isNight != isNight ||
      oldDelegate.camera != camera ||
      oldDelegate.selectedCoach != selectedCoach ||
      oldDelegate.formation != formation ||
      oldDelegate.language != language ||
      oldDelegate.locoSprite != locoSprite ||
      oldDelegate.coachSprite != coachSprite;
}

/// The stylised train for the satellite background: locomotive +
/// lettered coaches in profile, selected coach highlighted gold.
class _TrainOnlyPainter extends CustomPainter {
  _TrainOnlyPainter({
    required this.formation,
    required this.trainColor,
    required this.isNight,
    required this.selectedCoach,
    this.locoSprite,
    this.coachSprite,
  });

  final List<CoachUnit> formation;
  final Color trainColor;
  final bool isNight;
  final int? selectedCoach;
  final ui.Image? locoSprite;
  final ui.Image? coachSprite;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final count = formation.length;
    final vehicleW = (w - 8) / count;
    final bodyH = 30.0;
    final bodyTop = h / 2 - bodyH / 2 - 4;
    final bodyBottom = bodyTop + bodyH;

    // Marker clarity (v2.6.0): white halo + strong shadow so
    // the train reads instantly on satellite imagery, plus a
    // direction arrow at the locomotive front.
    final haloRect = Rect.fromLTRB(2, bodyTop - 7, w - 2, bodyBottom + 5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(haloRect, const Radius.circular(9)),
      Paint()
        ..color = Colors.black.withOpacity(0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(haloRect, const Radius.circular(9)),
      Paint()
        ..color = Colors.white.withOpacity(0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    final arrow = Path()
      ..moveTo(w - 2, h / 2 - 4)
      ..lineTo(w + 12, h / 2 - 4 + 4)
      ..lineTo(w - 2, h / 2 + 6)
      ..close();
    canvas.drawPath(arrow, Paint()..color = Colors.white);
    canvas.drawPath(
      arrow,
      Paint()
        ..color = const Color(0xFF1B4332)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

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
      // Ground shadow + 3D extrusion (v2.1.0).
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset((rearX + frontX) / 2 + 3, bodyBottom + 7),
          width: vehicleW * 0.95,
          height: 6,
        ),
        Paint()..color = Colors.black.withOpacity(0.30),
      );
      // Realistic sprite (v2.13.2): BR loco / LHB coach photo-art
      // replaces the vector body when decoded.
      final sprite = isLoco ? locoSprite : coachSprite;
      if (sprite != null) {
        final dst = Rect.fromLTRB(
          rearX - 1,
          bodyTop - 9,
          frontX + 1,
          bodyBottom + 6,
        );
        canvas.drawImageRect(
          sprite,
          Rect.fromLTWH(
            0,
            0,
            sprite.width.toDouble(),
            sprite.height.toDouble(),
          ),
          dst,
          Paint()..filterQuality = FilterQuality.medium,
        );
        if (selected) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(dst, const Radius.circular(4)),
            Paint()
              ..color = _gold
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
        }
        if (unit.letter != null) {
          final tp = TextPainter(
            text: TextSpan(
              text: unit.letter,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                shadows: [Shadow(color: Colors.black87, blurRadius: 3)],
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(
            canvas,
            Offset((rearX + frontX) / 2 - tp.width / 2, bodyTop + 10),
          );
        }
        continue;
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(rearX + 4, bodyTop - 4, frontX + 4, bodyBottom - 4),
          const Radius.circular(3),
        ),
        Paint()..color = _shade(body, 0.7),
      );
      final roofPlane = Path()
        ..moveTo(rearX + 1, bodyTop)
        ..lineTo(frontX - 1, bodyTop)
        ..lineTo(frontX + 3, bodyTop - 4)
        ..lineTo(rearX + 5, bodyTop - 4)
        ..close();
      canvas.drawPath(
        roofPlane,
        Paint()
          ..color = isNight ? const Color(0xFF39465A) : const Color(0xFFD7DEE6),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(rearX, bodyTop, frontX, bodyBottom),
          const Radius.circular(3),
        ),
        Paint()..color = body,
      );
      // Realistic shading + window divisions (v2.2.0).
      final bodyRect = Rect.fromLTRB(rearX, bodyTop, frontX, bodyBottom);
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(bodyRect, const Radius.circular(3)),
      );
      canvas.drawRect(
        bodyRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withOpacity(isNight ? 0.05 : 0.18),
              Colors.transparent,
              Colors.black.withOpacity(0.28),
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(bodyRect),
      );
      canvas.restore();
      canvas.drawRect(
        Rect.fromLTRB(rearX + 1.5, bodyTop + 5, frontX - 1.5, bodyTop + 13),
        Paint()..color = isNight ? const Color(0xFFFFD98A) : Colors.white70,
      );
      // Window mullions.
      final mullionPaint = Paint()
        ..color = _shade(body, 0.75)
        ..strokeWidth = 1;
      for (var mIdx = 1; mIdx < 4; mIdx++) {
        final mx = rearX + vehicleW * mIdx / 4;
        canvas.drawLine(
          Offset(mx, bodyTop + 5),
          Offset(mx, bodyTop + 13),
          mullionPaint,
        );
      }
      // Coupler to the vehicle behind.
      if (i < count - 1) {
        canvas.drawLine(
          Offset(rearX, bodyBottom - 4),
          Offset(rearX - 2, bodyBottom - 4),
          Paint()
            ..color = Colors.black87
            ..strokeWidth = 1.6,
        );
      }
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
      oldDelegate.formation != formation ||
      oldDelegate.locoSprite != locoSprite ||
      oldDelegate.coachSprite != coachSprite;
}
