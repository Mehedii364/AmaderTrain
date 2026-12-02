/// Verified station facilities — v2.0.9 (feature G).
///
/// Data lives in `assets/data/station_facilities.json`, researched
/// 2026-12-03 from verifiable sources only (Wikipedia station pages,
/// reputable news reporting, peer-reviewed studies, official project
/// pages). The integrity rule is strict:
///
/// * `true`  — a cited source explicitly states the facility exists.
/// * `false` — a cited source explicitly states it is absent or
///   unavailable (rare).
/// * `null`  — unknown; the UI shows "যাচাই বাকি" (verification
///   pending). Facilities are never invented.
///
/// Unofficial guide sites with templated facility lists and user
/// reviews were deliberately NOT counted as verification. Every
/// station entry carries its sources (title + URL + access date +
/// note) so any claim can be re-checked.
///
/// Note: this model is intentionally named
/// [VerifiedStationFacilities] to avoid clashing with the older
/// curated `StationFacilities` in `station_guide.dart`. The verified
/// card supersedes that curated section; see
/// `station_board_screen.dart`.
library;

/// The seven facility categories tracked for every station, in
/// display order. Keys match the JSON asset exactly.
const List<String> kFacilityCategories = [
  'waiting_room',
  'toilet',
  'ticket_counter',
  'food',
  'prayer_room',
  'atm',
  'parking',
];

/// AppStrings key for a facility category label.
String facilityLabelKey(String category) => switch (category) {
      'waiting_room' => 'facility_waiting_room',
      'toilet' => 'facility_toilet',
      'ticket_counter' => 'facility_ticket_counter',
      'food' => 'facility_food',
      'prayer_room' => 'facility_prayer_room',
      'atm' => 'facility_atm',
      'parking' => 'facility_parking',
      _ => 'facility_unverified',
    };

/// One verifiable source behind a station's facility claims.
class FacilitySource {
  const FacilitySource({
    required this.title,
    required this.url,
    required this.accessed,
    required this.note,
  });

  final String title;
  final String url;

  /// ISO date the source was accessed (e.g. '2026-12-03').
  final String accessed;

  /// Short note stating exactly what the source does/does not prove.
  final String note;

  factory FacilitySource.fromJson(Map<String, dynamic> json) =>
      FacilitySource(
        title: json['title'] as String? ?? '',
        url: json['url'] as String? ?? '',
        accessed: json['accessed'] as String? ?? '',
        note: json['note'] as String? ?? '',
      );
}

/// Verified facilities for one station (keyed by station slug).
class VerifiedStationFacilities {
  const VerifiedStationFacilities({
    required this.slug,
    required this.nameEn,
    required this.facilities,
    required this.sources,
  });

  final String slug;
  final String nameEn;

  /// Category -> true / false / null (unknown). Always contains all
  /// seven [kFacilityCategories]; missing keys parse as null.
  final Map<String, bool?> facilities;

  final List<FacilitySource> sources;

  bool? operator [](String category) => facilities[category];

  /// Categories verified present (true).
  List<String> get verified =>
      kFacilityCategories.where((c) => facilities[c] == true).toList();

  /// Categories verified absent/unavailable (false).
  List<String> get unavailable =>
      kFacilityCategories.where((c) => facilities[c] == false).toList();

  /// Categories still unknown (null) — shown as verification pending.
  List<String> get pending =>
      kFacilityCategories.where((c) => facilities[c] == null).toList();

  /// True when at least one category is verified (true or false).
  bool get hasVerifiedData => verified.isNotEmpty || unavailable.isNotEmpty;

  factory VerifiedStationFacilities.fromJson(
    String slug,
    Map<String, dynamic> json,
  ) {
    final raw = json['facilities'];
    final facilities = <String, bool?>{};
    for (final category in kFacilityCategories) {
      final value = raw is Map ? raw[category] : null;
      facilities[category] = value is bool ? value : null;
    }
    final rawSources = json['sources'];
    final sources = <FacilitySource>[];
    if (rawSources is List) {
      for (final entry in rawSources) {
        if (entry is Map<String, dynamic>) {
          sources.add(FacilitySource.fromJson(entry));
        } else if (entry is Map) {
          sources.add(
            FacilitySource.fromJson(entry.cast<String, dynamic>()),
          );
        }
      }
    }
    return VerifiedStationFacilities(
      slug: slug,
      nameEn: json['name_en'] as String? ?? '',
      facilities: facilities,
      sources: sources,
    );
  }
}
