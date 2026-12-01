import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/station_alert.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/services/alert_service.dart';

TrainStop _stop({
  required int id,
  required int sequence,
  String? arrival,
  String? departure,
}) {
  return TrainStop(
    station: Station(id: id, slug: 'station-$id', nameEn: 'Station $id', nameBn: ''),
    stopSequence: sequence,
    arrivalTime: arrival,
    departureTime: departure,
  );
}

StationAlert _alert(String id, AlertTrigger trigger, {double? km, int? minutes}) {
  return StationAlert(
    id: id,
    trainSlug: 'subarna-express',
    trainNumber: '701',
    trainNameEn: 'Subarna Express',
    stationSlug: 'station-2',
    stationNameEn: 'Station 2',
    trigger: trigger,
    distanceKm: km,
    minutesBefore: minutes,
    createdAt: DateTime(2026, 12, 1),
  );
}

void main() {
  final stops = [
    _stop(id: 1, sequence: 1, departure: '08:00:00'),
    _stop(id: 2, sequence: 2, arrival: '10:00:00', departure: '10:05:00'),
    _stop(id: 3, sequence: 3, arrival: '12:00:00'),
  ];
  final journeyDate = DateTime(2026, 12, 1);

  Future<AlertService> _serviceWith(StationAlert alert) async {
    final service = AlertService();
    await service.addAlert(alert);
    return service;
  }

  group('AlertService.evaluate', () {
    test('arrival alert fires at the arrival time, not before', () async {
      final service = await _serviceWith(_alert('a1', AlertTrigger.onArrival));
      final early = await service.evaluate(
        trainSlug: 'subarna-express',
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 59),
      );
      expect(early, isEmpty);
      final onTime = await service.evaluate(
        trainSlug: 'subarna-express',
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 10, 0),
      );
      expect(onTime.length, 1);
      expect(onTime.first.trigger, AlertTrigger.onArrival);
      // Fires only once.
      final again = await service.evaluate(
        trainSlug: 'subarna-express',
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 10, 1),
      );
      expect(again, isEmpty);
    });

    test('departure alert fires at the departure time', () async {
      final service =
          await _serviceWith(_alert('a2', AlertTrigger.onDeparture));
      final early = await service.evaluate(
        trainSlug: 'subarna-express',
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 10, 4),
      );
      expect(early, isEmpty);
      final onTime = await service.evaluate(
        trainSlug: 'subarna-express',
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 10, 5),
      );
      expect(onTime.length, 1);
      expect(onTime.first.trigger, AlertTrigger.onDeparture);
    });

    test('pre-departure reminder fires N minutes before departure', () async {
      final service = await _serviceWith(
        _alert('a3', AlertTrigger.preDeparture, minutes: 30),
      );
      // Departure 10:05, reminder at 09:35.
      final early = await service.evaluate(
        trainSlug: 'subarna-express',
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 34),
      );
      expect(early, isEmpty);
      final onTime = await service.evaluate(
        trainSlug: 'subarna-express',
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 35),
      );
      expect(onTime.length, 1);
      expect(onTime.first.trigger, AlertTrigger.preDeparture);
      expect(onTime.first.minutesBefore, 30);
    });

    test('distance alert never fires without station coordinates', () async {
      final service = await _serviceWith(
        _alert('a4', AlertTrigger.distanceBefore, km: 10),
      );
      final fired = await service.evaluate(
        trainSlug: 'subarna-express',
        stops: stops,
        journeyDate: journeyDate,
        now: DateTime(2026, 12, 1, 9, 30),
      );
      expect(fired, isEmpty);
      expect(AlertService.canUseDistance(stops[1]), isFalse);
    });
  });
}
