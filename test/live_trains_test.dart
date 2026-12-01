import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:train_tracker_bd/map/estimated_position.dart';
import 'package:train_tracker_bd/models/journey.dart';
import 'package:train_tracker_bd/models/live_report.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/services/live_trains_service.dart';

TrainStop _stop({
  required int id,
  required int sequence,
  String? arrival,
  String? departure,
  double? distanceKm,
  double? lat,
  double? lng,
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
    dayOffset: 0,
  );
}

TrainSummary _train(String slug, Station? destination) => TrainSummary(
      id: 1,
      slug: slug,
      trainNumber: '705',
      nameEn: 'Ekota Express',
      nameBn: 'একতা এক্সপ্রেস',
      destination: destination,
      scheduleAvailable: true,
    );

void main() {
  final date = DateTime(2026, 12, 1);
  final now = DateTime(2026, 12, 1, 12, 0);

  List<TrainStop> twoStops() => [
        _stop(
          id: 1,
          sequence: 1,
          departure: '10:15:00',
          distanceKm: 0,
          lat: 23.73,
          lng: 90.40,
        ),
        _stop(
          id: 2,
          sequence: 2,
          arrival: '16:00:00',
          departure: '16:05:00',
          distanceKm: 200,
          lat: 24.90,
          lng: 88.90,
        ),
        _stop(
          id: 3,
          sequence: 3,
          arrival: '21:00:00',
          distanceKm: 400,
          lat: 26.0,
          lng: 88.6,
        ),
      ];

  RunningTrain runningTrain() => RunningTrain(
        detail: TrainDetail(
          train: _train('ekota-express', null),
          stops: twoStops(),
          fares: const [],
          scheduleAvailable: true,
        ),
        journeyDate: date,
      );

  group('bearingBetween', () {
    test('north is 0, east is 90', () {
      expect(bearingBetween(const LatLng(23, 90), const LatLng(24, 90)), 0);
      expect(bearingBetween(const LatLng(23, 90), const LatLng(23, 91)),
          closeTo(90, 0.5));
    });

    test('south-west is between 180 and 270', () {
      final bearing =
          bearingBetween(const LatLng(24, 91), const LatLng(23, 90));
      expect(bearing, greaterThan(180));
      expect(bearing, lessThan(270));
    });
  });

  group('buildLiveTrainRows', () {
    test('no reports: estimate-only rows, no delay, no speed', () {
      final rows = buildLiveTrainRows(
        running: [runningTrain()],
        reports: const [],
        now: now,
      );
      expect(rows.length, 1);
      final row = rows.first;
      expect(row.isLive, isFalse);
      expect(row.delayMinutes, isNull);
      expect(row.speedKmh, isNull);
      expect(row.isLate, isFalse);
      expect(row.isOnTime, isFalse);
      // Mid-leg estimate between Dhaka and Santahar coordinates.
      expect(row.position, isNotNull);
      expect(row.bearingDegrees, isNotNull);
    });

    test('live report: live flag, position and speed from the report',
        () {
      final report = LiveReport(
        train: _train('ekota-express', null),
        position: LivePosition(
          lat: 24.5,
          lng: 89.5,
          speedKmh: 62,
          reportedAt: now,
          expiresAt: now.add(const Duration(minutes: 10)),
        ),
      );
      final rows = buildLiveTrainRows(
        running: [runningTrain()],
        reports: [report],
        now: now,
      );
      expect(rows.length, 1);
      final row = rows.first;
      expect(row.isLive, isTrue);
      expect(row.position, const LatLng(24.5, 89.5));
      expect(row.speedKmh, 62);
    });

    test('expired report is ignored', () {
      final report = LiveReport(
        train: _train('ekota-express', null),
        position: LivePosition(
          lat: 24.5,
          lng: 89.5,
          speedKmh: 62,
          reportedAt: now.subtract(const Duration(minutes: 20)),
          expiresAt: now.subtract(const Duration(minutes: 10)),
        ),
      );
      final rows = buildLiveTrainRows(
        running: [runningTrain()],
        reports: [report],
        now: now,
      );
      expect(rows.first.isLive, isFalse);
    });

    test('no coordinates anywhere: position is null, row still listed',
        () {
      final stops = [
        _stop(id: 1, sequence: 1, departure: '10:15:00'),
        _stop(id: 2, sequence: 2, arrival: '21:00:00'),
      ];
      final rows = buildLiveTrainRows(
        running: [
          RunningTrain(
            detail: TrainDetail(
              train: _train('no-coords', null),
              stops: stops,
              fares: const [],
              scheduleAvailable: true,
            ),
            journeyDate: date,
          ),
        ],
        reports: const [],
        now: now,
      );
      expect(rows.length, 1);
      expect(rows.first.position, isNull);
      expect(rows.first.bearingDegrees, isNull);
    });

    test('up detection: destination Dhaka', () {
      final dhaka = Station(
        id: 99,
        slug: 'dhaka',
        nameEn: 'Dhaka',
        nameBn: 'ঢাকা',
        lat: 23.73,
        lng: 90.40,
      );
      final rows = buildLiveTrainRows(
        running: [
          RunningTrain(
            detail: TrainDetail(
              train: _train('up-train', dhaka),
              stops: twoStops(),
              fares: const [],
              scheduleAvailable: true,
            ),
            journeyDate: date,
          ),
        ],
        reports: const [],
        now: now,
      );
      expect(rows.first.isUpToDhaka, isTrue);
    });
  });
}
