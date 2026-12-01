import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:train_tracker_bd/map/estimated_position.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';

TrainStop _stop({
  required int id,
  required int sequence,
  String? arrival,
  String? departure,
  double? distanceKm,
  double? lat,
  double? lng,
  int dayOffset = 0,
}) {
  return TrainStop(
    station: Station(
      id: id,
      slug: 'station-$id',
      nameEn: 'Station $id',
      nameBn: '',
      lat: lat,
      lng: lng,
    ),
    stopSequence: sequence,
    arrivalTime: arrival,
    departureTime: departure,
    distanceKm: distanceKm,
    dayOffset: dayOffset,
  );
}

void main() {
  final date = DateTime(2026, 12, 1); // a Tuesday

  group('estimateTrainPosition', () {
    test('before departure: at the origin station', () {
      final stops = [
        _stop(id: 1, sequence: 1, departure: '08:00:00', distanceKm: 0,
            lat: 23.0, lng: 90.0),
        _stop(id: 2, sequence: 2, arrival: '10:00:00', distanceKm: 100,
            lat: 24.0, lng: 91.0),
      ];
      final pos = estimateTrainPosition(
        stops: stops,
        journeyDate: date,
        now: DateTime(2026, 12, 1, 7, 0),
      );
      expect(pos, const LatLng(23.0, 90.0));
    });

    test('mid-leg: interpolates halfway between two stops', () {
      final stops = [
        _stop(id: 1, sequence: 1, departure: '08:00:00', distanceKm: 0,
            lat: 23.0, lng: 90.0),
        _stop(id: 2, sequence: 2, arrival: '10:00:00', distanceKm: 100,
            lat: 24.0, lng: 91.0),
      ];
      final pos = estimateTrainPosition(
        stops: stops,
        journeyDate: date,
        now: DateTime(2026, 12, 1, 9, 0),
      );
      expect(pos, isNotNull);
      expect(pos!.latitude, closeTo(23.5, 0.001));
      expect(pos.longitude, closeTo(90.5, 0.001));
    });

    test('after the final arrival: at the destination station', () {
      final stops = [
        _stop(id: 1, sequence: 1, departure: '08:00:00', distanceKm: 0,
            lat: 23.0, lng: 90.0),
        _stop(id: 2, sequence: 2, arrival: '10:00:00', distanceKm: 100,
            lat: 24.0, lng: 91.0),
      ];
      final pos = estimateTrainPosition(
        stops: stops,
        journeyDate: date,
        now: DateTime(2026, 12, 1, 11, 0),
      );
      expect(pos, const LatLng(24.0, 91.0));
    });

    test('no coordinates anywhere: returns null, never a guess', () {
      final stops = [
        _stop(id: 1, sequence: 1, departure: '08:00:00', distanceKm: 0),
        _stop(id: 2, sequence: 2, arrival: '10:00:00', distanceKm: 100),
      ];
      expect(
        estimateTrainPosition(
          stops: stops,
          journeyDate: date,
          now: DateTime(2026, 12, 1, 9, 0),
        ),
        isNull,
      );
    });

    test('skips a coordinate-less middle stop when interpolating', () {
      // A (0 km, has coords) -> B (50 km, no coords) -> C (100 km, has
      // coords). At 09:30 the train is 25/55 through the B->C leg,
      // i.e. ~72.7 km along the route, so ~0.727 of the way A->C.
      final stops = [
        _stop(id: 1, sequence: 1, departure: '08:00:00', distanceKm: 0,
            lat: 23.0, lng: 90.0),
        _stop(id: 2, sequence: 2, arrival: '09:00:00',
            departure: '09:05:00', distanceKm: 50),
        _stop(id: 3, sequence: 3, arrival: '10:00:00', distanceKm: 100,
            lat: 24.0, lng: 91.0),
      ];
      final pos = estimateTrainPosition(
        stops: stops,
        journeyDate: date,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      expect(pos, isNotNull);
      expect(pos!.latitude, closeTo(23.727, 0.01));
      expect(pos.longitude, closeTo(90.727, 0.01));
    });

    test('no timetable times at all: at the origin', () {
      final stops = [
        _stop(id: 1, sequence: 1, distanceKm: 0, lat: 23.0, lng: 90.0),
        _stop(id: 2, sequence: 2, distanceKm: 100, lat: 24.0, lng: 91.0),
      ];
      // No times at all: no stop can be "passed", so this is the
      // not-started case — the origin.
      final pos = estimateTrainPosition(
        stops: stops,
        journeyDate: date,
        now: DateTime(2026, 12, 1, 9, 0),
      );
      expect(pos, const LatLng(23.0, 90.0));
    });

    test('empty stops: null', () {
      expect(
        estimateTrainPosition(
          stops: const [],
          journeyDate: date,
          now: DateTime(2026, 12, 1, 9, 0),
        ),
        isNull,
      );
    });
  });
}
