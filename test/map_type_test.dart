import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:train_tracker_bd/map/map_type.dart';
import 'package:train_tracker_bd/providers/app_state.dart';

void main() {
  group('MapType tile templates', () {
    test('standard uses OpenStreetMap, no subdomains, no overlay', () {
      expect(
        MapType.standard.tileUrlTemplate,
        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      );
      expect(MapType.standard.overlayUrlTemplate, isNull);
      expect(MapType.standard.subdomains, isEmpty);
      expect(MapType.standard.attributionKey, 'osm_attribution');
      expect(MapType.standard.labelKey, 'map_standard');
    });

    test('satellite uses Esri World Imagery with Esri attribution', () {
      expect(
        MapType.satellite.tileUrlTemplate,
        contains('server.arcgisonline.com'),
      );
      expect(
        MapType.satellite.tileUrlTemplate,
        contains('World_Imagery'),
      );
      // Esri tiles are addressed {z}/{y}/{x}, not {z}/{x}/{y}.
      expect(MapType.satellite.tileUrlTemplate, contains('{z}/{y}/{x}'));
      expect(MapType.satellite.overlayUrlTemplate, isNull);
      expect(MapType.satellite.attributionKey, 'esri_attribution');
      expect(MapType.satellite.labelKey, 'map_satellite');
    });

    test('hybrid is satellite plus the Esri reference label overlay', () {
      expect(
        MapType.hybrid.tileUrlTemplate,
        MapType.satellite.tileUrlTemplate,
      );
      expect(MapType.hybrid.overlayUrlTemplate, isNotNull);
      expect(
        MapType.hybrid.overlayUrlTemplate,
        contains('World_Boundaries_and_Places'),
      );
      expect(MapType.hybrid.attributionKey, 'esri_attribution');
      expect(MapType.hybrid.labelKey, 'map_hybrid');
    });

    test('terrain uses OpenTopoMap with a/b/c subdomains', () {
      expect(
        MapType.terrain.tileUrlTemplate,
        contains('tile.opentopomap.org'),
      );
      expect(MapType.terrain.subdomains, ['a', 'b', 'c']);
      expect(MapType.terrain.attributionKey, 'opentopomap_attribution');
      expect(MapType.terrain.labelKey, 'map_terrain');
    });

    test('all five styles have distinct templates and labels', () {
      expect(MapType.values.length, 5);
      expect(
        MapType.values.map((t) => t.tileUrlTemplate).toSet().length,
        4, // hybrid shares the satellite base layer
      );
      expect(
        MapType.values.map((t) => t.labelKey).toSet().length,
        5,
      );
      expect(
        MapType.values.map((t) => t.storageKey).toSet().length,
        5,
      );
    });
  });

  group('MapType.fromStorage', () {
    test('round-trips every style through its storage key', () {
      for (final type in MapType.values) {
        expect(MapType.fromStorage(type.storageKey), type);
      }
    });

    test('unknown or missing values fall back to dark (concept default)',
        () {
      expect(MapType.fromStorage(null), MapType.dark);
      expect(MapType.fromStorage(''), MapType.dark);
      expect(MapType.fromStorage('nasa'), MapType.dark);
      expect(MapType.fromStorage('standard'), MapType.standard);
      expect(MapType.dark.attributionKey, 'carto_attribution');
      expect(MapType.dark.labelKey, 'map_dark');
      expect(MapType.dark.subdomains, const ['a', 'b', 'c', 'd']);
    });
  });

  group('AppState map-type preference', () {
    test('default map type is dark (concept design)', () async {
      SharedPreferences.setMockInitialValues({});
      final state = await AppState.load();
      expect(state.mapType, MapType.dark);
    });

    test('setMapType persists and survives reload', () async {
      SharedPreferences.setMockInitialValues({});
      final state = await AppState.load();
      await state.setMapType(MapType.satellite);
      expect(state.mapType, MapType.satellite);
      final reloaded = await AppState.load();
      expect(reloaded.mapType, MapType.satellite);
    });
  });
}
