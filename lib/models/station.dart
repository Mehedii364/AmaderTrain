/// A railway station.
///
/// Coordinates are nullable: the bundled TT-54 dataset has NO coordinates
/// (all 448 stations are null). Anything that needs a position — such as
/// distance-based station alerts — must treat a null coordinate as
/// "not verified yet" and never invent one.
class Station {
  const Station({
    required this.id,
    required this.slug,
    required this.nameEn,
    required this.nameBn,
    this.code,
    this.lat,
    this.lng,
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

  bool get hasCoordinates => lat != null && lng != null;

  factory Station.fromJson(Map<String, dynamic> json) => Station(
        id: (json['id'] as num?)?.toInt() ?? 0,
        slug: json['slug'] as String? ?? '',
        nameEn: json['name_en'] as String? ?? '',
        nameBn: json['name_bn'] as String? ?? '',
        code: json['code'] as String?,
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
      );

  String nameFor(String language) => language == 'bn' && nameBn.isNotEmpty
      ? nameBn
      : nameEn;
}
