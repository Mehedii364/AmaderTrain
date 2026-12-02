import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/map/ride_motion.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';

TrainStop _stop({
  required int id,
  String? arrival,
  String? departure,
  double? distanceKm,
}) {
  return TrainStop(
    station: Station(id: id, slug: 'station-$id', nameEn: 'Station $id', nameBn: ''),
    stopSequence: id,
    arrivalTime: arrival,
    departureTime: departure,
    distanceKm: distanceKm,
  );
}

void main() {
  final journeyDate = DateTime(2026, 12, 2);
  DateTime at(int hour, int minute) => DateTime(2026, 12, 2, hour, minute);

  // Dhaka 08:00 -> Bhairab 09:00/09:05 -> Chattogram 11:05.
  final stops = [
    _stop(id: 1, departure: '08:00:00', distanceKm: 0),
    _stop(id: 2, arrival: '09:00:00', departure: '09:05:00', distanceKm: 60),
    _stop(id: 3, arrival: '11:05:00', distanceKm: 180),
  ];

  group('computeRideMotion phases', () {
    test('before first departure: not started, standing at origin', () {
      final m = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(7, 30),
      );
      expect(m.phase, RidePhase.notStarted);
      expect(m.routeFraction, 0);
      expect(m.targetSpeedKmh, 0);
      expect(m.atStationIndex, 0);
    });

    test('mid-segment: running, fraction between the two stops', () {
      final m = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(8, 30),
      );
      expect(m.phase, RidePhase.running);
      expect(m.fromStopIndex, 0);
      expect(m.nextStopIndex, 1);
      // Halfway in time through a 60 km segment of a 180 km route:
      // smootherstep(0.5) = 0.5, so fraction = (60/180) * 0.5.
      expect(m.routeFraction, closeTo(1 / 6, 0.001));
      expect(m.distanceToNextKm, closeTo(30, 0.5));
    });

    test('speed profile: slow near platforms, fast mid-segment', () {
      final early = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(8, 3),
      );
      final mid = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(8, 30),
      );
      final late = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(8, 57),
      );
      // Segment average is 60 km/h; profile peaks at 1.875x.
      expect(mid.targetSpeedKmh, closeTo(112.5, 2));
      expect(early.targetSpeedKmh, lessThan(mid.targetSpeedKmh));
      expect(late.targetSpeedKmh, lessThan(mid.targetSpeedKmh));
      expect(early.targetSpeedKmh, greaterThan(0));
      expect(late.targetSpeedKmh, greaterThan(0));
    });

    test('during dwell: standing at the station, speed zero', () {
      final m = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(9, 2),
      );
      expect(m.phase, RidePhase.dwelling);
      expect(m.atStationIndex, 1);
      expect(m.targetSpeedKmh, 0);
      expect(m.routeFraction, closeTo(60 / 180, 0.001));
      expect(m.distanceToNextKm, 120);
    });

    test('after final arrival: finished', () {
      final m = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(12, 0),
      );
      expect(m.phase, RidePhase.finished);
      expect(m.routeFraction, 1);
      expect(m.targetSpeedKmh, 0);
    });

    test('live delay shifts the train behind its schedule', () {
      final onTime = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(8, 30),
      );
      final delayed = computeRideMotion(
        stops: stops,
        journeyDate: journeyDate,
        now: at(8, 30),
        liveDelayMinutes: 20,
      );
      expect(delayed.routeFraction, lessThan(onTime.routeFraction));
      expect(delayed.phase, RidePhase.running);
    });

    test('stops without distances still move (index spacing)', () {
      final noDistance = [
        _stop(id: 1, departure: '08:00:00'),
        _stop(id: 2, arrival: '09:00:00', departure: '09:05:00'),
        _stop(id: 3, arrival: '10:00:00'),
      ];
      final m = computeRideMotion(
        stops: noDistance,
        journeyDate: journeyDate,
        now: at(8, 30),
      );
      expect(m.phase, RidePhase.running);
      expect(m.routeFraction, closeTo(0.25, 0.001));
      expect(m.distanceToNextKm, isNull);
      expect(m.targetSpeedKmh, greaterThan(0));
    });

    test('empty stops are safe', () {
      final m = computeRideMotion(
        stops: const [],
        journeyDate: journeyDate,
        now: at(8, 30),
      );
      expect(m.phase, RidePhase.notStarted);
      expect(m.routeFraction, 0);
    });
  });

  group('stopRouteFractions', () {
    test('distance-based when all stops carry distances', () {
      expect(stopRouteFractions(stops), [0, closeTo(1 / 3, 0.001), 1]);
    });

    test('index-based otherwise, always monotonic', () {
      final noDistance = [
        _stop(id: 1, departure: '08:00:00'),
        _stop(id: 2, arrival: '09:00:00'),
        _stop(id: 3, arrival: '10:00:00'),
        _stop(id: 4, arrival: '11:00:00'),
      ];
      final fractions = stopRouteFractions(noDistance);
      expect(fractions.first, 0);
      expect(fractions.last, 1);
      for (var i = 1; i < fractions.length; i++) {
        expect(fractions[i], greaterThanOrEqualTo(fractions[i - 1]));
      }
    });
  });

  group('smootherStep profile', () {
    test('endpoints and midpoint', () {
      expect(smootherStep(0), 0);
      expect(smootherStep(1), 1);
      expect(smootherStep(0.5), closeTo(0.5, 0.0001));
      expect(smootherStepDerivative(0), 0);
      expect(smootherStepDerivative(1), 0);
      expect(smootherStepDerivative(0.5), closeTo(1.875, 0.0001));
    });

    test('position is monotonic across a segment', () {
      var previous = -1.0;
      for (var i = 0; i <= 20; i++) {
        final value = smootherStep(i / 20);
        expect(value, greaterThanOrEqualTo(previous));
        previous = value;
      }
    });
  });

  group('SpeedSmoother', () {
    test('accelerates gently and brakes firmer, never overshoots', () {
      final smoother = SpeedSmoother();
      expect(smoother.advance(1, 60), closeTo(5.5, 0.001));
      expect(smoother.advance(10, 60), closeTo(60, 0.001));
      expect(smoother.advance(1, 0), closeTo(51, 0.001));
      expect(smoother.advance(10, 0), 0);
    });

    test('zero or negative dt leaves speed unchanged', () {
      final smoother = SpeedSmoother()..reset(40);
      expect(smoother.advance(0, 90), 40);
      expect(smoother.advance(-1, 90), 40);
    });
  });

  group('track curve and vehicle poses', () {
    test('lateral offset stays bounded', () {
      for (var d = 0.0; d < 20000; d += 37) {
        expect(trackLateralAt(d).abs(), lessThanOrEqualTo(20.5));
      }
    });

    test('coaches articulate: poses step back along the track', () {
      final loco = vehiclePose(headDistanceMeters: 5000, vehicleIndex: 0);
      final coach1 = vehiclePose(headDistanceMeters: 5000, vehicleIndex: 1);
      final coach5 = vehiclePose(headDistanceMeters: 5000, vehicleIndex: 5);
      expect(coach1.distanceMeters, loco.distanceMeters - 24);
      expect(coach5.distanceMeters, loco.distanceMeters - 120);
      // On a curve the lateral offsets differ per coach.
      final laterals = {
        for (var i = 0; i < 8; i++)
          vehiclePose(headDistanceMeters: 5000, vehicleIndex: i)
              .lateralMeters
              .toStringAsFixed(2),
      };
      expect(laterals.length, greaterThan(1));
    });

    test('scene route length uses real distance when known', () {
      expect(sceneRouteLengthMeters(stops), 180000);
      final noDistance = [
        _stop(id: 1, departure: '08:00:00'),
        _stop(id: 2, arrival: '09:00:00'),
      ];
      expect(sceneRouteLengthMeters(noDistance), 8000);
    });
  });
}
