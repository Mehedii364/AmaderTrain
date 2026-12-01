import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:train_tracker_bd/models/points.dart';
import 'package:train_tracker_bd/services/points_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PointsService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    service = PointsService();
    await service.load();
  });

  group('PointsService', () {
    test('default rules match the documented values', () {
      expect(service.rules.shareLive, 10);
      expect(service.rules.reportDelay, 5);
      expect(service.rules.reportCrowd, 5);
      expect(service.rules.vote, 2);
      expect(service.rules.rateJourney, 3);
      expect(service.rules.chatPost, 3);
      expect(service.rules.lostFoundPost, 5);
    });

    test('awarding adds points to the total', () async {
      expect(await service.award(PointType.shareLive), 10);
      expect(service.totalPoints, 10);
      expect(await service.award(PointType.vote), 2);
      expect(service.totalPoints, 12);
    });

    test('same refId on the same day is awarded only once', () async {
      expect(await service.award(PointType.vote, refId: 'vote:t1:s1'), 2);
      expect(await service.award(PointType.vote, refId: 'vote:t1:s1'), 0);
      expect(service.totalPoints, 2);
    });

    test('same refId with a different action type is a separate reward',
        () async {
      expect(await service.award(PointType.vote, refId: 'x'), 2);
      expect(await service.award(PointType.reportCrowd, refId: 'x'), 5);
      expect(service.totalPoints, 7);
    });

    test('points survive a reload from storage', () async {
      await service.award(PointType.rateJourney);
      final reloaded = PointsService();
      await reloaded.load();
      expect(reloaded.totalPoints, 3);
    });

    test('rules can be changed and persist', () async {
      await service.setRules(
        const PointsRules(
          shareLive: 20,
          reportDelay: 5,
          reportCrowd: 5,
          vote: 2,
          rateJourney: 3,
          chatPost: 3,
          lostFoundPost: 5,
        ),
      );
      expect(await service.award(PointType.shareLive), 20);
      final reloaded = PointsService();
      await reloaded.load();
      expect(reloaded.rules.shareLive, 20);
    });

    test('ledger entries record type, points and refId', () async {
      await service.award(PointType.chatPost, refId: 'chat:2026-12-01');
      expect(service.events.length, 1);
      expect(service.events.first.type, PointType.chatPost);
      expect(service.events.first.refId, 'chat:2026-12-01');
    });
  });
}
