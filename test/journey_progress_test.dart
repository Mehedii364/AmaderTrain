import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/journey.dart';
import 'package:train_tracker_bd/models/live_report.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';

TrainStop _stop({
  required int id,
  required int sequence,
  String? arrival,
  String? departure,
  double? distanceKm,
  int dayOffset = 0,
}) {
  return TrainStop(
    station: Station(id: id, slug: 'station-$id', nameEn: 'Station $id', nameBn: ''),
    stopSequence: sequence,
    arrivalTime: arrival,
    departureTime: departure,
    distanceKm: distanceKm,
    dayOffset: dayOffset,
  );
}

void main() {
  group('parseTimetableTime', () {
    test('parses HH:mm:ss', () {
      expect(
        parseTimetableTime('08:30:00'),
        const Duration(hours: 8, minutes: 30),
      );
    });

    test('returns null for missing or malformed input', () {
      expect(parseTimetableTime(null), isNull);
      expect(parseTimetableTime(''), isNull);
      expect(parseTimetableTime('not-a-time'), isNull);
    });
  });

  group('JourneyProgress.compute', () {
    final stops = [
      _stop(id: 1, sequence: 1, departure: '08:00:00', distanceKm: 0),
      _stop(
        id: 2,
        sequence: 2,
        arrival: '09:00:00',
        departure: '09:05:00',
        distanceKm: 50,
      ),
      _stop(id: 3, sequence: 3, arrival: '10:00:00', distanceKm: 100),
    ];
    final journeyDate = DateTime(2026, 12, 1);

    test('not started before first departure', () {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 7, 30),
      );
      expect(progress.isNotStarted, isTrue);
      expect(progress.nextStopIndex, 0);
      expect(progress.progressFraction, 0);
      expect(progress.delayMinutes, isNull);
      expect(progress.hasLiveData, isFalse);
    });

    test('mid-journey: last passed + next stop + distance fraction', () {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      expect(progress.lastPassedIndex, 1);
      expect(progress.nextStopIndex, 2);
      expect(progress.progressFraction, closeTo(0.5, 0.001));
      expect(progress.distanceCoveredKm, 50);
      expect(progress.totalDistanceKm, 100);
    });

    test('finished after final arrival', () {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 10, 30),
      );
      expect(progress.isFinished, isTrue);
      expect(progress.nextStopIndex, isNull);
      expect(progress.progressFraction, 1.0);
    });

    test('live report produces an expected arrival and delay', () {
      // Train departed stop 2 at 09:05 (50 km). At 09:30 a report says
      // speed 50 km/h; remaining 50 km to stop 3 (scheduled 10:00).
      // ETA = 09:30 + 60 min = 10:30 -> delay +30 min.
      final live = LivePosition(
        lat: 23.8,
        lng: 90.4,
        speedKmh: 50,
        reportedAt: DateTime(2026, 12, 1, 9, 30),
        expiresAt: DateTime(2026, 12, 1, 9, 40),
        isUserReported: true,
      );
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
        live: live,
      );
      expect(progress.hasLiveData, isTrue);
      expect(progress.expectedArrivalNextStop, DateTime(2026, 12, 1, 10, 30));
      expect(progress.delayMinutes, 30);
    });

    test('expired live report is ignored', () {
      final live = LivePosition(
        lat: 23.8,
        lng: 90.4,
        speedKmh: 50,
        reportedAt: DateTime(2026, 12, 1, 9, 0),
        expiresAt: DateTime(2026, 12, 1, 9, 10),
        isUserReported: true,
      );
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
        live: live,
      );
      expect(progress.hasLiveData, isFalse);
      expect(progress.delayMinutes, isNull);
    });
  });

  group('haversineKm', () {
    test('Dhaka to Chattogram is roughly 213 km', () {
      final distance = haversineKm(23.81, 90.41, 22.36, 91.78);
      expect(distance, greaterThan(200));
      expect(distance, lessThan(230));
    });

    test('same point is zero', () {
      expect(haversineKm(23.8, 90.4, 23.8, 90.4), 0);
    });
  });
}
