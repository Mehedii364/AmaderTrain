/// A railway station.
///
/// Coordinates are nullable: stations without verified coordinates
/// (122 of 527 in the 2026-12-03 dataset) keep null lat/lng. Anything
/// that needs a position — such as distance-based station alerts —
/// must treat a null coordinate as "not verified yet" and never
/// invent one.
class Station {
  const Station({
    required this.id,
    required this.slug,
    required this.nameEn,
    required this.nameBn,
    this.code,
    this.lat,
    this.lng,
    this.status,
  });

  final int id;
  final String slug;
  final String nameEn;
  final String nameBn;
  final String? code;

  /// Latitude, or null when not verified.
  final double? lat;

  /// Longitude, or null when not verified.
  final double? lng;

  /// Service status flag from the dataset (2026-12-03 station merge),
  /// or null for a normal station with dataset trains. Known values:
  /// 'schedule_pending' (stoppage confirmed, timetable pending),
  /// 'stoppage_unverified', 'no_service', 'closed', 'line_closed'.
  /// Flagged stations must never be presented as having trains.
  final String? status;

  bool get hasCoordinates => lat != null && lng != null;

  /// AppStrings key for the status label, or null when unflagged.
  String? get statusStringKey =>
      status == null ? null : 'station_status_$status';

  factory Station.fromJson(Map<String, dynamic> json) => Station(
        id: (json['id'] as num?)?.toInt() ?? 0,
        slug: json['slug'] as String? ?? '',
        nameEn: json['name_en'] as String? ?? '',
        nameBn: json['name_bn'] as String? ?? '',
        code: json['code'] as String?,
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
        status: json['status'] as String?,
      );

  String nameFor(String language) => language == 'bn' && nameBn.isNotEmpty
      ? nameBn
      : nameEn;
}
