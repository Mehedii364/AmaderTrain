import 'package:latlong2/latlong.dart';

import '../map/map_layers.dart';
import '../map/track_geometry.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/train.dart';

/// Data bridge for the true-3D WebView ride (v2.17.0).
///
/// Pure Dart (no Flutter imports) so the eligibility rule and the
/// payload shape are unit-tested in test/ride_3d_web_data_test.dart.
///
/// Honesty rules, same as the rest of the app:
/// - The 3D route is built ONLY from stops with verified coordinates.
///   A train needs at least 3 stops and verified coordinates for at
///   least 70% of its stops; otherwise the real-3D entry stays hidden
///   and the schematic ride / live map remain the honest fallback.
/// - Position is a timetable estimate (shifted by a passenger live
///   report delay when one exists), EXCEPT when a fresh passenger
///   GPS report exists: then the train sits at the reported route-km
///   and the UI labels it "যাত্রী GPS · X মিনিট আগে" (see
///   [freshRide3dGps]). A stale/expired report is never shown as
///   GPS — the ride falls back to "আনুমানিক (সময়সূচি অনুযায়ী)".
/// - Stops without verified times or distances are passed through as
///   null; the 3D page interpolates between timed anchors and never
///   invents a time or a distance.

/// Minimum share of stops that must carry verified coordinates for
/// the real-3D ride to be offered.
const double ride3dWebMinCoordCoverage = 0.7;

/// Fraction of [detail]'s stops with verified coordinates (0..1).
double ride3dWebCoordCoverage(TrainDetail detail) {
  if (detail.stops.isEmpty) return 0;
  final withCoords =
      detail.stops.where((stop) => stop.station.hasCoordinates).length;
  return withCoords / detail.stops.length;
}

/// Whether the real-3D ride can be offered for this train.
bool ride3dWebEligible(TrainDetail detail) {
  return detail.scheduleAvailable &&
      detail.stops.length >= 3 &&
      ride3dWebCoordCoverage(detail) >= ride3dWebMinCoordCoverage;
}

/// The journey the 3D ride should show right now.
class Ride3dWebJourney {
  const Ride3dWebJourney({
    required this.journeyDate,
    required this.offDayToday,
  });

  /// Local midnight of the journey's departure date.
  final DateTime journeyDate;

  /// True when today is the train's weekly off-day and no journey
  /// from yesterday is still running.
  final bool offDayToday;
}

const List<String> _weekdayNames = <String>[
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

bool _isOffDay(TrainDetail detail, DateTime date) {
  final offDay = detail.train.offDay;
  if (offDay == null || offDay.isEmpty) return false;
  return offDay.toLowerCase() == _weekdayNames[date.weekday - 1].toLowerCase();
}

/// Picks the journey to display: yesterday's journey while it is
/// still running (overnight trains), otherwise today's. Mirrors the
/// selection in LocalDataService.trainsRunningNow.
Ride3dWebJourney selectRide3dWebJourney({
  required TrainDetail detail,
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final stops = detail.stops;
  if (stops.isNotEmpty) {
    for (final base in <DateTime>[
      today.subtract(const Duration(days: 1)),
      today,
    ]) {
      if (_isOffDay(detail, base)) continue;
      final dep = stopDateTime(stops.first, base, useArrival: false);
      final arr = stopDateTime(stops.last, base, useArrival: true);
      if (dep == null || arr == null) continue;
      if (!now.isBefore(dep) && !now.isAfter(arr)) {
        return Ride3dWebJourney(journeyDate: base, offDayToday: false);
      }
    }
  }
  return Ride3dWebJourney(
    journeyDate: today,
    offDayToday: _isOffDay(detail, today),
  );
}

String? _hhmm(String? raw) {
  final parsed = parseTimetableTime(raw);
  if (parsed == null) return null;
  final hours = parsed.inHours.toString().padLeft(2, '0');
  final minutes = (parsed.inMinutes % 60).toString().padLeft(2, '0');
  return '$hours:$minutes';
}

/// Builds the JSON payload consumed by assets/3d/ride.html through
/// `window.setTrainData(...)`. [offDayLabel] is the localized weekly
/// off-day name (AppStrings.weekdayLabel), shown in the off-day
/// banner. [delayMinutes] is the live-report delay estimate, or
/// null when no live data exists — delay is never invented.
///
/// When [geometry] is supplied (v2.17.1), the payload also carries
/// `trackPoints`: the train's track assembled along the real OSM
/// rail line, plus each station's `tp` index into that polyline.
/// The 3D page then runs the train on the rail line itself instead
/// of a curve through station points. Segments without routed
/// geometry are straight station-to-station lines and counted in
/// `trackFallbackSegments`.
Map<String, dynamic> buildRide3dWebPayload({
  required TrainDetail detail,
  required DateTime now,
  required String offDayLabel,
  int? delayMinutes,
  TrackGeometry? geometry,
  MapLayers? layers,
}) {
  final journey = selectRide3dWebJourney(detail: detail, now: now);
  final track = geometry == null
      ? null
      : assembleTrack(detail.stops, geometry);
  return <String, dynamic>{
    'trainNo': detail.train.trainNumber,
    'nameBn': detail.train.nameBn,
    'nameEn': detail.train.nameEn,
    'app': true,
    'offDayToday': journey.offDayToday,
    'offDayBn': offDayLabel,
    'journeyDateMs': journey.journeyDate.millisecondsSinceEpoch,
    'nowMs': now.millisecondsSinceEpoch,
    'delayMinutes': delayMinutes,
    if (track != null && track.isUsable) ...<String, dynamic>{
      'trackPoints': <List<double>>[
        for (final p in track.points) <double>[p.latitude, p.longitude],
      ],
      'trackFallbackSegments': track.fallbackSegments,
    },
    // Immersive journey (v2.18.0): real level crossings and bridges
    // along this train's own track, so the 3D scene can raise gates,
    // show signals and change the sound on bridge decks. Positions
    // come from the verified map-layer dataset (OSM); a crossing or
    // bridge is included only when it truly lies on this route.
    // The scene addresses features by route km (the timetable km of
    // the stops), so each feature's km is interpolated between the
    // surrounding stops' verified distances.
    if (layers != null && track != null && track.isUsable) ...<String, dynamic>{
      'crossings': <Map<String, dynamic>>[
        for (final c in layers.crossingsNear(track.points))
          if (_routeKmAt(detail.stops, track, c.point) != null)
            <String, dynamic>{
              'km': _routeKmAt(detail.stops, track, c.point),
              'barrier': c.hasBarrier,
              'bell': c.hasBell,
              'lights': c.hasLights,
            },
      ],
      'bridges': <Map<String, dynamic>>[
        for (final b in layers.bridgesNear(track.points))
          if (_routeKmAt(detail.stops, track, b.point) != null)
            <String, dynamic>{
              'nameBn': b.nameBn,
              'nameEn': b.nameEn,
              'riverBn': b.riverBn,
              'fromKm': _routeKmAt(detail.stops, track, b.point)! -
                  ((b.lengthM ?? 100) / 2000).clamp(0.03, 3.0),
              'toKm': _routeKmAt(detail.stops, track, b.point)! +
                  ((b.lengthM ?? 100) / 2000).clamp(0.03, 3.0),
              'major': b.major,
              'lengthM': b.lengthM,
              'riverEn': b.riverEn,
            },
      ],
    },
    'stations': <Map<String, dynamic>>[
      for (var i = 0; i < detail.stops.length; i++)
        <String, dynamic>{
          'id': detail.stops[i].station.id,
          'nameBn': detail.stops[i].station.nameBn,
          'nameEn': detail.stops[i].station.nameEn,
          'arr': _hhmm(detail.stops[i].arrivalTime),
          'dep': _hhmm(detail.stops[i].departureTime),
          'km': detail.stops[i].distanceKm,
          'dayOffset': detail.stops[i].dayOffset,
          'lat': detail.stops[i].station.lat,
          'lng': detail.stops[i].station.lng,
          'tp': track?.stopPointIndex[i],
          // Area graphics (v2.18.2): verified district + junction
          // from the map-layer station record; null when the
          // dataset has no district — the 3D page then shows no
          // district banner rather than guessing one.
          'districtBn': layers?.stationMeta[detail.stops[i].station.id]
              ?.districtBn,
          'districtEn': layers?.stationMeta[detail.stops[i].station.id]
              ?.districtEn,
          'junction': layers?.stationMeta[detail.stops[i].station.id]
                  ?.junction ??
              false,
        },
    ],
  };
}

/// Route km (timetable distance) of [point] projected onto [track]:
/// nearest track point index, then linear interpolation between the
/// surrounding stops' verified distances. Null when the surrounding
/// stops have no verified distance — the feature is then omitted
/// rather than placed at an invented km.
double? _routeKmAt(List<TrainStop> stops, AssembledTrack track, LatLng point) {
  final points = track.points;
  if (points.isEmpty) return null;
  var bestIdx = 0;
  var bestD = double.infinity;
  for (var i = 0; i < points.length; i++) {
    final dLat = points[i].latitude - point.latitude;
    final dLng = points[i].longitude - point.longitude;
    final d = dLat * dLat + dLng * dLng;
    if (d < bestD) {
      bestD = d;
      bestIdx = i;
    }
  }
  // Anchor stops with both a track index and a verified distance.
  int? prevStop;
  int? nextStop;
  for (var i = 0; i < stops.length; i++) {
    final tp = track.stopPointIndex[i];
    if (tp == null || stops[i].distanceKm == null) continue;
    if (tp <= bestIdx) prevStop = i;
    if (tp >= bestIdx && nextStop == null) nextStop = i;
  }
  if (prevStop == null || nextStop == null) return null;
  if (prevStop == nextStop) return stops[prevStop].distanceKm;
  final fromTp = track.stopPointIndex[prevStop]!;
  final toTp = track.stopPointIndex[nextStop]!;
  final fromKm = stops[prevStop].distanceKm!;
  final toKm = stops[nextStop].distanceKm!;
  if (toTp <= fromTp) return fromKm;
  final f = (bestIdx - fromTp) / (toTp - fromTp);
  return fromKm + (toKm - fromKm) * f.clamp(0.0, 1.0);
}

/// Maximum age of a passenger GPS report the 3D ride may present
/// as the train's position. Matches the 10-minute report TTL
/// (LiveValidation.reportTtl): past it the position is an estimate
/// again, never a frozen GPS dot.
const Duration ride3dGpsMaxAge = Duration(minutes: 10);

/// The fresh passenger GPS position the 3D ride may show, chosen
/// from the PHP live status ([phpLive]) and the merged on-device
/// store report ([storeLive], RTDB + own share) — whichever report
/// is newer. Null when neither is fresh: no report time, already
/// expired at [now], older than [ride3dGpsMaxAge], or timestamped
/// implausibly in the future (clock skew beyond 2 minutes). The
/// caller must still route-validate the fix (route-km projection)
/// before claiming GPS; an off-route fix falls back to estimate.
LivePosition? freshRide3dGps({
  LivePosition? phpLive,
  LivePosition? storeLive,
  required DateTime now,
}) {
  LivePosition? best;
  for (final candidate in <LivePosition?>[phpLive, storeLive]) {
    if (candidate == null) continue;
    final reportedAt = candidate.reportedAt;
    if (reportedAt == null) continue;
    if (!candidate.isActiveAt(now)) continue;
    if (now.difference(reportedAt) > ride3dGpsMaxAge) continue;
    if (reportedAt.isAfter(now.add(const Duration(minutes: 2)))) continue;
    if (best == null || reportedAt.isAfter(best.reportedAt!)) {
      best = candidate;
    }
  }
  return best;
}

/// JSON payload for `window.setGps(...)` in assets/3d/ride.html:
/// the route-validated route-km of a fresh GPS fix plus the report
/// and expiry instants (epoch ms) so the page can label the age
/// ("যাত্রী GPS · X মিনিট আগে") and drop back to the timetable
/// estimate the moment the report expires — even between app
/// refreshes. [speedKmh] is the sharer's reported speed, or null.
Map<String, dynamic> buildRide3dGpsPayload({
  required double routeKm,
  required LivePosition gps,
}) {
  return <String, dynamic>{
    'routeKm': routeKm,
    'reportedAtMs': gps.reportedAt!.millisecondsSinceEpoch,
    'expiresAtMs': gps.expiresAt!.millisecondsSinceEpoch,
    'speedKmh': gps.speedKmh,
  };
}
