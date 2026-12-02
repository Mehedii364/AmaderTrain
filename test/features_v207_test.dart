import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/coach_formation.dart';
import 'package:train_tracker_bd/models/crowding.dart';
import 'package:train_tracker_bd/models/live_report.dart';
import 'package:train_tracker_bd/models/scenic_spots.dart';
import 'package:train_tracker_bd/models/station_guide.dart';
import 'package:train_tracker_bd/services/live_cache_service.dart';
import 'package:train_tracker_bd/services/points_service.dart';
import 'package:train_tracker_bd/services/weather_service.dart';

void main() {
  group('aggregateCrowdByZone', () {
    final now = DateTime(2026, 12, 2, 12);
    CrowdReport report(String coach, CrowdLevel level, {int minutesAgo = 10}) =>
        CrowdReport(
          trainSlug: 'subarna',
          coach: coach,
          level: level,
          reporterDeviceId: 'd$coach$minutesAgo',
          reportedAt: now.subtract(Duration(minutes: minutesAgo)),
        );

    test('insufficient with fewer than 3 fresh reports', () {
      final hint = aggregateCrowdByZone(
        reports: [report('ক', CrowdLevel.full), report('ঝ', CrowdLevel.empty)],
        formation: typicalIntercityFormation,
        now: now,
      );
      expect(hint.sufficient, isFalse);
      expect(hint.hintKey, 'crowd_hint_insufficient');
    });

    test('hints the least crowded zone from real reports', () {
      final hint = aggregateCrowdByZone(
        reports: [
          report('ক', CrowdLevel.full),
          report('খ', CrowdLevel.crowded),
          report('ঝ', CrowdLevel.empty),
          report('জ', CrowdLevel.moderate),
        ],
        formation: typicalIntercityFormation,
        now: now,
      );
      expect(hint.sufficient, isTrue);
      expect(hint.leastCrowdedZone, CoachZone.rear);
      expect(hint.hintKey, 'crowd_hint_rear');
      expect(hint.reportCount, 4);
    });

    test('stale and whole-train reports do not count', () {
      final hint = aggregateCrowdByZone(
        reports: [
          report('ক', CrowdLevel.full, minutesAgo: 300),
          report('ঝ', CrowdLevel.empty, minutesAgo: 300),
          report('all', CrowdLevel.empty),
          report('all', CrowdLevel.empty),
          report('all', CrowdLevel.empty),
        ],
        formation: typicalIntercityFormation,
        now: now,
      );
      expect(hint.sufficient, isFalse);
      expect(hint.reportCount, 0);
    });
  });

  group('scenicSpotsForRoute', () {
    test('two-fragment spots need both segment stations', () {
      final spots = scenicSpotsForRoute(['dhaka', 'ibrahimabad', 'sirajganj']);
      expect(spots.map((s) => s.id), contains('jamuna_bridge'));
      final partial = scenicSpotsForRoute(['dhaka', 'ibrahimabad']);
      expect(partial.map((s) => s.id), isNot(contains('jamuna_bridge')));
    });

    test('one-fragment spots match their station', () {
      final spots = scenicSpotsForRoute(['dhaka', 'sreemangal', 'sylhet']);
      expect(spots.map((s) => s.id), contains('sreemangal_tea'));
      // Lawachara needs Bhanugach too.
      expect(spots.map((s) => s.id), isNot(contains('lawachara')));
    });

    test('unknown routes get no spots', () {
      expect(scenicSpotsForRoute(['foo', 'bar']), isEmpty);
    });
  });

  group('station guide', () {
    test('curated stations have fare ranges and landmarks', () {
      final guide = guideForStation(slug: 'dhaka', nameEn: 'Dhaka');
      expect(guide.curated, isTrue);
      expect(guide.landmarksEn, isNotEmpty);
      expect(guide.onward.any((o) => o.hasFareEstimate), isTrue);
    });

    test('unknown stations get generic guidance without numbers', () {
      final guide = guideForStation(slug: 'nowhere', nameEn: 'Nowhere');
      expect(guide.curated, isFalse);
      expect(guide.onward.every((o) => !o.hasFareEstimate), isTrue);
      expect(guide.landmarksEn, isEmpty);
    });

    test('facilities only for well-known major stations', () {
      expect(
        facilitiesForStation(slug: 'dhaka', nameEn: 'Dhaka'),
        isNotNull,
      );
      expect(
        facilitiesForStation(slug: 'nowhere', nameEn: 'Nowhere'),
        isNull,
      );
    });
  });

  group('points canAffordPoints', () {
    test('unlimited (admin) always passes', () {
      expect(
        canAffordPoints(totalPoints: 0, unlimited: true, cost: 1000),
        isTrue,
      );
    });

    test('regular users need the balance', () {
      expect(
        canAffordPoints(totalPoints: 50, unlimited: false, cost: 50),
        isTrue,
      );
      expect(
        canAffordPoints(totalPoints: 49, unlimited: false, cost: 50),
        isFalse,
      );
      expect(
        canAffordPoints(totalPoints: 0, unlimited: false, cost: 0),
        isTrue,
      );
    });
  });

  group('live cache stamping', () {
    final now = DateTime(2026, 12, 2, 12);
    LivePosition position({required int expiresInMinutes}) => LivePosition(
          lat: 23.8,
          lng: 90.4,
          reportedAt: now,
          expiresAt: now.add(Duration(minutes: expiresInMinutes)),
        );

    test('fresh unexpired cache is usable', () {
      expect(
        isCacheUsable(
          position: position(expiresInMinutes: 10),
          cachedAt: now.subtract(const Duration(minutes: 5)),
          now: now,
        ),
        isTrue,
      );
    });

    test('expired positions are never usable', () {
      expect(
        isCacheUsable(
          position: position(expiresInMinutes: -1),
          cachedAt: now,
          now: now,
        ),
        isFalse,
      );
    });

    test('cache older than maxAge is not usable', () {
      expect(
        isCacheUsable(
          position: position(expiresInMinutes: 60),
          cachedAt: now.subtract(const Duration(minutes: 45)),
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('weatherConditionKey', () {
    test('maps WMO codes', () {
      expect(weatherConditionKey(0), 'weather_clear');
      expect(weatherConditionKey(2), 'weather_partly_cloudy');
      expect(weatherConditionKey(3), 'weather_cloudy');
      expect(weatherConditionKey(45), 'weather_fog');
      expect(weatherConditionKey(61), 'weather_rain');
      expect(weatherConditionKey(95), 'weather_thunderstorm');
    });
  });
}
