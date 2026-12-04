/// Map tile styles for the live map. Pure Dart (no Flutter imports),
/// unit-tested in test/map_type_test.dart.
///
/// All tile sources are free and need no API key. Attribution for the
/// active style is shown on the map (see `attributionKey`).
enum MapType {
  dark,
  standard,
  satellite,
  hybrid,
  terrain;

  /// Value stored in SharedPreferences (key `map_type`).
  String get storageKey => name;

  /// Default is the dark concept style (v2.14.0); an explicit
  /// stored choice always wins.
  static MapType fromStorage(String? value) => switch (value) {
        'standard' => MapType.standard,
        'satellite' => MapType.satellite,
        'hybrid' => MapType.hybrid,
        'terrain' => MapType.terrain,
        _ => MapType.dark,
      };

  /// Base tile URL template ({z}/{x}/{y} — Esri uses {z}/{y}/{x}).
  String get tileUrlTemplate => switch (this) {
        MapType.dark =>
          'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png',
        MapType.standard =>
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        MapType.satellite => MapType.esriImageryUrlTemplate,
        MapType.hybrid => MapType.esriImageryUrlTemplate,
        MapType.terrain =>
          'https://{s}.tile.opentopomap.org/{z}/{x}/{y}.png',
      };

  /// Label overlay for the hybrid style (satellite imagery + place
  /// names and boundaries). Null for the other styles.
  String? get overlayUrlTemplate => switch (this) {
        MapType.hybrid =>
          'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
        _ => null,
      };

  /// String key for the attribution shown on the map.
  String get attributionKey => switch (this) {
        MapType.dark => 'carto_attribution',
        MapType.standard => 'osm_attribution',
        MapType.satellite => 'esri_attribution',
        MapType.hybrid => 'esri_attribution',
        MapType.terrain => 'opentopomap_attribution',
      };

  /// String key for the switcher label.
  String get labelKey => switch (this) {
        MapType.dark => 'map_dark',
        MapType.standard => 'map_standard',
        MapType.satellite => 'map_satellite',
        MapType.hybrid => 'map_hybrid',
        MapType.terrain => 'map_terrain',
      };

  /// Tile-host subdomains ({s} in the template). Only OpenTopoMap
  /// needs them.
  List<String> get subdomains => switch (this) {
        MapType.dark => const ['a', 'b', 'c', 'd'],
        MapType.terrain => const ['a', 'b', 'c'],
        _ => const [],
      };

  /// Esri World Imagery (satellite). Free, no key needed.
  static const String esriImageryUrlTemplate =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
}
