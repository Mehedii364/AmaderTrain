import 'dart:math' as math;

import '../models/journey.dart';
import '../models/train.dart';

/// Continuous ride-motion model for the 3D ride scene.
///
/// Pure logic (no Flutter imports, unit-tested). It turns the
/// timetable into a smooth, physically-plausible train motion:
///
/// * Between a departure and the next arrival the train accelerates
///   away from the station, cruises, then brakes into the next stop
///   (an eased segment profile — position is a smootherstep of
///   segment time, speed is its derivative).
/// * During a scheduled dwell the train stands at the platform
///   (speed 0).
/// * When a live delay estimate exists, the timetable clock is
///   shifted by that delay, so the scene follows the delayed train.
///
/// Honesty: positions come from the timetable (plus the live delay
/// shift when a passenger report exists) — the scene is a schematic
/// ride, never a claim of the train's real geographic position. The
/// visual speed is derived from segment distance/time when the
/// timetable carries distances; otherwise a nominal cruise speed is
/// used for scenery flow only and is never displayed as data (the
/// ride screen's speed readout keeps showing the live GPS speed or
/// "—", exactly as before).

enum RidePhase {
  /// Before the first departure.
  notStarted,

  /// Standing at a station during its scheduled dwell.
  dwelling,

  /// Moving between two stops.
  running,

  /// Arrived at the final stop.
  finished,
}

/// Snapshot of the train's continuous motion at one moment.
class RideMotion {
  const RideMotion({
    required this.phase,
    required this.routeFraction,
    required this.targetSpeedKmh,
    this.fromStopIndex,
    this.nextStopIndex,
    this.atStationIndex,
    this.distanceToNextKm,
  });

  final RidePhase phase;

  /// Continuous 0..1 position along the whole route.
  final double routeFraction;

  /// Speed the scene should ease toward, km/h. 0 while dwelling.
  final double targetSpeedKmh;

  /// Stop the train last departed (running phase only).
  final int? fromStopIndex;

  /// Next stop ahead, or null when finished.
  final int? nextStopIndex;

  /// Stop the train is standing at (dwelling phase only).
  final int? atStationIndex;

  /// Remaining km to the next stop when timetable distances are
  /// known; null otherwise (never invented).
  final double? distanceToNextKm;
}

/// Nominal cruise speed (km/h) used for scenery flow when the
/// timetable has no distances for a segment. Visual only.
const double nominalCruiseKmh = 62;

/// Route fraction (0..1) of each stop: distance-based when every
/// stop carries a distance, otherwise evenly spaced by stop index.
/// Always monotonic non-decreasing, first 0, last 1.
List<double> stopRouteFractions(List<TrainStop> stops) {
  if (stops.isEmpty) return const [];
  if (stops.length == 1) return const [0];
  final total = stops.last.distanceKm;
  final allHaveDistance =
      total != null && total > 0 && stops.every((s) => s.distanceKm != null);
  if (allHaveDistance) {
    return stops
        .map((s) => (s.distanceKm! / total).clamp(0.0, 1.0))
        .toList();
  }
  return List.generate(stops.length, (i) => i / (stops.length - 1));
}

/// Smootherstep easing: 0 at t=0, 1 at t=1, zero slope at both ends
/// (gentle departure, gentle arrival).
double smootherStep(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * x * (x * (x * 6 - 15) + 10);
}

/// Derivative of [smootherStep] — the speed profile factor: 0 at the
/// platform, peaking at 1.875 mid-segment, back to 0 on arrival.
double smootherStepDerivative(double t) {
  final x = t.clamp(0.0, 1.0);
  return 30 * x * x * (1 - x) * (1 - x);
}

/// Computes the continuous motion snapshot for [now].
///
/// [liveDelayMinutes] (from a passenger live report, via
/// JourneyProgress) shifts the timetable clock so a delayed train
/// rides behind its schedule; null keeps pure timetable motion.
RideMotion computeRideMotion({
  required List<TrainStop> stops,
  required DateTime journeyDate,
  required DateTime now,
  int? liveDelayMinutes,
}) {
  if (stops.isEmpty) {
    return const RideMotion(
      phase: RidePhase.notStarted,
      routeFraction: 0,
      targetSpeedKmh: 0,
    );
  }
  final fractions = stopRouteFractions(stops);
  final effectiveNow =
      liveDelayMinutes == null ? now : now.subtract(Duration(minutes: liveDelayMinutes));

  DateTime? arrivalOf(int i) => stopDateTime(stops[i], journeyDate);
  DateTime? departureOf(int i) =>
      stopDateTime(stops[i], journeyDate, useArrival: false);

  final firstDeparture = departureOf(0) ?? arrivalOf(0);
  if (firstDeparture != null && effectiveNow.isBefore(firstDeparture)) {
    return RideMotion(
      phase: RidePhase.notStarted,
      routeFraction: 0,
      targetSpeedKmh: 0,
      nextStopIndex: 0,
      atStationIndex: 0,
    );
  }

  for (var i = 0; i < stops.length; i++) {
    final arrival = arrivalOf(i);
    final departure = departureOf(i);
    final isLast = i == stops.length - 1;

    // Dwelling at stop i (arrival reached, departure not yet).
    if (!isLast &&
        arrival != null &&
        departure != null &&
        !effectiveNow.isBefore(arrival) &&
        effectiveNow.isBefore(departure)) {
      return RideMotion(
        phase: RidePhase.dwelling,
        routeFraction: fractions[i],
        targetSpeedKmh: 0,
        atStationIndex: i,
        nextStopIndex: i + 1,
        distanceToNextKm: _segmentDistanceKm(stops, i),
      );
    }

    // Running from stop i to stop i+1.
    if (!isLast) {
      final nextArrival = arrivalOf(i + 1);
      if (departure != null &&
          nextArrival != null &&
          !effectiveNow.isBefore(departure) &&
          effectiveNow.isBefore(nextArrival)) {
        final segmentSeconds =
            nextArrival.difference(departure).inSeconds.toDouble();
        final elapsedSeconds =
            effectiveNow.difference(departure).inSeconds.toDouble();
        final t = segmentSeconds <= 0
            ? 1.0
            : (elapsedSeconds / segmentSeconds).clamp(0.0, 1.0);
        final eased = smootherStep(t);
        final fraction =
            fractions[i] + (fractions[i + 1] - fractions[i]) * eased;
        final segmentKm = _segmentDistanceKm(stops, i);
        final avgKmh = (segmentKm != null && segmentSeconds > 0)
            ? segmentKm / (segmentSeconds / 3600)
            : nominalCruiseKmh;
        final speed = avgKmh * smootherStepDerivative(t);
        final remainingKm = segmentKm == null
            ? null
            : segmentKm * (1 - eased);
        return RideMotion(
          phase: RidePhase.running,
          routeFraction: fraction.clamp(0.0, 1.0),
          targetSpeedKmh: speed,
          fromStopIndex: i,
          nextStopIndex: i + 1,
          distanceToNextKm: remainingKm,
        );
      }
    }
  }

  // Past the final arrival (or no usable times): journey finished.
  return RideMotion(
    phase: RidePhase.finished,
    routeFraction: 1,
    targetSpeedKmh: 0,
    atStationIndex: stops.length - 1,
  );
}

double? _segmentDistanceKm(List<TrainStop> stops, int fromIndex) {
  if (fromIndex < 0 || fromIndex + 1 >= stops.length) return null;
  final from = stops[fromIndex].distanceKm;
  final to = stops[fromIndex + 1].distanceKm;
  if (from == null || to == null || to < from) return null;
  return to - from;
}

/// Eases a displayed speed toward a target with realistic limits:
/// gentle acceleration, firmer braking — like a real train.
class SpeedSmoother {
  SpeedSmoother({this.accelKmhPerSec = 5.5, this.brakeKmhPerSec = 9.0});

  final double accelKmhPerSec;
  final double brakeKmhPerSec;

  double _speedKmh = 0;
  double get speedKmh => _speedKmh;

  /// Advances by [dtSeconds] toward [targetKmh]; returns the new speed.
  double advance(double dtSeconds, double targetKmh) {
    if (dtSeconds <= 0) return _speedKmh;
    final target = targetKmh.clamp(0.0, 160.0);
    if (target > _speedKmh) {
      _speedKmh = math.min(target, _speedKmh + accelKmhPerSec * dtSeconds);
    } else {
      _speedKmh = math.max(target, _speedKmh - brakeKmhPerSec * dtSeconds);
    }
    return _speedKmh;
  }

  void reset([double speedKmh = 0]) => _speedKmh = speedKmh;
}

/// Lateral offset (metres) of the track centre at [distanceMeters]
/// along the route — gentle deterministic curves so coaches
/// articulate naturally. Bounded to roughly ±20 m.
double trackLateralAt(double distanceMeters) {
  return 14 * math.sin(distanceMeters / 420) +
      6 * math.sin(distanceMeters / 173 + 1.7);
}

/// Track heading (radians, relative to straight-ahead) at
/// [distanceMeters], from the lateral curve's derivative.
double trackHeadingAt(double distanceMeters) {
  const step = 4.0;
  final slope = (trackLateralAt(distanceMeters + step) -
          trackLateralAt(distanceMeters - step)) /
      (2 * step);
  return math.atan(slope);
}

/// World position of one vehicle in the formation: [distanceMeters]
/// is measured along the track from the route start to the vehicle
/// centre; [lateralMeters] is the track offset there; [heading] is
/// the track direction there. Sampling each coach at its own
/// distance is what makes the train bend through curves.
class VehiclePose {
  const VehiclePose({
    required this.distanceMeters,
    required this.lateralMeters,
    required this.heading,
  });

  final double distanceMeters;
  final double lateralMeters;
  final double heading;
}

/// Pose of the vehicle [vehicleIndex] places behind the locomotive
/// front (0 = locomotive), given the locomotive-front distance
/// [headDistanceMeters] and a uniform vehicle length.
VehiclePose vehiclePose({
  required double headDistanceMeters,
  required int vehicleIndex,
  double vehicleLengthMeters = 24,
}) {
  final centre =
      headDistanceMeters - vehicleIndex * vehicleLengthMeters - vehicleLengthMeters / 2;
  return VehiclePose(
    distanceMeters: centre,
    lateralMeters: trackLateralAt(centre),
    heading: trackHeadingAt(centre),
  );
}

/// Total scene route length in metres: real distance when the
/// timetable carries it, otherwise a nominal 8 km per segment
/// (visual spacing only).
double sceneRouteLengthMeters(List<TrainStop> stops) {
  final totalKm = stops.isEmpty ? null : stops.last.distanceKm;
  if (totalKm != null && totalKm > 0) return totalKm * 1000;
  return math.max(1, stops.length - 1) * 8000.0;
}

// ---------------------------------------------------------------------------
// Orbit camera (v2.0.9) — pure math for the interactive 3D upgrade.
//
// World axes for the orbit scene: +Z is the direction of travel
// (toward the locomotive front), +X is the train's right, +Y is up.
// The camera orbits a focus point on the track centre at
// [orbitTargetHeightMeters]. Yaw 0 puts the camera behind the train
// (chase-like), yaw +pi/2 on the train's right side (side-like),
// yaw pi in front of the locomotive. Pitch is the elevation angle
// above the ground plane. All functions here are pure and
// unit-testable without Flutter.
// ---------------------------------------------------------------------------

/// Lowest orbit pitch (radians): just above track level.
const double orbitMinPitch = 0.06;

/// Highest orbit pitch (radians): a high three-quarter view that
/// still keeps the train readable (about 66 degrees).
const double orbitMaxPitch = 1.15;

/// Closest orbit distance in metres. Stays well outside the train
/// (half-diagonal of one coach is about 13 m), so projected coach
/// corners never cross the near plane while focused.
const double orbitMinDistance = 45;

/// Farthest orbit distance in metres: the whole typical rake fits.
const double orbitMaxDistance = 240;

/// Height of the orbit look-at point above the rail, metres
/// (roughly coach mid-height).
const double orbitTargetHeightMeters = 2.0;

/// Default orbit framing: rear three-quarter view.
const double orbitDefaultYaw = 0.65;
const double orbitDefaultPitch = 0.42;
const double orbitDefaultDistance = 150;

/// Clamps an orbit pitch to the supported range.
double clampOrbitPitch(double pitch) =>
    pitch.clamp(orbitMinPitch, orbitMaxPitch);

/// Clamps an orbit distance to the supported range.
double clampOrbitDistance(double distance) =>
    distance.clamp(orbitMinDistance, orbitMaxDistance);

/// Normalizes [angle] to the range (-pi, pi].
double normalizeAngle(double angle) {
  var a = angle % (2 * math.pi);
  if (a > math.pi) a -= 2 * math.pi;
  if (a <= -math.pi) a += 2 * math.pi;
  return a;
}

/// Shortest signed delta from [current] to [target], in (-pi, pi].
/// Easing along this delta takes the short way around the circle.
double angleDelta(double current, double target) =>
    normalizeAngle(target - current);

/// Exponential ease of [current] toward [target]. [rate] is the
/// per-second approach rate (higher = snappier). Frame-rate
/// independent for small dt, matching the side-pan easing pattern.
double easeValue(double current, double target, double dtSeconds, double rate) {
  if (dtSeconds <= 0) return current;
  final t = math.min(1.0, dtSeconds * rate);
  return current + (target - current) * t;
}

/// Wrap-aware exponential ease for angles: always rotates the short
/// way, so orbiting across the +/-pi seam never spins the long way.
double easeAngle(double current, double target, double dtSeconds, double rate) {
  if (dtSeconds <= 0) return current;
  final t = math.min(1.0, dtSeconds * rate);
  return normalizeAngle(current + angleDelta(current, target) * t);
}

/// One orbit camera framing (yaw/pitch/distance). Preset cameras
/// map to keyframes so preset <-> orbit transitions can tween
/// instead of jumping.
class OrbitKeyframe {
  const OrbitKeyframe({
    required this.yaw,
    required this.pitch,
    required this.distance,
  });

  final double yaw;
  final double pitch;
  final double distance;
}

/// Orbit framing matching the chase preset: just behind the rear
/// coach, train receding ahead — the chase painter sits about
/// 30 m behind the train end, so with the focus on the rear
/// coach a 60 m orbit distance frames the same view.
const OrbitKeyframe orbitChaseKeyframe =
    OrbitKeyframe(yaw: 0, pitch: 0.22, distance: 60);

/// Orbit framing matching the side preset (right-side profile,
/// near level, about 100 m of train across the frame).
const OrbitKeyframe orbitSideKeyframe =
    OrbitKeyframe(yaw: math.pi / 2, pitch: 0.10, distance: 105);

/// Orbit framing in front of the locomotive. Used when leaving the
/// driver preset for orbit, so the camera sweeps around from the
/// front instead of teleporting behind the train.
const OrbitKeyframe orbitFrontKeyframe =
    OrbitKeyframe(yaw: math.pi, pitch: 0.12, distance: 60);

/// Default orbit framing (rear three-quarter). The reset-view
/// action tweens back to this.
const OrbitKeyframe orbitDefaultKeyframe = OrbitKeyframe(
  yaw: orbitDefaultYaw,
  pitch: orbitDefaultPitch,
  distance: orbitDefaultDistance,
);

/// Minimal immutable 3D vector for the orbit projection. Pure Dart
/// (no Flutter Offset), so the math stays unit-testable.
class Vec3 {
  const Vec3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  Vec3 operator -(Vec3 other) => Vec3(x - other.x, y - other.y, z - other.z);

  double dot(Vec3 other) => x * other.x + y * other.y + z * other.z;

  Vec3 cross(Vec3 other) => Vec3(
        y * other.z - z * other.y,
        z * other.x - x * other.z,
        x * other.y - y * other.x,
      );

  double get length => math.sqrt(dot(this));

  /// Unit vector in the same direction; returns this vector
  /// unchanged for a zero-length input (callers avoid that case).
  Vec3 get normalized {
    final len = length;
    if (len <= 0) return this;
    return Vec3(x / len, y / len, z / len);
  }
}

/// Camera eye position for an orbit framing around the origin focus
/// (track centre at ground level). The look-at target is
/// (0, [orbitTargetHeightMeters], 0).
Vec3 orbitEyePosition({
  required double yaw,
  required double pitch,
  required double distance,
}) {
  final cp = math.cos(pitch);
  return Vec3(
    math.sin(yaw) * cp * distance,
    orbitTargetHeightMeters + math.sin(pitch) * distance,
    -math.cos(yaw) * cp * distance,
  );
}

/// A projected orbit point: screen position in pixels plus the
/// view depth (metres along the camera forward axis) used for
/// painter's-algorithm sorting and size scaling.
class OrbitProjection {
  const OrbitProjection({required this.x, required this.y, required this.depth});

  final double x;
  final double y;
  final double depth;
}

/// Pinhole view for the orbit camera: an eye position plus an
/// orthonormal right/up/forward basis looking at a target.
class OrbitView {
  const OrbitView({
    required this.eye,
    required this.right,
    required this.up,
    required this.forward,
  });

  final Vec3 eye;
  final Vec3 right;
  final Vec3 up;
  final Vec3 forward;

  /// Builds a view from [eye] looking at [target] with world up
  /// +Y. Pitch is clamped below the vertical by the orbit limits,
  /// so the basis never degenerates.
  factory OrbitView.lookAt(Vec3 eye, Vec3 target) {
    final forward = (target - eye).normalized;
    final right = const Vec3(0, 1, 0).cross(forward).normalized;
    final up = forward.cross(right);
    return OrbitView(eye: eye, right: right, up: up, forward: forward);
  }

  /// View depth of [point] in metres (positive in front of the
  /// camera). Used for sorting and scale even when the point is
  /// off-screen.
  double depthOf(Vec3 point) => (point - eye).dot(forward);

  /// Projects [point] to screen pixels for a viewport of
  /// [width] x [height] with focal length [focal] pixels.
  /// Returns null when the point is at or behind the near plane
  /// (depth <= 1 m); callers skip such geometry instead of drawing
  /// inverted shapes.
  OrbitProjection? project(
    Vec3 point, {
    required double width,
    required double height,
    required double focal,
  }) {
    final v = point - eye;
    final depth = v.dot(forward);
    if (depth <= 1.0) return null;
    return OrbitProjection(
      x: width / 2 + v.dot(right) / depth * focal,
      y: height / 2 - v.dot(up) / depth * focal,
      depth: depth,
    );
  }
}

/// Focal length in pixels for the orbit view: a vertical field of
/// view of about 51 degrees, close to the chase camera's feel.
double orbitFocal(double height) => height * 1.05;

/// Screen Y of the horizon for an orbit [pitch]: pitching the
/// camera down (higher pitch) raises the horizon toward the top of
/// the scene. Clamped so sky and ground always remain visible.
double orbitHorizonY({
  required double pitch,
  required double height,
  required double focal,
}) {
  final y = height / 2 - math.tan(pitch) * focal * 0.5;
  return y.clamp(height * 0.02, height * 0.60);
}

/// Distance in metres from the locomotive front to the centre of
/// vehicle [vehicleIndex] (0 = locomotive), on the uniform vehicle
/// grid the scene already uses. The orbit focus is expressed in
/// this measure, so selecting a coach centres the orbit on it.
double vehicleCentreBehindFrontMeters(
  int vehicleIndex, {
  double vehicleLengthMeters = 24,
}) =>
    vehicleIndex * vehicleLengthMeters + vehicleLengthMeters / 2;

/// Total train length in metres on the uniform vehicle grid.
double trainLengthMeters(
  int vehicleCount, {
  double vehicleLengthMeters = 24,
}) =>
    vehicleCount * vehicleLengthMeters;

/// Orbit focus (metres behind the locomotive front) that centres
/// vehicle [vehicleIndex], clamped to the train's extent.
double orbitFocusForVehicle(
  int vehicleIndex,
  int vehicleCount, {
  double vehicleLengthMeters = 24,
}) {
  final total = trainLengthMeters(
    vehicleCount,
    vehicleLengthMeters: vehicleLengthMeters,
  );
  return vehicleCentreBehindFrontMeters(
    vehicleIndex,
    vehicleLengthMeters: vehicleLengthMeters,
  ).clamp(0.0, total);
}
