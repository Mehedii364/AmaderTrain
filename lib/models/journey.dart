import 'dart:math' as math;

import 'live_report.dart';
import 'train.dart';

/// Parses a "HH:mm:ss" (or "HH:mm") timetable string into a [Duration]
/// since midnight. Returns null when the value is missing or malformed.
Duration? parseTimetableTime(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parts = raw.split(':');
  if (parts.length < 2) return null;
  final hours = int.tryParse(parts[0]);
  final minutes = int.tryParse(parts[1]);
  final seconds = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
  if (hours == null || minutes == null) return null;
  return Duration(hours: hours, minutes: minutes, seconds: seconds);
}

/// Absolute scheduled time of a stop on the journey date.
DateTime? stopDateTime(TrainStop stop, DateTime journeyDate,
    {bool useArrival = true}) {
  final raw = useArrival ? stop.arrivalTime : stop.departureTime;
  final parsed = parseTimetableTime(raw) ??
      parseTimetableTime(
          useArrival ? stop.departureTime : stop.arrivalTime);
  if (parsed == null) return null;
  final base = DateTime(
    journeyDate.year,
    journeyDate.month,
    journeyDate.day,
  );
  return base.add(parsed).add(Duration(days: stop.dayOffset));
}

/// Pure journey-progress computation (no Flutter imports, unit-tested).
///
/// Everything is labelled clearly: timetable-based values are "scheduled";
/// anything derived from a user-reported live position is an "estimate"
/// and is null when no live data exists. Delay is never invented — it is
/// only computed when a live report lets us compare an expected arrival
/// against the scheduled arrival.
class JourneyProgress {
  const JourneyProgress({
    required this.stops,
    required this.now,
    this.lastPassedIndex,
    this.nextStopIndex,
    required this.progressFraction,
    this.distanceCoveredKm,
    this.totalDistanceKm,
    this.delayMinutes,
    this.expectedArrivalNextStop,
    this.hasLiveData = false,
  });

  /// All stops of the train, in order.
  final List<TrainStop> stops;

  /// The moment this progress was computed.
  final DateTime now;

  /// Index of the last stop the train has passed (departed), or null
  /// when the journey has not started yet.
  final int? lastPassedIndex;

  /// Index of the next stop, or null when the journey is finished.
  final int? nextStopIndex;

  /// 0.0 (not started) .. 1.0 (arrived at the final stop).
  final double progressFraction;

  /// Distance covered so far in km, when stop distances are known.
  final double? distanceCoveredKm;

  /// Total route distance in km, when stop distances are known.
  final double? totalDistanceKm;

  /// Estimated delay in minutes at the next stop, or null when it cannot
  /// be computed (no live data). Positive = late, negative = early.
  final int? delayMinutes;

  /// Expected arrival at the next stop from the live report, or null
  /// when there is no live data.
  final DateTime? expectedArrivalNextStop;

  /// True when a live user report contributed to this progress.
  final bool hasLiveData;

  TrainStop? get lastPassedStop =>
      lastPassedIndex == null ? null : stops[lastPassedIndex!];

  TrainStop? get nextStop =>
      nextStopIndex == null ? null : stops[nextStopIndex!];

  bool get isFinished => nextStopIndex == null && stops.isNotEmpty;

  bool get isNotStarted => lastPassedIndex == null;

  static JourneyProgress compute({
    required List<TrainStop> stops,
    required DateTime journeyDate,
    required DateTime now,
    LivePosition? live,
  }) {
    if (stops.isEmpty) {
      return JourneyProgress(
        stops: stops,
        now: now,
        progressFraction: 0,
      );
    }

    int? lastPassed;
    int? next;
    for (var i = 0; i < stops.length; i++) {
      final dep = stopDateTime(stops[i], journeyDate, useArrival: false);
      final arr = stopDateTime(stops[i], journeyDate, useArrival: true);
      // A stop with no verified times (সময় যাচাই বাকি, added in the
      // 2026-12-03 station merge) cannot anchor progress: skip it so
      // it never blocks the journey as a permanent "next stop".
      if (dep == null && arr == null) continue;
      // A stop is "passed" once the train has departed it (or arrived
      // at the final stop).
      final passedAt = i == stops.length - 1 ? (arr ?? dep) : dep;
      if (passedAt != null && !now.isBefore(passedAt)) {
        lastPassed = i;
      } else {
        next ??= i;
        break;
      }
    }
    // If every timed stop is passed, there is no next stop.
    if (lastPassed == stops.length - 1) next = null;

    // Progress: prefer distance, fall back to stop count.
    double fraction;
    double? covered;
    double? total;
    final lastDistance = lastPassed == null
        ? null
        : stops[lastPassed].distanceKm;
    final totalDistance = stops.last.distanceKm;
    if (lastDistance != null && totalDistance != null && totalDistance > 0) {
      covered = lastDistance;
      total = totalDistance;
      fraction = (lastDistance / totalDistance).clamp(0.0, 1.0);
    } else {
      final done = lastPassed == null ? 0 : lastPassed + 1;
      fraction = stops.isEmpty ? 0 : (done / stops.length).clamp(0.0, 1.0);
    }
    if (next == null && lastPassed != null) fraction = 1.0;

    // Live-enhanced estimates — only when a fresh live report exists.
    int? delayMinutes;
    DateTime? expectedArrival;
    var hasLive = false;
    if (live != null && live.isActiveAt(now) && next != null) {
      final nextStop = stops[next];
      final scheduledArrival = stopDateTime(nextStop, journeyDate);
      final speed = live.speedKmh;
      final reportedAt = live.reportedAt;
      if (scheduledArrival != null && speed != null && speed > 0) {
        // Remaining distance: from the last passed stop to the next stop.
        final fromKm = lastPassed == null
            ? 0.0
            : (stops[lastPassed].distanceKm ?? 0.0);
        final toKm = nextStop.distanceKm;
        if (toKm != null && toKm > fromKm && reportedAt != null) {
          final remainingKm = toKm - fromKm;
          final etaMinutes = remainingKm / speed * 60;
          expectedArrival = reportedAt
              .add(Duration(minutes: etaMinutes.round()));
          delayMinutes =
              expectedArrival.difference(scheduledArrival).inMinutes;
          hasLive = true;
        }
      }
    }

    return JourneyProgress(
      stops: stops,
      now: now,
      lastPassedIndex: lastPassed,
      nextStopIndex: next,
      progressFraction: fraction,
      distanceCoveredKm: covered,
      totalDistanceKm: total,
      delayMinutes: delayMinutes,
      expectedArrivalNextStop: expectedArrival,
      hasLiveData: hasLive,
    );
  }
}

/// One recorded delay observation (for the "recent delays" list).
/// Stored locally only; never presented as official data.
class DelayObservation {
  const DelayObservation({
    required this.trainSlug,
    required this.trainNumber,
    required this.stationSlug,
    required this.stationNameEn,
    this.stationNameBn,
    required this.delayMinutes,
    required this.observedAt,
  });

  final String trainSlug;
  final String trainNumber;
  final String stationSlug;
  final String stationNameEn;
  final String? stationNameBn;
  final int delayMinutes;

  String stationNameFor(String language) =>
      language == 'bn' && (stationNameBn?.isNotEmpty ?? false)
          ? stationNameBn!
          : stationNameEn;
  final DateTime observedAt;

  Map<String, dynamic> toJson() => {
        'train_slug': trainSlug,
        'train_number': trainNumber,
        'station_slug': stationSlug,
        'station_name_en': stationNameEn,
        'station_name_bn': stationNameBn,
        'delay_minutes': delayMinutes,
        'observed_at': observedAt.toIso8601String(),
      };

  factory DelayObservation.fromJson(Map<String, dynamic> json) =>
      DelayObservation(
        trainSlug: json['train_slug'] as String? ?? '',
        trainNumber: json['train_number'] as String? ?? '',
        stationSlug: json['station_slug'] as String? ?? '',
        stationNameEn: json['station_name_en'] as String? ?? '',
        stationNameBn: json['station_name_bn'] as String?,
        delayMinutes: (json['delay_minutes'] as num?)?.toInt() ?? 0,
        observedAt:
            DateTime.tryParse(json['observed_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// Distance (km) from the last passed stop to the next stop, or null
/// when either stop has no distance in the timetable. Never invented:
/// the bundled TT-54 data has no distance_km for most trains, so callers
/// must show "not verified" when this returns null.
double? distanceToNextKm(
  List<TrainStop> stops,
  int? lastPassedIndex,
  int? nextStopIndex,
) {
  if (nextStopIndex == null) return null;
  final nextKm = stops[nextStopIndex].distanceKm;
  if (nextKm == null) return null;
  final fromKm = lastPassedIndex == null
      ? 0.0
      : (stops[lastPassedIndex].distanceKm ?? 0.0);
  final d = nextKm - fromKm;
  return d < 0 ? null : d;
}

/// Remaining route distance (km) from the last passed stop, or null
/// when the total distance is unknown in the timetable.
double? remainingDistanceKm(JourneyProgress progress) {
  final total = progress.totalDistanceKm;
  final covered = progress.distanceCoveredKm;
  if (total == null || covered == null) return null;
  final remaining = total - covered;
  return remaining < 0 ? 0 : remaining;
}

/// Which basis a progress percentage rests on. The UI must label
/// the basis honestly: distance only when the timetable carries
/// verified stop distances, stop count otherwise.
enum ProgressBasis { distance, stops }

/// Basis of [progress]'s fraction: distance when both the covered
/// and total distances are known, stop count otherwise.
ProgressBasis progressBasis(JourneyProgress progress) =>
    progress.distanceCoveredKm != null && progress.totalDistanceKm != null
        ? ProgressBasis.distance
        : ProgressBasis.stops;

/// Whole-percent journey progress (0..100) for display.
int progressPercent(JourneyProgress progress) =>
    (progress.progressFraction * 100).round().clamp(0, 100);

/// Stops completed so far and total stops, for the stop-count
/// basis label ("3 of 12 stops done").
({int done, int total}) stopsCompleted(JourneyProgress progress) => (
      done: progress.lastPassedIndex == null
          ? 0
          : progress.lastPassedIndex! + 1,
      total: progress.stops.length,
    );

/// Timetable segment speed (km/h) between the last passed stop and
/// the next stop: verified segment distance divided by the
/// scheduled running time. This is an estimate from the timetable,
/// never a measured speed — callers label it as such.
///
/// Returns 0 while the train is dwelling at the next stop
/// (scheduled arrival passed, departure not yet), and null when the
/// speed cannot be computed: journey not started or finished, or
/// the segment has no verified distance or no scheduled times.
/// Never invents a number.
double? segmentSpeedKmh({
  required List<TrainStop> stops,
  required DateTime journeyDate,
  required JourneyProgress progress,
  required DateTime now,
}) {
  final lastIdx = progress.lastPassedIndex;
  final nextIdx = progress.nextStopIndex;
  if (lastIdx == null || nextIdx == null || nextIdx <= lastIdx) return null;
  final fromKm = stops[lastIdx].distanceKm;
  final toKm = stops[nextIdx].distanceKm;
  final depAt = stopDateTime(stops[lastIdx], journeyDate, useArrival: false);
  final arrAt = stopDateTime(stops[nextIdx], journeyDate, useArrival: true);
  if (fromKm == null || toKm == null || depAt == null || arrAt == null) {
    return null;
  }
  if (toKm <= fromKm) return null;
  // Dwelling at the next stop: arrived per timetable, not yet departed.
  final nextDepAt =
      stopDateTime(stops[nextIdx], journeyDate, useArrival: false);
  if (nextDepAt != null && !now.isBefore(arrAt) && now.isBefore(nextDepAt)) {
    return 0;
  }
  final hours = arrAt.difference(depAt).inSeconds / 3600;
  if (hours <= 0) return null;
  return (toKm - fromKm) / hours;
}

/// Estimated arrival at the next stop.
///
/// When a live report produced [JourneyProgress.expectedArrivalNextStop]
/// that live-corrected time wins; otherwise the scheduled timetable
/// arrival is returned and the caller must label it an estimate.
/// Null when there is no next stop or it has no scheduled time.
DateTime? nextStopEta({
  required List<TrainStop> stops,
  required DateTime journeyDate,
  required JourneyProgress progress,
}) {
  final nextIdx = progress.nextStopIndex;
  if (nextIdx == null) return null;
  final liveEta = progress.expectedArrivalNextStop;
  if (liveEta != null) return liveEta;
  return stopDateTime(stops[nextIdx], journeyDate, useArrival: true);
}

/// True when [nextStopEta] would return a live-corrected time
/// (from a passenger GPS report) rather than the timetable time.
bool etaIsLiveCorrected(JourneyProgress progress) =>
    progress.expectedArrivalNextStop != null;

/// Haversine distance between two points, in kilometres. Used for
/// distance-based station alerts once verified station coordinates exist.
double haversineKm(double lat1, double lng1, double lat2, double lng2) {
  const earthRadiusKm = 6371.0;
  final dLat = _toRadians(lat2 - lat1);
  final dLng = _toRadians(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_toRadians(lat1)) *
          math.cos(_toRadians(lat2)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusKm * c;
}

double _toRadians(double degrees) => degrees * math.pi / 180;

// ---- GPS route-km, delay and ETA uncertainty (Phase গ hardening) ----
//
// One km basis everywhere: the timetable's own distanceKm when
// every coordinate stop carries a strictly increasing one,
// otherwise cumulative straight-line (haversine) distance between
// consecutive coordinate stops. The passenger-GPS route
// projection (passenger_gps_logic.dart) uses the same anchors, so
// a GPS route-km and a timetable route-km are always comparable.
// Nothing here invents a distance: a stop whose route-km cannot
// be anchored stays null and every derived value that needs it
// returns null ("জানা যায়নি").

/// Route-km anchor of every stop, parallel to [stops] (null when
/// a stop's route-km cannot be known honestly).
///
/// Coordinate stops anchor the scale (timetable distanceKm when
/// complete and increasing, else cumulative haversine between
/// consecutive coordinate stops). A stop without coordinates is
/// interpolated between its bracketing anchors — by scheduled
/// time when [journeyDate] is given, else by stop position.
/// Stops outside the anchored span stay null.
List<double?> stopRouteKmAnchors(
  List<TrainStop> stops,
  DateTime? journeyDate,
) {
  final anchors = List<double?>.filled(stops.length, null);
  if (stops.isEmpty) return anchors;

  // No coordinates at all: the timetable distances alone can
  // still anchor the scale when they are complete and increasing.
  final coordIndexes = <int>[
    for (var i = 0; i < stops.length; i++)
      if (stops[i].station.hasCoordinates) i,
  ];
  if (coordIndexes.length < 2) {
    var complete = stops.length >= 2;
    for (var i = 0; i < stops.length && complete; i++) {
      final km = stops[i].distanceKm;
      if (km == null) {
        complete = false;
      } else if (i > 0 && km <= stops[i - 1].distanceKm!) {
        complete = false;
      }
    }
    if (complete) {
      for (var i = 0; i < stops.length; i++) {
        anchors[i] = stops[i].distanceKm;
      }
    }
    return anchors;
  }

  // Anchor km for coordinate stops.
  var timetableBasis = true;
  for (var k = 0; k < coordIndexes.length; k++) {
    final km = stops[coordIndexes[k]].distanceKm;
    if (km == null) {
      timetableBasis = false;
      break;
    }
    if (k > 0 && km <= stops[coordIndexes[k - 1]].distanceKm!) {
      timetableBasis = false;
      break;
    }
  }
  if (timetableBasis) {
    for (final i in coordIndexes) {
      anchors[i] = stops[i].distanceKm;
    }
  } else {
    var cumulative = 0.0;
    for (var k = 0; k < coordIndexes.length; k++) {
      final i = coordIndexes[k];
      if (k > 0) {
        final prev = stops[coordIndexes[k - 1]].station;
        final here = stops[i].station;
        cumulative += haversineKm(prev.lat!, prev.lng!, here.lat!, here.lng!);
      }
      anchors[i] = cumulative;
    }
  }

  // Interpolate coordinate-less stops between bracketing anchors.
  for (var k = 0; k + 1 < coordIndexes.length; k++) {
    final from = coordIndexes[k];
    final to = coordIndexes[k + 1];
    if (to - from <= 1) continue;
    final fromKm = anchors[from]!;
    final toKm = anchors[to]!;
    DateTime? fromTime;
    DateTime? toTime;
    if (journeyDate != null) {
      fromTime = stopDateTime(stops[from], journeyDate, useArrival: false) ??
          stopDateTime(stops[from], journeyDate);
      toTime = stopDateTime(stops[to], journeyDate) ??
          stopDateTime(stops[to], journeyDate, useArrival: false);
    }
    for (var i = from + 1; i < to; i++) {
      double fraction;
      final stopTime = journeyDate == null
          ? null
          : (stopDateTime(stops[i], journeyDate) ??
              stopDateTime(stops[i], journeyDate, useArrival: false));
      if (fromTime != null &&
          toTime != null &&
          stopTime != null &&
          toTime.isAfter(fromTime)) {
        fraction = stopTime.difference(fromTime).inSeconds /
            toTime.difference(fromTime).inSeconds;
      } else {
        fraction = (i - from) / (to - from);
      }
      anchors[i] = fromKm + (toKm - fromKm) * fraction.clamp(0.0, 1.0);
    }
  }
  return anchors;
}

/// One (time, route-km) point of the timetable curve.
typedef _CurvePoint = ({DateTime at, double km});

/// The timetable as a (time → route-km) curve: every anchored
/// stop contributes its arrival and departure at its route-km
/// (dwell time is flat). Empty when fewer than two usable points
/// or the km span is zero.
List<_CurvePoint> _timetableCurve(
  List<TrainStop> stops,
  DateTime journeyDate,
) {
  final anchors = stopRouteKmAnchors(stops, journeyDate);
  final points = <_CurvePoint>[];
  for (var i = 0; i < stops.length; i++) {
    final km = anchors[i];
    if (km == null) continue;
    final arr = stopDateTime(stops[i], journeyDate, useArrival: true);
    final dep = stopDateTime(stops[i], journeyDate, useArrival: false);
    if (arr != null) points.add((at: arr, km: km));
    if (dep != null && dep != arr) points.add((at: dep, km: km));
  }
  if (points.length < 2) return const [];
  points.sort((a, b) => a.at.compareTo(b.at));
  // Route-km never decreases along the curve.
  final curve = <_CurvePoint>[];
  var maxKm = double.negativeInfinity;
  for (final point in points) {
    final km = point.km > maxKm ? point.km : maxKm;
    maxKm = km;
    curve.add((at: point.at, km: km));
  }
  if (curve.last.km - curve.first.km <= 0) return const [];
  return curve;
}

/// Route-km the timetable says the train is at [at] (clamped to
/// the journey ends), or null when no timetable curve exists.
/// Used by train detection ("আমি কোন ট্রেনে আছি") to compare a
/// GPS route-km against the schedule.
double? scheduledRouteKmAt({
  required List<TrainStop> stops,
  required DateTime journeyDate,
  required DateTime at,
}) {
  final curve = _timetableCurve(stops, journeyDate);
  if (curve.isEmpty) return null;
  if (!at.isAfter(curve.first.at)) return curve.first.km;
  if (!at.isBefore(curve.last.at)) return curve.last.km;
  for (var i = 0; i + 1 < curve.length; i++) {
    final a = curve[i];
    final b = curve[i + 1];
    if (at.isBefore(a.at) || at.isAfter(b.at)) continue;
    final spanSeconds = b.at.difference(a.at).inSeconds;
    if (spanSeconds <= 0) return b.km;
    final fraction = at.difference(a.at).inSeconds / spanSeconds;
    return a.km + (b.km - a.km) * fraction;
  }
  return curve.last.km;
}

/// Delay in minutes implied by a GPS route-km: how long ago the
/// timetable train was where the GPS train is now. Positive =
/// late, negative = early, 0 = on time.
///
/// Returns null — delay "জানা যায়নি", never invented — when
/// [gpsRouteKm] is null (no GPS) or the timetable curve cannot
/// be built. The GPS km is clamped to the route ends, so a fix
/// a few metres past the final stop reads as "arrived", not as
/// a runaway delay.
int? delayMinutesFromGps({
  required List<TrainStop> stops,
  required DateTime journeyDate,
  required double? gpsRouteKm,
  required DateTime now,
}) {
  if (gpsRouteKm == null) return null;
  final curve = _timetableCurve(stops, journeyDate);
  if (curve.isEmpty) return null;
  final km = gpsRouteKm.clamp(curve.first.km, curve.last.km).toDouble();
  DateTime scheduledAtKm;
  if (km <= curve.first.km) {
    scheduledAtKm = curve.first.at;
  } else if (km >= curve.last.km) {
    scheduledAtKm = curve.last.at;
  } else {
    scheduledAtKm = curve.last.at;
    for (var i = 0; i + 1 < curve.length; i++) {
      final a = curve[i];
      final b = curve[i + 1];
      if (km < a.km || km > b.km) continue;
      if (b.km <= a.km) {
        scheduledAtKm = b.at;
      } else {
        final fraction = (km - a.km) / (b.km - a.km);
        final spanSeconds = b.at.difference(a.at).inSeconds;
        scheduledAtKm =
            a.at.add(Duration(seconds: (spanSeconds * fraction).round()));
      }
      break;
    }
  }
  final delay = (now.difference(scheduledAtKm).inSeconds / 60).round();
  // Still at the origin before departure is not "early".
  if (km <= curve.first.km + 0.1 && delay < 0) return 0;
  return delay;
}

/// ETA uncertainty (± minutes) to show beside an arrival
/// estimate: a route-validated GPS position earns ±3, a single
/// unvalidated passenger report ±6, and a pure timetable
/// estimate ±12. The range is part of the honesty label — an
/// ETA is never shown as exact.
int etaUncertaintyMinutes({
  required bool gpsValidated,
  required bool hasGps,
}) {
  if (!hasGps) return 12;
  return gpsValidated ? 3 : 6;
}
