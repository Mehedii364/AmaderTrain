import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../map/estimated_position.dart';
import '../map/track_geometry.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/train.dart';
import 'passenger_gps_logic.dart';

/// One train that is running right now, with everything the live
/// screens (live list, radar, home stats, train detail) need.
///
/// Honesty rules — the same as the rest of the app:
/// - [live] is set only when a passenger GPS report is active.
///   Delay, speed and expected times are null without one; they are
///   never guessed. (Delay also needs stop distances in the
///   timetable — the TT-54 data has no distance_km for most trains,
///   so delay is often unknown even with a live report. The UI must
///   say so instead of showing 0.)
/// - [position] is the live GPS point when available, otherwise the
///   timetable estimate (only between stops with VERIFIED
///   coordinates); null when neither can be computed. The radar and
///   the live list show only rows whose position is computable.
/// - [bearingDegrees] is the direction of travel between the nearest
///   stops with verified coordinates around the train; null when it
///   cannot be computed (the radar then shows a plain train icon).
class LiveTrainRow {
  const LiveTrainRow({
    required this.train,
    required this.stops,
    required this.journeyDate,
    required this.progress,
    this.live,
    this.position,
    this.bearingDegrees,
    this.gpsDelayMinutes,
    this.gpsRouteKm,
  });

  final TrainSummary train;
  final List<TrainStop> stops;
  final DateTime journeyDate;

  /// Timetable progress (always available) plus live-enhanced
  /// delay / expected arrival when [live] is set.
  final JourneyProgress progress;

  /// Active passenger GPS report, or null (estimate only).
  final LivePosition? live;

  /// Live GPS point, else timetable estimate, else null.
  final LatLng? position;

  /// Direction of travel in degrees (0 = north), or null.
  final double? bearingDegrees;

  /// Delay from the GPS route-km vs the timetable position
  /// ([delayMinutesFromGps]), or null when it cannot be
  /// computed. Preferred over the speed-extrapolated delay:
  /// it rests on where the train actually is.
  final int? gpsDelayMinutes;

  /// Route-km of the live GPS position, or null.
  final double? gpsRouteKm;

  bool get isLive => live != null;

  /// Delay in minutes, only when a live report let us compute it.
  int? get delayMinutes => gpsDelayMinutes ?? progress.delayMinutes;

  /// True only when a live report says the train is late.
  bool get isLate => (delayMinutes ?? 0) > 0;

  /// True only when a live report says the train is on time / early.
  /// Estimate-only trains are neither on time nor late — their delay
  /// is unknown.
  bool get isOnTime => live != null && (delayMinutes ?? 0) <= 0;

  double? get speedKmh => live?.speedKmh;

  double get progressFraction => progress.progressFraction;

  TrainStop? get nextStop => progress.nextStop;

  TrainStop? get lastPassedStop => progress.lastPassedStop;

  /// Scheduled arrival at the next stop (timetable).
  DateTime? get nextStopScheduled => nextStop == null
      ? null
      : stopDateTime(nextStop!, journeyDate, useArrival: true);

  /// Expected arrival at the next stop: GPS-delay-based when
  /// available, else the live speed estimate, otherwise the
  /// scheduled time. Null when the train has finished. Callers
  /// label it with [etaUncertaintyMinutes] — never exact.
  DateTime? get nextStopExpected {
    final scheduled = nextStopScheduled;
    final delay = gpsDelayMinutes;
    if (scheduled != null && delay != null) {
      return scheduled.add(Duration(minutes: delay));
    }
    return progress.expectedArrivalNextStop ?? scheduled;
  }

  double? get remainingKm => remainingDistanceKm(progress);

  /// "Up" (আপ) = heading to Dhaka. Computed from the destination
  /// station only — a simple, labelled rule, not official data.
  bool get isUpToDhaka {
    final destination = train.destination;
    if (destination == null) return false;
    return destination.slug == 'dhaka' ||
        destination.nameEn.toLowerCase() == 'dhaka';
  }
}

/// Builds one [LiveTrainRow] per train running now.
///
/// [reports] are the active (unexpired) passenger GPS reports. A
/// train with a report gets live delay/speed; every other running
/// train is an estimate. Rows whose position cannot be computed are
/// still returned (the list shows them without a map pin); callers
/// that plot on a map must filter on `position != null`.
List<LiveTrainRow> buildLiveTrainRows({
  required List<RunningTrain> running,
  required List<LiveReport> reports,
  required DateTime now,
  TrackGeometry? geometry,
}) {
  final bySlug = <String, LiveReport>{};
  for (final report in reports) {
    if (report.isActiveAt(now)) bySlug[report.train.slug] = report;
  }
  final rows = <LiveTrainRow>[];
  for (final rt in running) {
    final train = rt.detail.train;
    final stops = rt.detail.stops;
    final report = bySlug[train.slug];
    final live = report?.position;
    final progress = JourneyProgress.compute(
      stops: stops,
      journeyDate: rt.journeyDate,
      now: now,
      live: live,
    );
    final position = live != null
        ? LatLng(live.lat, live.lng)
        : estimateTrainPosition(
            stops: stops,
            journeyDate: rt.journeyDate,
            now: now,
            geometry: geometry,
          );
    // GPS route-km delay: project the live fix onto the route
    // and compare with the timetable position. Null (delay
    // unknown) when there is no live fix or no usable route.
    int? gpsDelay;
    double? gpsKm;
    if (live != null) {
      final track = assembleTrack(stops, geometry);
      final route = buildRoutePath(
        stops,
        trackPoints: track.isUsable
            ? [
                for (final p in track.points)
                  GeoPoint(p.latitude, p.longitude),
              ]
            : null,
        stopPointIndex: track.isUsable ? track.stopPointIndex : null,
        journeyDate: rt.journeyDate,
      );
      final projection = projectOntoRoute(route, live.lat, live.lng);
      if (projection != null) {
        gpsKm = projection.routeKm;
        gpsDelay = delayMinutesFromGps(
          stops: stops,
          journeyDate: rt.journeyDate,
          gpsRouteKm: gpsKm,
          now: now,
        );
      }
    }
    rows.add(
      LiveTrainRow(
        train: train,
        stops: stops,
        journeyDate: rt.journeyDate,
        progress: progress,
        live: live,
        position: position,
        bearingDegrees: _travelBearing(stops, progress),
        gpsDelayMinutes: gpsDelay,
        gpsRouteKm: gpsKm,
      ),
    );
  }
  // Live trains first, then by progress (furthest along first).
  rows.sort((a, b) {
    if (a.isLive != b.isLive) return a.isLive ? -1 : 1;
    return b.progressFraction.compareTo(a.progressFraction);
  });
  return rows;
}

/// Direction of travel between the nearest stops with verified
/// coordinates around the train, in degrees (0 = north). Null when
/// fewer than two such stops bracket the train.
double? _travelBearing(List<TrainStop> stops, JourneyProgress progress) {
  final lastPassed = progress.lastPassedIndex;
  final next = progress.nextStopIndex;
  LatLng? from;
  if (lastPassed != null) {
    for (var i = lastPassed; i >= 0; i--) {
      if (stops[i].station.hasCoordinates) {
        from = LatLng(stops[i].station.lat!, stops[i].station.lng!);
        break;
      }
    }
  } else if (stops.isNotEmpty && stops.first.station.hasCoordinates) {
    from = LatLng(stops.first.station.lat!, stops.first.station.lng!);
  }
  LatLng? to;
  if (next != null) {
    for (var i = next; i < stops.length; i++) {
      if (stops[i].station.hasCoordinates) {
        to = LatLng(stops[i].station.lat!, stops[i].station.lng!);
        break;
      }
    }
  }
  if (from == null || to == null) return null;
  if (from.latitude == to.latitude && from.longitude == to.longitude) {
    return null;
  }
  return bearingBetween(from, to);
}

/// Initial bearing from [from] to [to], in degrees (0 = north,
/// 90 = east). Pure math, unit-tested.
double bearingBetween(LatLng from, LatLng to) {
  final lat1 = from.latitude * math.pi / 180;
  final lat2 = to.latitude * math.pi / 180;
  final dLng = (to.longitude - from.longitude) * math.pi / 180;
  final y = math.sin(dLng) * math.cos(lat2);
  final x = math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}
