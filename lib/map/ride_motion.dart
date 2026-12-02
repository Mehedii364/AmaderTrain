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
