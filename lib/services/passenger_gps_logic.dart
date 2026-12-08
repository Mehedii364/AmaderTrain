import 'dart:convert';

import '../models/journey.dart';
import '../models/live_report.dart';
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
  final reportedAt = DateTime.fromMillisecondsSinceEpoch(ts.toInt());
  final expiresAt = DateTime.fromMillisecondsSinceEpoch(expiresAtMs.toInt());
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
