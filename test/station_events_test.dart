import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:train_tracker_bd/models/station_event.dart';
import 'package:train_tracker_bd/services/vote_service.dart';

StationEvent _event(StationEventKind kind, String voter) {
  return StationEvent(
    trainSlug: 'ekota-express',
    stationSlug: 'santahar',
    kind: kind,
    voterId: voter,
    votedAt: DateTime(2026, 12, 1, 12),
  );
}

void main() {
  group('StationEventTally', () {
    test('fewer than 3 reports: nothing confirmed', () {
      const tally = StationEventTally(
        trainSlug: 'ekota-express',
        stationSlug: 'santahar',
        arrivedCount: 2,
        departedCount: 0,
      );
      expect(tally.confirmedKind, isNull);
      expect(tally.totalReports, 2);
    });

    test('3 arrived reports: arrival confirmed', () {
      const tally = StationEventTally(
        trainSlug: 'ekota-express',
        stationSlug: 'santahar',
        arrivedCount: 3,
        departedCount: 1,
      );
      expect(tally.confirmedKind, StationEventKind.arrived);
    });

    test('departure wins when both are confirmed', () {
      const tally = StationEventTally(
        trainSlug: 'ekota-express',
        stationSlug: 'santahar',
        arrivedCount: 4,
        departedCount: 3,
      );
      expect(tally.confirmedKind, StationEventKind.departed);
    });
  });

  group('VoteService.reportStationEvent', () {
    test('one device = one report per kind; counts accumulate', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final service = VoteService(prefs: prefs);
      await service.load();

      await service.reportStationEvent(
        trainSlug: 'ekota-express',
        stationSlug: 'santahar',
        kind: StationEventKind.arrived,
      );
      var tally = service.stationEventTally('ekota-express', 'santahar');
      expect(tally.arrivedCount, 1);
      expect(tally.confirmedKind, isNull);

      // Reporting again replaces — the count stays 1.
      await service.reportStationEvent(
        trainSlug: 'ekota-express',
        stationSlug: 'santahar',
        kind: StationEventKind.arrived,
      );
      tally = service.stationEventTally('ekota-express', 'santahar');
      expect(tally.arrivedCount, 1);

      // A different kind is a separate report.
      await service.reportStationEvent(
        trainSlug: 'ekota-express',
        stationSlug: 'santahar',
        kind: StationEventKind.departed,
      );
      tally = service.stationEventTally('ekota-express', 'santahar');
      expect(tally.departedCount, 1);
      expect(tally.totalReports, 2);
    });

    test('reports survive a reload', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final first = VoteService(prefs: prefs);
      await first.load();
      await first.reportStationEvent(
        trainSlug: 'ekota-express',
        stationSlug: 'santahar',
        kind: StationEventKind.arrived,
      );

      final second = VoteService(prefs: prefs);
      await second.load();
      final tally = second.stationEventTally('ekota-express', 'santahar');
      expect(tally.arrivedCount, 1);
    });
  });
}
