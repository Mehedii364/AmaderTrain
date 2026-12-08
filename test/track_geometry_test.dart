import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/map/track_geometry.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';

Station _station(int id, double lat, double lng) => Station(
      id: id,
      slug: 'station-$id',
      nameEn: 'Station $id',
      nameBn: 'স্টেশন $id',
      lat: lat,
      lng: lng,
    );

TrainStop _stop(int id, double lat, double lng, {double? km}) => TrainStop(
      station: _station(id, lat, lng),
      stopSequence: id,
      distanceKm: km,
    );

TrackGeometry _geometry() => TrackGeometry.fromJson(<String, dynamic>{
      'stations': <String, dynamic>{
        '1': <double>[23.70, 90.40],
        '2': <double>[23.80, 90.41],
        '3': <double>[23.90, 90.42],
      },
      'pairs': <String, dynamic>{
        // 1 -> 2 bends east through a midpoint.
        '1-2': <List<double>>[
          <double>[23.70, 90.40],
          <double>[23.75, 90.45],
          <double>[23.80, 90.41],
        ],
        '2-3': <List<double>>[
          <double>[23.80, 90.41],
          <double>[23.90, 90.42],
        ],
      },
    });

void main() {
  group('TrackGeometry.segmentBetween', () {
    test('orients the polyline in travel direction', () {
      final geometry = _geometry();
      final forward = geometry.segmentBetween(1, 2)!;
      expect(forward.first.latitude, 23.70);
      expect(forward.last.latitude, 23.80);
      final backward = geometry.segmentBetween(2, 1)!;
      expect(backward.first.latitude, 23.80);
      expect(backward.last.latitude, 23.70);
      expect(backward[1].longitude, 90.45);
    });

    test('returns null for unknown pairs and same-station', () {
      final geometry = _geometry();
      expect(geometry.segmentBetween(1, 3), isNull);
      expect(geometry.segmentBetween(2, 2), isNull);
    });
  });

  group('assembleTrack', () {
    test('joins routed segments at shared station points', () {
      final stops = [
        _stop(1, 23.70, 90.40, km: 0),
        _stop(2, 23.80, 90.41, km: 12),
        _stop(3, 23.90, 90.42, km: 24),
      ];
      final track = assembleTrack(stops, _geometry());
      expect(track.isUsable, isTrue);
      expect(track.fallbackSegments, 0);
      // 3 points (1-2) + 1 new point (2-3, junction shared).
      expect(track.points.length, 4);
      expect(track.stopPointIndex, <int?>[0, 2, 3]);
      expect(track.points[1].longitude, 90.45);
    });

    test('falls back to a straight segment without geometry', () {
      final stops = [
        _stop(1, 23.70, 90.40, km: 0),
        _stop(9, 23.85, 90.50, km: 20),
        _stop(3, 23.90, 90.42, km: 24),
      ];
      final track = assembleTrack(stops, _geometry());
      expect(track.fallbackSegments, 2);
      expect(track.points.length, 3);
      expect(track.stopPointIndex, <int?>[0, 1, 2]);
    });

    test('works with null geometry (asset missing)', () {
      final stops = [
        _stop(1, 23.70, 90.40),
        _stop(2, 23.80, 90.41),
      ];
      final track = assembleTrack(stops, null);
      expect(track.isUsable, isTrue);
      expect(track.fallbackSegments, 1);
    });

    test('skips stops without coordinates', () {
      final stops = [
        _stop(1, 23.70, 90.40, km: 0),
        const TrainStop(
          station: Station(
            id: 7,
            slug: 'station-7',
            nameEn: 'Station 7',
            nameBn: 'স্টেশন 7',
          ),
          stopSequence: 7,
        ),
        _stop(2, 23.80, 90.41, km: 12),
      ];
      final track = assembleTrack(stops, _geometry());
      expect(track.stopPointIndex[1], isNull);
      expect(track.stopPointIndex[2], 2);
      expect(track.fallbackSegments, 0);
    });
  });

  group('pointAlongTrack', () {
    test('follows the bend instead of the chord', () {
      final stops = [
        _stop(1, 23.70, 90.40, km: 0),
        _stop(2, 23.80, 90.41, km: 12),
      ];
      final track = assembleTrack(stops, _geometry());
      final mid = pointAlongTrack(track, 0, 2, 0.5)!;
      // The routed midpoint bulges east to lng 90.45; the straight
      // chord midpoint would sit at lng 90.405.
      expect(mid.longitude, greaterThan(90.42));
      expect(pointAlongTrack(track, 0, 2, 0)!.latitude, 23.70);
      expect(pointAlongTrack(track, 0, 2, 1)!.latitude, 23.80);
    });

    test('rejects unusable index ranges', () {
      final stops = [
        _stop(1, 23.70, 90.40),
        _stop(2, 23.80, 90.41),
      ];
      final track = assembleTrack(stops, _geometry());
      expect(pointAlongTrack(track, 2, 0, 0.5), isNull);
      expect(pointAlongTrack(track, 0, 99, 0.5), isNull);
    });
  });
}
