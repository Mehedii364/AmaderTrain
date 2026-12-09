import 'dart:convert';
import 'dart:math' as math;

import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/train.dart';
import 'live_validation.dart';

/// Pure logic for the passenger GPS session (Phase গ, v2.18.0).
///
/// No Flutter, Firebase or network imports: everything here is
/// unit-tested. The honesty rules of the feature live in this file:
/// a position is only ever a real GPS fix from a consenting
/// passenger, reports expire after 10 minutes, and a GPS report is
/// never merged over a newer one.

/// One passenger GPS entry as stored in Firebase Realtime Database
/// at `live_trains/{trainSlug}`.
class ParsedGpsEntry {
  const ParsedGpsEntry({
    required this.trainSlug,
    required this.lat,
    required this.lng,
    this.speedKmh,
    required this.reportedAt,
    required this.expiresAt,
    required this.deviceHash,
  });

  final String trainSlug;
  final double lat;
  final double lng;
  final double? speedKmh;
  final DateTime reportedAt;
  final DateTime expiresAt;

  /// Hash of the sharer's anonymous device id (never the raw id).
  final String deviceHash;
}

/// Stable, non-reversible device hash for RTDB ownership checks.
///
/// Two 32-bit FNV-1a hashes with different seeds, concatenated as
/// 16 hex characters. The raw anonymous id never leaves the device
/// in the RTDB payload; the security rules only ever compare this
/// hash for node ownership continuity.
String deviceHashFor(String anonymousId) {
  int fnv1a(int seed) {
    var hash = seed & 0xFFFFFFFF;
    for (final byte in utf8.encode(anonymousId)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }

  final a = fnv1a(0x811C9DC5).toRadixString(16).padLeft(8, '0');
  final b = fnv1a(0x9E3779B1).toRadixString(16).padLeft(8, '0');
  return '$a$b';
}

/// Builds the RTDB payload for one GPS publish.
///
/// `ts`/`expiresAt` are epoch milliseconds. The expiry matches the
/// PHP report TTL (10 minutes) so both paths age out together; the
/// security rules additionally cap any expiry at 15 minutes.
Map<String, dynamic> rtdbPayload({
  required double lat,
  required double lng,
  double? speedKmh,
  required DateTime reportedAt,
  required String deviceHash,
}) {
  final ts = reportedAt.millisecondsSinceEpoch;
  return <String, dynamic>{
    'lat': lat,
    'lng': lng,
    if (speedKmh != null) 'speedKmh': speedKmh,
    'ts': ts,
    'expiresAt': ts + LiveValidation.reportTtl.inMilliseconds,
    'deviceHash': deviceHash,
  };
}

/// Parses and validates one raw RTDB entry. Returns null for
/// anything expired, malformed or implausible — a bad entry is
/// dropped, never shown. [now] is injectable for tests.
ParsedGpsEntry? parseRtdbEntry(String trainSlug, Object? raw, DateTime now) {
  if (raw is! Map) return null;
  final lat = raw['lat'];
  final lng = raw['lng'];
  final ts = raw['ts'];
  final expiresAtMs = raw['expiresAt'];
  final deviceHash = raw['deviceHash'];
  if (lat is! num || lng is! num || ts is! num || expiresAtMs is! num) {
    return null;
  }
  if (deviceHash is! String || deviceHash.isEmpty) return null;
  final speed = raw['speedKmh'];
  if (speed != null && speed is! num) return null;
  final speedKmh = (speed as num?)?.toDouble();
  if (!LiveValidation.isPlausibleSpeed(speedKmh)) return null;
  if (!LiveValidation.isWithinBangladesh(lat.toDouble(), lng.toDouble())) {
    return null;
  }
  // Epoch milliseconds are instants: parse as UTC so the values
  // compare equal to UTC test clocks and never depend on the
  // device time zone.
  final reportedAt =
      DateTime.fromMillisecondsSinceEpoch(ts.toInt(), isUtc: true);
  final expiresAt =
      DateTime.fromMillisecondsSinceEpoch(expiresAtMs.toInt(), isUtc: true);
  // Expired (including stop-sharing tombstones) never reaches the map.
  if (!expiresAt.isAfter(now)) return null;
  // A report from the future (beyond small clock skew) is not trusted.
  if (reportedAt.isAfter(now.add(const Duration(minutes: 2)))) return null;
  // Expiry must follow the report and stay within the rules cap.
  if (!expiresAt.isAfter(reportedAt)) return null;
  if (expiresAt.difference(reportedAt) > const Duration(minutes: 15)) {
    return null;
  }
  return ParsedGpsEntry(
    trainSlug: trainSlug,
    lat: lat.toDouble(),
    lng: lng.toDouble(),
    speedKmh: speedKmh,
    reportedAt: reportedAt,
    expiresAt: expiresAt,
    deviceHash: deviceHash,
  );
}

/// True when an incoming report should replace the stored one for
/// the same train: strictly newer wins; an equal or older timestamp
/// never overwrites (so an RTDB echo of this device's own PHP
/// report is a no-op).
bool shouldReplaceReport(DateTime? existingAt, DateTime incomingAt) {
  if (existingAt == null) return true;
  return incomingAt.isAfter(existingAt);
}

/// The newer of two reports for the same train (either may be
/// null). Expired reports are the caller's concern — merge paths
/// filter them out before comparing.
LiveReport? newerReport(LiveReport? a, LiveReport? b) {
  if (a == null) return b;
  if (b == null) return a;
  final aAt = a.position.reportedAt;
  final bAt = b.position.reportedAt;
  if (bAt != null && shouldReplaceReport(aAt, bAt)) return b;
  return a;
}

/// Age of a GPS report for display: "just now" under a minute,
/// otherwise whole minutes (floor). A future timestamp (clock
/// skew) reads as "just now", never as a negative age.
({bool justNow, int minutes}) gpsAgeParts(DateTime reportedAt, DateTime now) {
  final age = now.difference(reportedAt);
  if (age < const Duration(minutes: 1)) {
    return (justNow: true, minutes: 0);
  }
  return (justNow: false, minutes: age.inMinutes);
}

/// Whether a sharing session should stop itself because the train
/// reached its destination.
///
/// The timetable alone is not enough: a delayed train is still
/// moving after its scheduled arrival, and its passenger's GPS is
/// exactly what other passengers need. So the session stops only
/// when the journey is finished per the timetable AND the train is
/// effectively stopped (GPS speed under 5 km/h), or — when no
/// speed is known — 15 minutes past the scheduled arrival.
bool shouldAutoStopAtDestination({
  required JourneyProgress progress,
  double? speedKmh,
  required DateTime now,
  DateTime? scheduledArrival,
}) {
  if (!progress.isFinished) return false;
  if (speedKmh != null) return speedKmh < 5;
  if (scheduledArrival == null) return true;
  return now.isAfter(scheduledArrival.add(const Duration(minutes: 15)));
}

/// Speed (km/h) used for the destination auto-stop check on a
/// session tick: the fresh fix's speed, or null when the tick
/// has no fix (GPS silent in the background, e.g. inside a
/// station). Null makes [shouldAutoStopAtDestination] fall
/// back to the scheduled-arrival + 15 minutes rule, so the
/// auto-stop still fires on background ticks without a fix.
double? autoStopSpeedKmh(double? positionSpeedMs) =>
    (positionSpeedMs != null && positionSpeedMs >= 0)
        ? positionSpeedMs * 3.6
        : null;

/// Whether either destination rule ends the session on this
/// tick: the timetable rule ([shouldAutoStopAtDestination]) or
/// the route-end rule (the passenger's own GPS reached the
/// route end and stopped, [ownAtDestination]).
bool destinationAutoStopTriggered({
  required JourneyProgress progress,
  double? speedKmh,
  required DateTime now,
  DateTime? scheduledArrival,
  required bool ownAtDestination,
}) =>
    ownAtDestination ||
    shouldAutoStopAtDestination(
      progress: progress,
      speedKmh: speedKmh,
      now: now,
      scheduledArrival: scheduledArrival,
    );

// ---- Route validation, reliability tiers, merging, votes,
// ---- train detection and the offline queue (hardening) ----
//
// Competitor lessons folded in here (TrainKothai / RailLive BD /
// Train Tracker BD / TrainDekhi): a passenger GPS position is
// only trusted after it is matched against the train's own
// route, agreement between independent sharers (or "Position
// right?" confirmations) promotes it to a verified tier, and
// every tier is labelled with its age and sharer count. All of
// it is pure and unit-tested; the service and store only wire
// real fixes and real votes into these functions.

/// How much a displayed train position can be trusted.
///
/// * [gpsVerified] — a passenger GPS position that passed route
///   validation AND is corroborated (≥2 independent sharers
///   agreeing within 500 m, or ≥2 "position right" votes).
/// * [singleReport] — a real passenger GPS position without
///   that corroboration (one sharer, or validation could not
///   confirm the route match).
/// * [estimate] — no GPS at all: the timetable estimate.
enum ReliabilityTier { gpsVerified, singleReport, estimate }

/// A plain latitude/longitude pair (no map-package coupling, so
/// this logic stays testable without Flutter).
class GeoPoint {
  const GeoPoint(this.lat, this.lng);

  final double lat;
  final double lng;
}

/// One real GPS fix from a consenting passenger's phone.
class GpsFix {
  const GpsFix({
    required this.lat,
    required this.lng,
    this.speedKmh,
    this.headingDeg,
    this.accuracyM,
    required this.at,
  });

  final double lat;
  final double lng;

  /// Ground speed in km/h, or null when the platform reports none.
  final double? speedKmh;

  /// Course over ground in degrees (0 = north), or null/negative
  /// when unknown.
  final double? headingDeg;

  /// Horizontal accuracy radius in metres, or null when unknown.
  final double? accuracyM;

  final DateTime at;
}

/// A train's route as a measurable path: polyline points (rail
/// geometry when available, else straight station-to-station),
/// the route-km of every point, and the route-km of every stop.
///
/// The km basis is the one from [stopRouteKmAnchors] (timetable
/// distanceKm when complete, else straight station-to-station
/// haversine), so a projected GPS route-km is directly
/// comparable with timetable positions and delays.
class RoutePath {
  const RoutePath({
    required this.points,
    required this.cumulativeKm,
    required this.stopRouteKm,
  });

  final List<GeoPoint> points;

  /// Route-km of each point, parallel to [points], non-decreasing.
  final List<double> cumulativeKm;

  /// Route-km of each stop, parallel to the stops passed to
  /// [buildRoutePath] (null when a stop cannot be anchored).
  final List<double?> stopRouteKm;

  bool get isUsable => points.length >= 2 && cumulativeKm.length >= 2;

  double get totalKm => cumulativeKm.isEmpty ? 0 : cumulativeKm.last;
}

/// Builds the [RoutePath] for [stops].
///
/// [trackPoints] + [stopPointIndex] come from the assembled OSM
/// rail geometry (see track_geometry.dart) when available; the
/// service converts them to [GeoPoint]s. Without them the path
/// is the straight line through the coordinate stops — still a
/// real route shape, never an invented one. [journeyDate] lets
/// coordinate-less stops be time-interpolated (see
/// [stopRouteKmAnchors]).
RoutePath buildRoutePath(
  List<TrainStop> stops, {
  List<GeoPoint>? trackPoints,
  List<int?>? stopPointIndex,
  DateTime? journeyDate,
}) {
  final anchors = stopRouteKmAnchors(stops, journeyDate);
  final coordIndexes = <int>[
    for (var i = 0; i < stops.length; i++)
      if (stops[i].station.hasCoordinates && anchors[i] != null) i,
  ];
  if (coordIndexes.length < 2) {
    return RoutePath(
      points: const [],
      cumulativeKm: const [],
      stopRouteKm: anchors,
    );
  }

  // Anchor (pointIndex, km) pairs along the chosen polyline.
  final points = <GeoPoint>[];
  final anchorPointIndexes = <int>[];
  final track = trackPoints;
  final trackStopIndex = stopPointIndex;
  final useTrack = track != null &&
      trackStopIndex != null &&
      track.length >= 2 &&
      coordIndexes.every(
        (i) => i < trackStopIndex.length && trackStopIndex[i] != null,
      );
  if (useTrack) {
    points.addAll(track!);
    for (final i in coordIndexes) {
      anchorPointIndexes.add(trackStopIndex![i]!);
    }
  } else {
    for (final i in coordIndexes) {
      final station = stops[i].station;
      anchorPointIndexes.add(points.length);
      points.add(GeoPoint(station.lat!, station.lng!));
    }
  }

  // Km of every polyline point: anchors carry their route-km;
  // points between two anchors interpolate by geometric fraction
  // along the polyline (rail shape, station-anchored km).
  final cumulativeKm = List<double>.filled(points.length, 0);
  for (var k = 0; k < coordIndexes.length; k++) {
    final pointIndex = anchorPointIndexes[k];
    cumulativeKm[pointIndex] = anchors[coordIndexes[k]]!;
  }
  for (var k = 0; k + 1 < coordIndexes.length; k++) {
    final from = anchorPointIndexes[k];
    final to = anchorPointIndexes[k + 1];
    final fromKm = anchors[coordIndexes[k]]!;
    final toKm = anchors[coordIndexes[k + 1]]!;
    if (to - from <= 1) continue;
    var totalM = 0.0;
    final segmentM = <double>[];
    for (var i = from; i < to; i++) {
      final d = _pointDistanceM(points[i], points[i + 1]);
      segmentM.add(d);
      totalM += d;
    }
    var coveredM = 0.0;
    for (var i = from + 1; i < to; i++) {
      coveredM += segmentM[i - from - 1];
      final fraction = totalM <= 0 ? 0.0 : coveredM / totalM;
      cumulativeKm[i] = fromKm + (toKm - fromKm) * fraction;
    }
  }
  // Points outside the anchored span (should not happen with
  // assembled tracks) clamp to the nearest anchor km.
  final firstAnchor = anchorPointIndexes.first;
  final lastAnchor = anchorPointIndexes.last;
  for (var i = 0; i < firstAnchor; i++) {
    cumulativeKm[i] = cumulativeKm[firstAnchor];
  }
  for (var i = lastAnchor + 1; i < points.length; i++) {
    cumulativeKm[i] = cumulativeKm[lastAnchor];
  }
  return RoutePath(
    points: points,
    cumulativeKm: cumulativeKm,
    stopRouteKm: anchors,
  );
}

/// Metres between two nearby points (local planar approximation;
/// accurate to well under 1% at station-segment scale).
double _pointDistanceM(GeoPoint a, GeoPoint b) {
  const mPerDegLat = 111194.93; // π/180 × 6371000 m
  final mPerDegLng = mPerDegLat * math.cos(a.lat * math.pi / 180);
  final dx = (b.lng - a.lng) * mPerDegLng;
  final dy = (b.lat - a.lat) * mPerDegLat;
  return math.sqrt(dx * dx + dy * dy);
}

/// Where a GPS point lands on a route.
class RouteProjection {
  const RouteProjection({
    required this.routeKm,
    required this.distanceM,
    required this.bearingDeg,
    required this.nearestLat,
    required this.nearestLng,
  });

  /// Route-km of the nearest route point.
  final double routeKm;

  /// Perpendicular distance to the route, metres.
  final double distanceM;

  /// Direction of travel of the matched segment, degrees from
  /// north (0..360).
  final double bearingDeg;

  final double nearestLat;
  final double nearestLng;
}

/// Projects ([lat], [lng]) onto [route]: nearest point,
/// route-km, distance and segment bearing. Null when the route
/// is unusable.
RouteProjection? projectOntoRoute(RoutePath route, double lat, double lng) {
  if (!route.isUsable) return null;
  const mPerDegLat = 111194.93;
  RouteProjection? best;
  for (var i = 0; i + 1 < route.points.length; i++) {
    final a = route.points[i];
    final b = route.points[i + 1];
    final mPerDegLng = mPerDegLat * math.cos(a.lat * math.pi / 180);
    final bx = (b.lng - a.lng) * mPerDegLng;
    final by = (b.lat - a.lat) * mPerDegLat;
    final px = (lng - a.lng) * mPerDegLng;
    final py = (lat - a.lat) * mPerDegLat;
    final len2 = bx * bx + by * by;
    final t = len2 <= 0
        ? 0.0
        : ((px * bx + py * by) / len2).clamp(0.0, 1.0).toDouble();
    final dx = px - bx * t;
    final dy = py - by * t;
    final distanceM = math.sqrt(dx * dx + dy * dy);
    if (best != null && distanceM >= best.distanceM) continue;
    var bearing = math.atan2(bx, by) * 180 / math.pi;
    if (bearing < 0) bearing += 360;
    best = RouteProjection(
      routeKm: route.cumulativeKm[i] +
          (route.cumulativeKm[i + 1] - route.cumulativeKm[i]) * t,
      distanceM: distanceM,
      bearingDeg: bearing,
      nearestLat: a.lat + (b.lat - a.lat) * t,
      nearestLng: a.lng + (b.lng - a.lng) * t,
    );
  }
  return best;
}

/// Why a GPS fix failed route validation.
enum GpsRejectReason {
  /// The fix is too far from the train's route.
  offRoute,

  /// Reported speed is beyond any Bangladesh train.
  implausibleSpeed,

  /// The fix jumped farther along the route than the elapsed
  /// time allows at maximum speed (a teleport, not a train).
  teleport,

  /// The fix moved backwards along the route, or its heading
  /// opposes the route direction while moving fast.
  wrongDirection,

  /// No usable route geometry exists for this train, so the
  /// match could not be checked. Not a mismatch: the fix may
  /// publish, but it can never earn the verified tier.
  routeUnknown,
}

/// Outcome of [validateGpsFix].
class GpsValidation {
  const GpsValidation({
    required this.accepted,
    required this.routeChecked,
    this.reason,
    this.projection,
  });

  /// True when the fix may be published / merged as a position.
  final bool accepted;

  /// True when a usable route existed and the fix matched it.
  /// Only route-checked positions can reach
  /// [ReliabilityTier.gpsVerified].
  final bool routeChecked;

  final GpsRejectReason? reason;
  final RouteProjection? projection;
}

/// Farthest a fix may sit from the route line and still count
/// as "on this train", metres. 500 m absorbs steel-coach GPS
/// multipath, station throats and OSM geometry offsets while
/// still excluding most parallel-road positions; the fix's own
/// accuracy radius is added (capped) on top.
const double maxOffRouteM = 500;

/// Cap on the accuracy allowance added to [maxOffRouteM].
const double maxAccuracyAllowanceM = 300;

/// Route-km slack (km) allowed beyond the distance coverable at
/// maximum speed between two fixes — GPS jitter at stations.
const double teleportSlackKm = 0.5;

/// Route-km a fix may move backwards between publishes before
/// it counts as travelling the wrong way (station jitter and
/// loop lines stay well inside this).
const double backwardToleranceKm = 0.5;

/// Heading checks apply only at or above this speed (km/h);
/// below it a phone's course is noise.
const double headingCheckMinSpeedKmh = 20;

/// Largest heading-vs-route angle (degrees) still travelling
/// along the route.
const double headingCheckMaxDiffDeg = 75;

/// Smallest angle between two bearings, 0..180 degrees.
double bearingDiffDeg(double a, double b) {
  var diff = (a - b).abs() % 360;
  if (diff > 180) diff = 360 - diff;
  return diff;
}

/// Validates one GPS fix against its train's route before
/// publish (and, in the store, before a peer report merges).
///
/// Checks, in order: plausible speed (≤160 km/h), distance to
/// the route polyline (≤ [maxOffRouteM] + accuracy allowance),
/// no teleport between consecutive fixes (route-km jump must
/// fit the elapsed time at maximum speed), no backward travel
/// beyond jitter, and heading along the route when moving
/// fast. A train with no usable route geometry yields
/// [GpsRejectReason.routeUnknown]: accepted but never
/// route-checked, so its tier stays capped — the app says the
/// route could not be checked instead of pretending it matched.
GpsValidation validateGpsFix({
  required GpsFix fix,
  required RoutePath? route,
  GpsFix? previous,
  RouteProjection? previousProjection,
}) {
  if (!LiveValidation.isPlausibleSpeed(fix.speedKmh)) {
    return const GpsValidation(
      accepted: false,
      routeChecked: false,
      reason: GpsRejectReason.implausibleSpeed,
    );
  }
  if (route == null || !route.isUsable) {
    return const GpsValidation(
      accepted: true,
      routeChecked: false,
      reason: GpsRejectReason.routeUnknown,
    );
  }
  final projection = projectOntoRoute(route, fix.lat, fix.lng);
  if (projection == null) {
    return const GpsValidation(
      accepted: true,
      routeChecked: false,
      reason: GpsRejectReason.routeUnknown,
    );
  }
  final allowance =
      (fix.accuracyM ?? 0).clamp(0.0, maxAccuracyAllowanceM).toDouble();
  if (projection.distanceM > maxOffRouteM + allowance) {
    return GpsValidation(
      accepted: false,
      routeChecked: false,
      reason: GpsRejectReason.offRoute,
      projection: projection,
    );
  }
  if (previous != null && previousProjection != null) {
    final dtSeconds = fix.at.difference(previous.at).inSeconds;
    final dKm = projection.routeKm - previousProjection.routeKm;
    final maxJumpKm = dtSeconds <= 0
        ? teleportSlackKm
        : LiveValidation.maxPlausibleSpeedKmh * dtSeconds / 3600 +
            teleportSlackKm;
    if (dKm.abs() > maxJumpKm) {
      return GpsValidation(
        accepted: false,
        routeChecked: false,
        reason: GpsRejectReason.teleport,
        projection: projection,
      );
    }
    if (dKm < -backwardToleranceKm) {
      return GpsValidation(
        accepted: false,
        routeChecked: false,
        reason: GpsRejectReason.wrongDirection,
        projection: projection,
      );
    }
  }
  final heading = fix.headingDeg;
  final speed = fix.speedKmh;
  if (heading != null &&
      heading >= 0 &&
      speed != null &&
      speed >= headingCheckMinSpeedKmh &&
      bearingDiffDeg(heading, projection.bearingDeg) >
          headingCheckMaxDiffDeg) {
    return GpsValidation(
      accepted: false,
      routeChecked: false,
      reason: GpsRejectReason.wrongDirection,
      projection: projection,
    );
  }
  return GpsValidation(
    accepted: true,
    routeChecked: true,
    projection: projection,
  );
}

/// Radius (metres) within which two sharers "agree" on the
/// train's position.
const double sharerAgreeRadiusM = 500;

/// The reliability tier of a train's displayed position.
///
/// Verified needs BOTH a passed route validation and
/// corroboration: at least two independent sharers agreeing
/// within [sharerAgreeRadiusM], or at least two "position
/// right" confirmations. Two or more "wrong" votes outnumbering
/// the confirmations demote a would-be verified position back
/// to a single report — the crowd can veto, never promote
/// alone without validation.
ReliabilityTier reliabilityTier({
  required bool hasGps,
  required bool validationPassed,
  required int agreeingSharers,
  required int confirmVotes,
  required int rejectVotes,
}) {
  if (!hasGps) return ReliabilityTier.estimate;
  final corroborated = agreeingSharers >= 2 || confirmVotes >= 2;
  final vetoed = rejectVotes >= 2 && rejectVotes > confirmVotes;
  if (validationPassed && corroborated && !vetoed) {
    return ReliabilityTier.gpsVerified;
  }
  return ReliabilityTier.singleReport;
}

/// Several sharers merged into the one dot the map shows.
class MergedGpsPosition {
  const MergedGpsPosition({
    required this.lat,
    required this.lng,
    required this.sharerCount,
    required this.agreeingCount,
    required this.newestAt,
    required this.oldestAt,
  });

  /// Component-wise median of the sharer fixes.
  final double lat;
  final double lng;

  /// Distinct sharers merged.
  final int sharerCount;

  /// Sharers within [sharerAgreeRadiusM] of the median.
  final int agreeingCount;

  final DateTime newestAt;
  final DateTime oldestAt;
}

double _median(List<double> values) {
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2;
}

/// Merges independent sharers' fixes into one position: the
/// component-wise median (one far outlier cannot drag the dot),
/// plus how many sharers agree with that median. Null for an
/// empty list.
MergedGpsPosition? mergeSharerPositions(List<GpsFix> fixes) {
  if (fixes.isEmpty) return null;
  final lat = _median([for (final f in fixes) f.lat]);
  final lng = _median([for (final f in fixes) f.lng]);
  final median = GeoPoint(lat, lng);
  var agreeing = 0;
  DateTime? newest;
  DateTime? oldest;
  for (final fix in fixes) {
    if (_pointDistanceM(median, GeoPoint(fix.lat, fix.lng)) <=
        sharerAgreeRadiusM) {
      agreeing++;
    }
    if (newest == null || fix.at.isAfter(newest)) newest = fix.at;
    if (oldest == null || fix.at.isBefore(oldest)) oldest = fix.at;
  }
  return MergedGpsPosition(
    lat: lat,
    lng: lng,
    sharerCount: fixes.length,
    agreeingCount: agreeing,
    newestAt: newest!,
    oldestAt: oldest!,
  );
}

/// Parses every sharer entry under one RTDB `live_trains/{slug}`
/// node. Accepts both the multi-sharer shape
/// (`{deviceHash: entry, …}`) and the legacy single-entry shape
/// (the entry itself), so older app versions keep working
/// during rollout. An entry whose payload hash does not match
/// its node key is dropped — nobody writes into another
/// sharer's slot.
List<ParsedGpsEntry> parseRtdbSharers(
  String trainSlug,
  Object? raw,
  DateTime now,
) {
  if (raw is! Map) return const [];
  if (raw.containsKey('lat')) {
    final single = parseRtdbEntry(trainSlug, raw, now);
    return single == null ? const [] : [single];
  }
  final entries = <ParsedGpsEntry>[];
  raw.forEach((key, value) {
    final entry = parseRtdbEntry(trainSlug, value, now);
    if (entry != null && entry.deviceHash == key.toString()) {
      entries.add(entry);
    }
  });
  return entries;
}

// ---- "Position right?" votes ----

/// One passenger's confirmation vote on a train's displayed
/// position. Votes live as long as a report (10 minutes) and
/// are keyed by the voter's device hash — one device, one
/// current vote per train.
class PositionVote {
  const PositionVote({
    required this.trainSlug,
    required this.voterHash,
    required this.confirm,
    required this.at,
    required this.expiresAt,
  });

  final String trainSlug;
  final String voterHash;

  /// True = "অবস্থান ঠিক আছে", false = "ভুল".
  final bool confirm;
  final DateTime at;
  final DateTime expiresAt;
}

/// RTDB payload for one vote at
/// `position_votes/{slug}/{voterHash}`.
Map<String, dynamic> voteRtdbPayload({
  required bool confirm,
  required DateTime at,
  required String voterHash,
}) {
  final ts = at.millisecondsSinceEpoch;
  return <String, dynamic>{
    'confirm': confirm,
    'ts': ts,
    'expiresAt': ts + LiveValidation.reportTtl.inMilliseconds,
    'deviceHash': voterHash,
  };
}

/// Parses one raw RTDB vote entry. Null for anything expired,
/// malformed, future-dated or written under another voter's
/// key.
PositionVote? parseVoteEntry(
  String trainSlug,
  String voterHash,
  Object? raw,
  DateTime now,
) {
  if (raw is! Map) return null;
  final confirm = raw['confirm'];
  final ts = raw['ts'];
  final expiresAtMs = raw['expiresAt'];
  final deviceHash = raw['deviceHash'];
  if (confirm is! bool || ts is! num || expiresAtMs is! num) return null;
  if (deviceHash is! String || deviceHash != voterHash) return null;
  final at = DateTime.fromMillisecondsSinceEpoch(ts.toInt(), isUtc: true);
  final expiresAt =
      DateTime.fromMillisecondsSinceEpoch(expiresAtMs.toInt(), isUtc: true);
  if (!expiresAt.isAfter(now)) return null;
  if (at.isAfter(now.add(const Duration(minutes: 2)))) return null;
  if (!expiresAt.isAfter(at)) return null;
  if (expiresAt.difference(at) > const Duration(minutes: 15)) return null;
  return PositionVote(
    trainSlug: trainSlug,
    voterHash: voterHash,
    confirm: confirm,
    at: at,
    expiresAt: expiresAt,
  );
}

/// Counts unexpired votes, one per voter (a voter's newest
/// vote wins).
({int confirm, int reject}) tallyPositionVotes(
  Iterable<PositionVote> votes,
  DateTime now,
) {
  final latest = <String, PositionVote>{};
  for (final vote in votes) {
    if (!vote.expiresAt.isAfter(now)) continue;
    final existing = latest[vote.voterHash];
    if (existing == null || vote.at.isAfter(existing.at)) {
      latest[vote.voterHash] = vote;
    }
  }
  var confirm = 0;
  var reject = 0;
  for (final vote in latest.values) {
    if (vote.confirm) {
      confirm++;
    } else {
      reject++;
    }
  }
  return (confirm: confirm, reject: reject);
}

// ---- "আমি কোন ট্রেনে আছি" detection ----

/// One running train prepared for detection.
class TrainDetectionInput {
  const TrainDetectionInput({
    required this.train,
    required this.stops,
    required this.journeyDate,
    required this.route,
  });

  final TrainSummary train;
  final List<TrainStop> stops;
  final DateTime journeyDate;
  final RoutePath? route;
}

/// A train the passenger might be on. Always an estimate: the
/// passenger must confirm before any sharing starts.
class TrainCandidate {
  const TrainCandidate({
    required this.train,
    required this.distanceToRouteM,
    required this.routeKm,
    required this.scheduledRouteKm,
    required this.kmOffset,
  });

  final TrainSummary train;
  final double distanceToRouteM;
  final double routeKm;
  final double scheduledRouteKm;

  /// GPS route-km minus scheduled route-km (negative = the
  /// train is behind its timetable position).
  final double kmOffset;
}

/// How far behind schedule (minutes) a detected train may be.
const int detectionMaxLateMinutes = 120;

/// How far ahead of schedule (minutes) a detected train may be.
const int detectionMaxEarlyMinutes = 20;

/// Estimates which running train a GPS fix belongs to: the fix
/// must sit on the train's route (same distance rule as
/// validation) and its route-km must fit the timetable window
/// [now − 120 min late … now + 20 min early]. Candidates are
/// ranked by closeness to the scheduled position. The result
/// is a suggestion for the passenger to confirm — never a
/// silent assignment.
List<TrainCandidate> detectTrainCandidates({
  required GpsFix fix,
  required List<TrainDetectionInput> running,
  required DateTime now,
  int maxCandidates = 3,
}) {
  final candidates = <TrainCandidate>[];
  final allowance =
      (fix.accuracyM ?? 0).clamp(0.0, maxAccuracyAllowanceM).toDouble();
  for (final input in running) {
    final route = input.route;
    if (route == null || !route.isUsable) continue;
    final projection = projectOntoRoute(route, fix.lat, fix.lng);
    if (projection == null) continue;
    if (projection.distanceM > maxOffRouteM + allowance) continue;
    final scheduledKm = scheduledRouteKmAt(
      stops: input.stops,
      journeyDate: input.journeyDate,
      at: now,
    );
    if (scheduledKm == null) continue;
    final earliestKm = scheduledRouteKmAt(
      stops: input.stops,
      journeyDate: input.journeyDate,
      at: now.subtract(const Duration(minutes: detectionMaxLateMinutes)),
    );
    final latestKm = scheduledRouteKmAt(
      stops: input.stops,
      journeyDate: input.journeyDate,
      at: now.add(const Duration(minutes: detectionMaxEarlyMinutes)),
    );
    if (earliestKm == null || latestKm == null) continue;
    if (projection.routeKm < earliestKm - 0.5 ||
        projection.routeKm > latestKm + 0.5) {
      continue;
    }
    candidates.add(
      TrainCandidate(
        train: input.train,
        distanceToRouteM: projection.distanceM,
        routeKm: projection.routeKm,
        scheduledRouteKm: scheduledKm,
        kmOffset: projection.routeKm - scheduledKm,
      ),
    );
  }
  candidates.sort((a, b) => a.kmOffset.abs().compareTo(b.kmOffset.abs()));
  return candidates.take(maxCandidates).toList();
}

// ---- Offline own-position + publish queue ----

/// Where the sharing passenger themselves is on the route,
/// computed entirely on-device (works with no internet).
class OwnRoutePosition {
  const OwnRoutePosition({
    required this.routeKm,
    required this.distanceToRouteM,
    required this.nextStopIndex,
    required this.kmToNextStop,
    required this.atDestination,
  });

  final double routeKm;
  final double distanceToRouteM;

  /// First stop still ahead, or null past the final stop.
  final int? nextStopIndex;

  final double? kmToNextStop;

  /// Within 300 m of the route end and effectively stopped —
  /// the offline destination signal that ends the session even
  /// when the timetable cannot be consulted online.
  final bool atDestination;
}

/// Computes the passenger's own route position from one fix.
/// Null when the route is unusable.
OwnRoutePosition? ownRoutePosition({
  required RoutePath route,
  required List<TrainStop> stops,
  required GpsFix fix,
}) {
  final projection = projectOntoRoute(route, fix.lat, fix.lng);
  if (projection == null) return null;
  int? nextStopIndex;
  double? kmToNextStop;
  for (var i = 0; i < stops.length && i < route.stopRouteKm.length; i++) {
    final stopKm = route.stopRouteKm[i];
    if (stopKm == null) continue;
    if (stopKm > projection.routeKm + 0.05) {
      nextStopIndex = i;
      kmToNextStop = stopKm - projection.routeKm;
      break;
    }
  }
  final speed = fix.speedKmh;
  final atDestination = projection.routeKm >= route.totalKm - 0.3 &&
      (speed == null || speed < 5);
  return OwnRoutePosition(
    routeKm: projection.routeKm,
    distanceToRouteM: projection.distanceM,
    nextStopIndex: nextStopIndex,
    kmToNextStop: kmToNextStop,
    atDestination: atDestination,
  );
}

/// What to do with a fix queued while offline, once the
/// connection returns.
enum QueuedFixAction {
  /// The queued fix is still fresh (≤60 s): publish it as-is,
  /// with its true timestamp.
  publishQueued,

  /// The queued fix is stale: take and publish a fresh fix
  /// instead of republishing an old position as current.
  publishFresh,

  /// Nothing to publish (no queue, or the session ended while
  /// offline — consent withdrawn, queue dropped).
  drop,
}

/// Age (seconds) under which a queued fix may still publish
/// with its original timestamp.
const int queuedFixMaxAgeSeconds = 60;

/// Decides the fate of the offline queue on reconnect. A stale
/// fix is never republished with a false timestamp: the
/// session takes a fresh fix, or publishes nothing.
QueuedFixAction queuedFixAction({
  required DateTime? queuedAt,
  required DateTime now,
  required bool sessionActive,
}) {
  if (queuedAt == null || !sessionActive) return QueuedFixAction.drop;
  final ageSeconds = now.difference(queuedAt).inSeconds;
  if (ageSeconds <= queuedFixMaxAgeSeconds) {
    return QueuedFixAction.publishQueued;
  }
  return QueuedFixAction.publishFresh;
}
