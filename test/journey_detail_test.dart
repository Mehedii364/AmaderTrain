import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/journey.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';

TrainStop _stop({
  required int id,
  required int sequence,
  double? distanceKm,
}) {
  return TrainStop(
    station: Station(id: id, slug: 'station-$id', nameEn: 'Station $id', nameBn: ''),
    stopSequence: sequence,
    distanceKm: distanceKm,
  );
}

void main() {
  group('distanceToNextKm', () {
    final stops = [
      _stop(id: 1, sequence: 1, distanceKm: 0),
      _stop(id: 2, sequence: 2, distanceKm: 60),
      _stop(id: 3, sequence: 3, distanceKm: 150),
    ];

    test('distance from the last passed stop to the next stop', () {
      expect(distanceToNextKm(stops, 0, 1), 60);
      expect(distanceToNextKm(stops, 1, 2), 90);
    });

    test('from the start of the journey', () {
      expect(distanceToNextKm(stops, null, 0), 0);
    });

    test('null when the journey is finished', () {
      expect(distanceToNextKm(stops, 2, null), isNull);
    });

    test('null when the timetable has no distances (never invented)', () {
      final noDistances = [
        _stop(id: 1, sequence: 1),
        _stop(id: 2, sequence: 2),
      ];
      expect(distanceToNextKm(noDistances, 0, 1), isNull);
      expect(distanceToNextKm(noDistances, null, 0), isNull);
    });
  });

  group('remainingDistanceKm', () {
    test('total minus covered', () {
      final progress = JourneyProgress(
        stops: const [],
        now: DateTime(2026, 12, 1),
        progressFraction: 0.4,
        distanceCoveredKm: 60,
        totalDistanceKm: 150,
      );
      expect(remainingDistanceKm(progress), 90);
    });

    test('null when the timetable has no total distance', () {
      final progress = JourneyProgress(
        stops: const [],
        now: DateTime(2026, 12, 1),
        progressFraction: 0.4,
      );
      expect(remainingDistanceKm(progress), isNull);
    });
  });
}
