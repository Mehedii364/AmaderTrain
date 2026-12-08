import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:train_tracker_bd/map/map_layers.dart';

void main() {
  group('MapLayers.fromJson', () {
    test('parses rail lines, bridges, crossings, stations, stats', () {
      final layers = MapLayers.fromJson(jsonDecode('''
      {
        "stats": {"stations": 527, "crossings": 2},
        "railLines": [
          {"usage": "main", "km": 10.5, "pts": [[23.8, 90.4], [23.9, 90.5]]},
          {"usage": "branch", "km": 1.0, "pts": [[23.8, 90.4]]}
        ],
        "roads": [
          {"ref": "N1", "name": "Dhaka-Chattogram", "class": "trunk",
           "pts": [[23.7, 90.4], [22.3, 91.8]]}
        ],
        "bridges": [
          {"id": "major-1", "nameEn": "Jamuna Rail Bridge",
           "nameBn": "যমুনা রেল সেতু", "riverBn": "যমুনা",
           "riverEn": "Jamuna", "lat": 24.4, "lng": 89.77,
           "pts": [[24.4, 89.7], [24.4, 89.8]], "lengthM": 4800,
           "openedYear": 2025, "major": true, "confidence": "verified"},
          {"id": "osm-9", "nameEn": "", "nameBn": "", "lat": null, "lng": 90.0}
        ],
        "crossings": [[23.85, 90.42, 7], [23.86, 90.43, 0]],
        "stations": [
          {"id": 123, "districtEn": "Dhaka", "districtBn": "ঢাকা",
           "junction": false, "confidence": "high"},
          {"id": 55, "districtEn": "Sirajganj", "districtBn": "সিরাজগঞ্জ",
           "junction": true, "confidence": "high"}
        ]
      }
      ''') as Map<String, dynamic>);

      expect(layers.railLines, hasLength(1)); // 1-point line dropped
      expect(layers.roads, hasLength(1));
      expect(layers.bridges, hasLength(1)); // null-lat bridge dropped
      expect(layers.bridges.single.major, isTrue);
      expect(layers.bridges.single.nameFor('bn'), 'যমুনা রেল সেতু');
      expect(layers.crossings, hasLength(2));
      expect(layers.crossings.first.hasBarrier, isTrue);
      expect(layers.crossings.first.hasBell, isTrue);
      expect(layers.crossings.first.hasLights, isTrue);
      expect(layers.crossings.last.hasBarrier, isFalse);
      expect(layers.stationMeta[55]?.junction, isTrue);
      expect(layers.stationMeta[123]?.districtFor('bn'), 'ঢাকা');
      expect(layers.stats['stations'], 527);
    });

    test('empty json yields empty layers, never throws', () {
      final layers = MapLayers.fromJson(const {});
      expect(layers.railLines, isEmpty);
      expect(layers.bridges, isEmpty);
      expect(layers.crossings, isEmpty);
      expect(layers.stationMeta, isEmpty);
    });

    test('crossingsNear returns only crossings close to the route', () {
      final layers = MapLayers.fromJson(jsonDecode('''
      {"crossings": [[23.8501, 90.4201, 1], [24.5, 89.0, 1]]}
      ''') as Map<String, dynamic>);
      final route = [const LatLng(23.85, 90.42), const LatLng(23.86, 90.43)];
      final near = layers.crossingsNear(route);
      expect(near, hasLength(1));
      expect(near.single.hasBarrier, isTrue);
    });

    test('bridgesNear finds bridges on the route', () {
      final layers = MapLayers.fromJson(jsonDecode('''
      {"bridges": [
        {"id": "b1", "nameEn": "B", "nameBn": "", "lat": 23.855, "lng": 90.425},
        {"id": "b2", "nameEn": "Far", "nameBn": "", "lat": 25.0, "lng": 89.0}
      ]}
      ''') as Map<String, dynamic>);
      final route = [const LatLng(23.85, 90.42), const LatLng(23.86, 90.43)];
      expect(layers.bridgesNear(route), hasLength(1));
    });
  });
}
