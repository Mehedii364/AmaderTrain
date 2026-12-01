import '../models/journey.dart';
import '../models/live_report.dart';

/// Pure validation rules for anonymous live reports (docs/live-api.md).
///
/// These rules run on the client before a report is accepted and are
/// mirrored by the server contract. They are deliberately conservative:
/// a report that fails any rule is dropped, never shown.
///
/// What v1 CANNOT do honestly: geometric "snap to route". That needs
/// verified station coordinates and route geometry — the bundled dataset
/// has null coordinates for all 448 stations. Until verified coordinates
/// are added, v1 validates plausibility + freshness + cross-checks
/// between independent reports, and says so in the API spec.
class LiveValidation {
  LiveValidation._();

  /// Live reports expire 10 minutes after they are reported.
  static const Duration reportTtl = Duration(minutes: 10);

  /// Fastest plausible train speed in Bangladesh (km/h). Reports above
  /// this are rejected as impossible.
  static const double maxPlausibleSpeedKmh = 160;

  /// Rough bounding box of Bangladesh (with a small margin).
  static const double minLat = 20.34;
  static const double maxLat = 26.64;
  static const double minLng = 88.01;
  static const double maxLng = 92.68;

  /// Two independent reports "agree" when they are this close in space
  /// and time.
  static const double agreeMaxKm = 5.0;
  static const Duration agreeMaxAgeGap = Duration(minutes: 5);

  static bool isPlausibleSpeed(double? speedKmh) {
    if (speedKmh == null) return true;
    return speedKmh >= 0 && speedKmh <= maxPlausibleSpeedKmh;
  }

  static bool isWithinBangladesh(double lat, double lng) {
    return lat >= minLat &&
        lat <= maxLat &&
        lng >= minLng &&
        lng <= maxLng;
  }

  static bool isFresh(DateTime reportedAt, DateTime now) {
    if (reportedAt.isAfter(now)) return false;
    return now.difference(reportedAt) <= reportTtl;
  }

  /// True when two reports could plausibly describe the same train.
  static bool reportsAgree(LivePosition a, LivePosition b) {
    final aAt = a.reportedAt;
    final bAt = b.reportedAt;
    if (aAt == null || bAt == null) return false;
    if (aAt.difference(bAt).abs() > agreeMaxAgeGap) return false;
    final distance = haversineKm(a.lat, a.lng, b.lat, b.lng);
    return distance <= agreeMaxKm;
  }

  /// Validates one incoming report. Returns an error code, or null when
  /// the report is acceptable. [trainExists] and [trainRunsToday] are
  /// supplied by the caller (the app checks the bundled timetable).
  static String? validateReport({
    required double lat,
    required double lng,
    double? speedKmh,
    required DateTime reportedAt,
    required DateTime now,
    required bool trainExists,
    required bool trainRunsToday,
  }) {
    if (!trainExists) return 'UNKNOWN_TRAIN';
    if (!trainRunsToday) return 'TRAIN_NOT_RUNNING_TODAY';
    if (!isWithinBangladesh(lat, lng)) return 'OUT_OF_RANGE';
    if (!isPlausibleSpeed(speedKmh)) return 'IMPLAUSIBLE_SPEED';
    if (!isFresh(reportedAt, now)) return 'STALE_REPORT';
    return null;
  }
}
