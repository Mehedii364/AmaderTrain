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

    test('stop with unverified times does not block progress', () {
      // Station-merge stops can carry null arrival/departure times
      // (সময় যাচাই বাকি). Such a stop must be skipped, not treated
      // as a permanent "next stop".
      final withNullTimeStop = [
        _stop(id: 1, sequence: 1, departure: '08:00:00', distanceKm: 0),
        _stop(id: 2, sequence: 2, distanceKm: 25),
        _stop(
          id: 3,
          sequence: 3,
          arrival: '09:00:00',
          departure: '09:05:00',
          distanceKm: 50,
        ),
        _stop(id: 4, sequence: 4, arrival: '10:00:00', distanceKm: 100),
      ];
      final midJourney = JourneyProgress.compute(
        stops: withNullTimeStop,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      expect(midJourney.lastPassedIndex, 2);
      expect(midJourney.nextStopIndex, 3);
      expect(midJourney.progressFraction, closeTo(0.5, 0.001));

      final beforeNullStop = JourneyProgress.compute(
        stops: withNullTimeStop,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 8, 30),
      );
      expect(beforeNullStop.lastPassedIndex, 0);
      expect(beforeNullStop.nextStopIndex, 2);

      final finished = JourneyProgress.compute(
        stops: withNullTimeStop,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 10, 30),
      );
      expect(finished.isFinished, isTrue);
      expect(finished.progressFraction, 1.0);
    });
  });

  group('progress basis, segment speed and ETA (v2.18.0)', () {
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

    test('distance basis when stop distances are verified', () {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      expect(progressBasis(progress), ProgressBasis.distance);
      expect(progressPercent(progress), 50);
      expect(stopsCompleted(progress), (done: 2, total: 3));
    });

    test('stops basis when distances are missing', () {
      final noDistances = [
        _stop(id: 1, sequence: 1, departure: '08:00:00'),
        _stop(id: 2, sequence: 2, arrival: '09:00:00', departure: '09:05:00'),
        _stop(id: 3, sequence: 3, arrival: '10:00:00'),
      ];
      final progress = JourneyProgress.compute(
        stops: noDistances,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      expect(progressBasis(progress), ProgressBasis.stops);
      expect(progressPercent(progress), 67);
    });

    test('segment speed from timetable distance and running time', () {
      // Stop 2 (50 km, dep 09:05) -> stop 3 (100 km, arr 10:00):
      // 50 km in 55 min = 54.545... km/h.
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      final speed = segmentSpeedKmh(
        stops: stops,
        journeyDate: journeyDate,
        progress: progress,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      expect(speed, closeTo(54.55, 0.01));
    });

    test('segment speed is 0 while dwelling at the next stop', () {
      // At 09:02 the train has arrived at stop 2 (09:00) but not
      // yet departed (09:05). Progress still points at stop 2 as
      // the next stop because it has not departed it.
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 2),
      );
      expect(progress.nextStopIndex, 1);
      final speed = segmentSpeedKmh(
        stops: stops,
        journeyDate: journeyDate,
        progress: progress,
        now: DateTime(2026, 12, 1, 9, 2),
      );
      expect(speed, 0);
    });

    test('segment speed is null without verified distances', () {
      final noDistances = [
        _stop(id: 1, sequence: 1, departure: '08:00:00'),
        _stop(id: 2, sequence: 2, arrival: '09:00:00'),
      ];
      final progress = JourneyProgress.compute(
        stops: noDistances,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 8, 30),
      );
      expect(
        segmentSpeedKmh(
          stops: noDistances,
          journeyDate: journeyDate,
          progress: progress,
          now: DateTime(2026, 12, 1, 8, 30),
        ),
        isNull,
      );
    });

    test('ETA falls back to the timetable time without live data', () {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      expect(
        nextStopEta(
          stops: stops,
          journeyDate: journeyDate,
          progress: progress,
        ),
        DateTime(2026, 12, 1, 10, 0),
      );
      expect(etaIsLiveCorrected(progress), isFalse);
    });

    test('ETA uses the live-corrected time when a report exists', () {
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
      expect(
        nextStopEta(
          stops: stops,
          journeyDate: journeyDate,
          progress: progress,
        ),
        DateTime(2026, 12, 1, 10, 30),
      );
      expect(etaIsLiveCorrected(progress), isTrue);
    });

    test('ETA is null when the journey is finished', () {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 10, 30),
      );
      expect(
        nextStopEta(
          stops: stops,
          journeyDate: journeyDate,
          progress: progress,
        ),
        isNull,
      );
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
