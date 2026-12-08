import 'train.dart';

/// Parses an ISO-8601 date string, or returns null when absent/unparseable.
DateTime? tryParseDateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  return DateTime.tryParse(value.toString());
}

/// A user-reported live position. Never presented as official data.
class LivePosition {
  const LivePosition({
    required this.lat,
    required this.lng,
    this.speedKmh,
    this.reportedAt,
    this.expiresAt,
    this.isUserReported = true,
    this.label,
  });

  final double lat;
  final double lng;
  final double? speedKmh;
  final DateTime? reportedAt;
  final DateTime? expiresAt;
  final bool isUserReported;
  final String? label;

  factory LivePosition.fromJson(Map<String, dynamic> json) => LivePosition(
        lat: (json['lat'] as num?)?.toDouble() ?? 0,
        lng: (json['lng'] as num?)?.toDouble() ?? 0,
        speedKmh: (json['speed_kmh'] as num?)?.toDouble(),
        reportedAt: tryParseDateTime(json['reported_at']),
        expiresAt: tryParseDateTime(json['expires_at']),
        isUserReported: json['is_user_reported'] as bool? ?? true,
        label: json['label'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'lat': lat,
        'lng': lng,
        'speed_kmh': speedKmh,
        'reported_at': reportedAt?.toIso8601String(),
        'expires_at': expiresAt?.toIso8601String(),
        'is_user_reported': isUserReported,
        'label': label,
      };

  /// True when [expiresAt] is set and [now] is past it. Reports without an
  /// expiry are treated as expired: a live dot must never stay frozen.
  static bool expiredAt(DateTime? expiresAt, DateTime now) =>
      expiresAt == null || now.isAfter(expiresAt);

  bool get isExpired => expiredAt(expiresAt, DateTime.now());

  bool isActiveAt(DateTime now) => !expiredAt(expiresAt, now);

  /// Age of this report at [now], or null when it carries no
  /// report time. Drives the "২ মিনিট আগে" freshness label: a GPS
  /// dot always says how old it is.
  Duration? ageAt(DateTime now) {
    final at = reportedAt;
    if (at == null) return null;
    final age = now.difference(at);
    return age.isNegative ? Duration.zero : age;
  }
}

/// One entry of GET /api/v1/live: a train plus its newest unexpired
/// user-reported position.
class LiveReport {
  const LiveReport({required this.train, required this.position});

  final TrainSummary train;
  final LivePosition position;

  factory LiveReport.fromJson(Map<String, dynamic> json) => LiveReport(
        train: TrainSummary.fromJson(
            (json['train'] as Map<String, dynamic>?) ?? <String, dynamic>{}),
        position: LivePosition.fromJson(json),
      );

  bool get isExpired => position.isExpired;

  bool isActiveAt(DateTime now) => position.isActiveAt(now);
}

/// Live status of one train from GET /api/v1/trains/{slug}/live.
class TrainLiveStatus {
  const TrainLiveStatus({
    required this.train,
    this.live,
    this.nextStop,
    this.fromCache = false,
    this.cachedAt,
  });

  final TrainSummary train;

  /// Null when the train has no recent user-reported position.
  final LivePosition? live;
  final dynamic nextStop;

  /// True when [live] came from the on-device cache of the last
  /// successful server response (offline mode). The UI labels it
  /// with the "সর্বশেষ হালনাগাদ" (last updated) time.
  final bool fromCache;

  /// When the cached response was stored (offline mode only).
  final DateTime? cachedAt;

  factory TrainLiveStatus.fromJson(Map<String, dynamic> json) =>
      TrainLiveStatus(
        train: TrainSummary.fromJson(
            (json['train'] as Map<String, dynamic>?) ?? <String, dynamic>{}),
        live: json['live'] is Map<String, dynamic>
            ? LivePosition.fromJson(json['live'] as Map<String, dynamic>)
            : null,
        nextStop: json['next_stop'],
      );
}

/// The report created by POST /api/v1/trains/{slug}/share-location.
class SharedReport {
  const SharedReport({
    required this.id,
    required this.trainSlug,
    this.reportedAt,
    this.expiresAt,
    required this.status,
  });

  final int id;
  final String trainSlug;
  final DateTime? reportedAt;
  final DateTime? expiresAt;
  final String status;

  factory SharedReport.fromJson(Map<String, dynamic> json) => SharedReport(
        id: (json['id'] as num?)?.toInt() ?? 0,
        trainSlug: json['train_slug'] as String? ?? '',
        reportedAt: tryParseDateTime(json['reported_at']),
        expiresAt: tryParseDateTime(json['expires_at']),
        status: json['status'] as String? ?? 'active',
      );

  /// Seconds remaining until the report expires, or null when unknown.
  int? secondsRemainingAt(DateTime now) {
    if (expiresAt == null) return null;
    final remaining = expiresAt!.difference(now).inSeconds;
    return remaining < 0 ? 0 : remaining;
  }
}
