import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/station_day.dart';
import 'package:train_tracker_bd/models/train.dart';

Station _station(int id) =>
    Station(id: id, slug: 'station-$id', nameEn: 'Station $id', nameBn: '');

TrainSummary _train({
  required int id,
  required String number,
  String? offDay,
}) {
  return TrainSummary(
    id: id,
    slug: 'train-$id',
    trainNumber: number,
    nameEn: 'Train $number',
    nameBn: '',
    offDay: offDay,
    scheduleAvailable: true,
  );
}

TrainStop _stopAt(
  int stationId, {
  String? arrival,
  String? departure,
  int dayOffset = 0,
}) {
  return TrainStop(
    station: _station(stationId),
    stopSequence: 2,
    arrivalTime: arrival,
    departureTime: departure,
    dayOffset: dayOffset,
  );
}

void main() {
  group('buildStationDayBoard', () {
    // 2026-12-08 is a Tuesday.
    final date = DateTime(2026, 12, 8);

    test('sorts running trains by time and flags off-day trains', () {
      final trains = [
        _train(id: 1, number: '701'),
        _train(id: 2, number: '703', offDay: 'Tuesday'),
        _train(id: 3, number: '705'),
      ];
      final stopsByTrain = <int, List<TrainStop>>{
        1: [_stopAt(9, arrival: '10:00:00', departure: '10:05:00')],
        2: [_stopAt(9, arrival: '08:00:00', departure: '08:05:00')],
        3: [_stopAt(9, arrival: '09:00:00', departure: '09:05:00')],
      };
      final board = buildStationDayBoard(
        trains: trains,
        stopsByTrain: stopsByTrain,
        stationId: 9,
        date: date,
      );
      expect(board.entries.length, 3);
      // Running first, in time order: 705 (09:05), 701 (10:05);
      // then the Tuesday off-day train 703, flagged.
      expect(board.entries[0].train.trainNumber, '705');
      expect(board.entries[1].train.trainNumber, '701');
      expect(board.entries[2].train.trainNumber, '703');
      expect(board.entries[2].runsOnDay, isFalse);
      expect(board.runningEntries.length, 2);
    });

    test('includes overnight trains arriving after midnight', () {
      // Journey starts Monday 2026-12-07; the stop has dayOffset 1
      // so it falls on Tuesday 2026-12-08 at 01:30.
      final trains = [_train(id: 1, number: '751')];
      final stopsByTrain = <int, List<TrainStop>>{
        1: [
          _stopAt(9, arrival: '01:30:00', departure: '01:35:00', dayOffset: 1),
        ],
      };
      final board = buildStationDayBoard(
        trains: trains,
        stopsByTrain: stopsByTrain,
        stationId: 9,
        date: date,
      );
      expect(board.entries.length, 1);
      expect(board.entries.single.journeyDate, DateTime(2026, 12, 7));
      expect(board.entries.single.arrivalAt, DateTime(2026, 12, 8, 1, 30));
      expect(board.entries.single.runsOnDay, isTrue);
    });

    test('off-day is checked against the journey start date', () {
      // Off day Monday: the overnight journey that would arrive
      // Tuesday never ran, so the entry is flagged not running.
      final trains = [_train(id: 1, number: '751', offDay: 'Monday')];
      final stopsByTrain = <int, List<TrainStop>>{
        1: [
          _stopAt(9, arrival: '01:30:00', departure: '01:35:00', dayOffset: 1),
        ],
      };
      final board = buildStationDayBoard(
        trains: trains,
        stopsByTrain: stopsByTrain,
        stationId: 9,
        date: date,
      );
      expect(board.entries.single.runsOnDay, isFalse);
    });

    test('keeps stops with unverified times, sorted last', () {
      final trains = [
        _train(id: 1, number: '701'),
        _train(id: 2, number: '703'),
      ];
      final stopsByTrain = <int, List<TrainStop>>{
        1: [_stopAt(9, arrival: '10:00:00', departure: '10:05:00')],
        2: [_stopAt(9)],
      };
      final board = buildStationDayBoard(
        trains: trains,
        stopsByTrain: stopsByTrain,
        stationId: 9,
        date: date,
      );
      expect(board.entries.length, 2);
      expect(board.entries.last.train.trainNumber, '703');
      expect(board.entries.last.timeUnverified, isTrue);
    });

    test('nextEntry returns the first running train still to come', () {
      final trains = [
        _train(id: 1, number: '701'),
        _train(id: 3, number: '705'),
      ];
      final stopsByTrain = <int, List<TrainStop>>{
        1: [_stopAt(9, arrival: '10:00:00', departure: '10:05:00')],
        3: [_stopAt(9, arrival: '09:00:00', departure: '09:05:00')],
      };
      final board = buildStationDayBoard(
        trains: trains,
        stopsByTrain: stopsByTrain,
        stationId: 9,
        date: date,
      );
      final next = board.nextEntry(DateTime(2026, 12, 8, 9, 30));
      expect(next?.train.trainNumber, '701');
      expect(board.nextEntry(DateTime(2026, 12, 8, 11, 0)), isNull);
    });

    test('trains not stopping at the station are excluded', () {
      final trains = [_train(id: 1, number: '701')];
      final stopsByTrain = <int, List<TrainStop>>{
        1: [_stopAt(5, arrival: '10:00:00', departure: '10:05:00')],
      };
      final board = buildStationDayBoard(
        trains: trains,
        stopsByTrain: stopsByTrain,
        stationId: 9,
        date: date,
      );
      expect(board.entries, isEmpty);
    });
  });
}
