import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/map/track_geometry.dart';
import 'package:train_tracker_bd/models/live_report.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/services/ride_3d_web_data.dart';

Station _station(int id, {bool coords = true}) => Station(
      id: id,
      slug: 'station-$id',
      nameEn: 'Station $id',
      nameBn: 'স্টেশন $id',
      lat: coords ? 23.8 + id * 0.1 : null,
      lng: coords ? 90.4 + id * 0.1 : null,
    );

TrainStop _stop(
  int id, {
  bool coords = true,
  String? arr,
  String? dep,
  double? km,
  int dayOffset = 0,
}) =>
    TrainStop(
      station: _station(id, coords: coords),
      stopSequence: id,
      arrivalTime: arr,
      departureTime: dep,
      distanceKm: km,
      dayOffset: dayOffset,
    );

TrainDetail _detail(List<TrainStop> stops,
        {String? offDay, List<Fare> fares = const []}) =>
    TrainDetail(
      train: TrainSummary(
        id: 1,
        slug: '1-test',
        trainNumber: '752',
        nameEn: 'Test Express',
        nameBn: 'টেস্ট এক্সপ্রেস',
        offDay: offDay,
        scheduleAvailable: stops.isNotEmpty,
      ),
      stops: stops,
      fares: fares,
      scheduleAvailable: stops.isNotEmpty,
    );

void main() {
  group('ride3dWebEligible', () {
    test('accepts a train with full coordinate coverage', () {
      final detail = _detail([
        _stop(1, dep: '10:00:00', km: 0),
        _stop(2, arr: '11:00:00', dep: '11:02:00', km: 50),
        _stop(3, arr: '12:00:00', km: 100),
      ]);
      expect(ride3dWebEligible(detail), isTrue);
      expect(ride3dWebCoordCoverage(detail), 1.0);
    });

    test('accepts exactly 70% coverage', () {
      final detail = _detail([
        for (var i = 1; i <= 10; i++)
          _stop(i, coords: i <= 7, arr: '10:00:00', dep: '10:02:00', km: i * 10.0),
      ]);
      expect(ride3dWebCoordCoverage(detail), 0.7);
      expect(ride3dWebEligible(detail), isTrue);
    });

    test('rejects coverage below 70%', () {
      final detail = _detail([
        for (var i = 1; i <= 10; i++)
          _stop(i, coords: i <= 6, arr: '10:00:00', dep: '10:02:00', km: i * 10.0),
      ]);
      expect(ride3dWebEligible(detail), isFalse);
    });

    test('rejects fewer than 3 stops and empty schedules', () {
      expect(
        ride3dWebEligible(_detail([
          _stop(1, dep: '10:00:00', km: 0),
          _stop(2, arr: '11:00:00', km: 50),
        ])),
        isFalse,
      );
      expect(ride3dWebEligible(_detail(const [])), isFalse);
      expect(ride3dWebCoordCoverage(_detail(const [])), 0);
    });
  });

  group('selectRide3dWebJourney', () {
    final overnight = _detail([
      _stop(1, dep: '22:00:00', km: 0),
      _stop(2, arr: '01:00:00', dep: '01:05:00', km: 120, dayOffset: 1),
      _stop(3, arr: '04:00:00', km: 240, dayOffset: 1),
    ]);

    test('picks yesterday for a train still running after midnight', () {
      // 2026-12-08 is a Tuesday; the train left Monday 22:00.
      final now = DateTime(2026, 12, 8, 2, 0);
      final journey = selectRide3dWebJourney(detail: overnight, now: now);
      expect(journey.journeyDate, DateTime(2026, 12, 7));
      expect(journey.offDayToday, isFalse);
    });

    test('picks today before departure', () {
      final now = DateTime(2026, 12, 8, 20, 0);
      final journey = selectRide3dWebJourney(detail: overnight, now: now);
      expect(journey.journeyDate, DateTime(2026, 12, 8));
      expect(journey.offDayToday, isFalse);
    });

    test('flags the weekly off-day when nothing is running', () {
      // 2026-12-12 is a Saturday.
      final detail = _detail([
        _stop(1, dep: '10:00:00', km: 0),
        _stop(2, arr: '11:00:00', dep: '11:02:00', km: 50),
        _stop(3, arr: '12:00:00', km: 100),
      ], offDay: 'Saturday');
      final journey = selectRide3dWebJourney(
        detail: detail,
        now: DateTime(2026, 12, 12, 9, 0),
      );
      expect(journey.journeyDate, DateTime(2026, 12, 12));
      expect(journey.offDayToday, isTrue);
    });
  });

  group('buildRide3dWebPayload', () {
    test('carries times, distances and coordinates honestly', () {
      final detail = _detail([
        _stop(1, dep: '17:05:00', km: 304.6),
        _stop(2, coords: false, arr: '17:24:00', dep: '17:27:00'),
        _stop(3, arr: '17:45:00', km: 337.0),
      ]);
      final payload = buildRide3dWebPayload(
        detail: detail,
        now: DateTime(2026, 12, 7, 17, 12),
        offDayLabel: 'শনিবার',
      );
      expect(payload['trainNo'], '752');
      expect(payload['app'], isTrue);
      expect(payload['delayMinutes'], isNull);
      final stations = payload['stations'] as List<dynamic>;
      expect(stations.length, 3);
      final first = stations[0] as Map<String, dynamic>;
      expect(first['dep'], '17:05');
      expect(first['arr'], isNull);
      expect(first['km'], 304.6);
      expect(first['lat'], isNotNull);
      final second = stations[1] as Map<String, dynamic>;
      expect(second['arr'], '17:24');
      expect(second['km'], isNull);
      expect(second['lat'], isNull);
      expect(second['lng'], isNull);
    });

    test('carries rail track points and station indexes with geometry', () {
      final detail = _detail([
        _stop(1, dep: '10:00:00', km: 0),
        _stop(2, arr: '11:00:00', dep: '11:02:00', km: 50),
        _stop(3, arr: '12:00:00', km: 100),
      ]);
      final geometry = TrackGeometry.fromJson(<String, dynamic>{
        'stations': <String, dynamic>{
          '1': <double>[23.9, 90.5],
          '2': <double>[24.0, 90.6],
          '3': <double>[24.1, 90.7],
        },
        'pairs': <String, dynamic>{
          '1-2': <List<double>>[
            <double>[23.9, 90.5],
            <double>[23.95, 90.58],
            <double>[24.0, 90.6],
          ],
          '2-3': <List<double>>[
            <double>[24.0, 90.6],
            <double>[24.1, 90.7],
          ],
        },
      });
      final payload = buildRide3dWebPayload(
        detail: detail,
        now: DateTime(2026, 12, 7, 10, 30),
        offDayLabel: '',
        geometry: geometry,
      );
      final trackPoints = payload['trackPoints'] as List<dynamic>;
      expect(trackPoints.length, 4);
      expect(payload['trackFallbackSegments'], 0);
      final stations = payload['stations'] as List<dynamic>;
      expect((stations[0] as Map<String, dynamic>)['tp'], 0);
      expect((stations[1] as Map<String, dynamic>)['tp'], 2);
      expect((stations[2] as Map<String, dynamic>)['tp'], 3);
    });

    test('passes a live-report delay through untouched', () {
      final detail = _detail([
        _stop(1, dep: '10:00:00', km: 0),
        _stop(2, arr: '11:00:00', dep: '11:02:00', km: 50),
        _stop(3, arr: '12:00:00', km: 100),
      ]);
      final payload = buildRide3dWebPayload(
        detail: detail,
        now: DateTime(2026, 12, 7, 10, 30),
        offDayLabel: '',
        delayMinutes: 14,
      );
      expect(payload['delayMinutes'], 14);
    });
  });

  group('freshRide3dGps', () {
    final now = DateTime.utc(2026, 12, 13, 12, 0);

    LivePosition fix({
      required Duration age,
      Duration ttl = const Duration(minutes: 10),
      double? speedKmh,
    }) {
      final reportedAt = now.subtract(age);
      return LivePosition(
        lat: 24.0,
        lng: 90.0,
        speedKmh: speedKmh,
        reportedAt: reportedAt,
        expiresAt: reportedAt.add(ttl),
      );
    }

    test('accepts a fresh report and picks the newer source', () {
      final php = fix(age: const Duration(minutes: 4));
      final store = fix(age: const Duration(minutes: 1));
      expect(freshRide3dGps(phpLive: php, storeLive: store, now: now),
          same(store));
      expect(freshRide3dGps(phpLive: store, storeLive: php, now: now),
          same(store));
    });

    test('rejects expired, stale, future and timeless reports', () {
      // Expired (expiry already passed).
      expect(
        freshRide3dGps(
          phpLive: fix(
              age: const Duration(minutes: 11),
              ttl: const Duration(minutes: 10)),
          now: now,
        ),
        isNull,
      );
      // Unexpired on paper but older than the 10-minute GPS claim.
      expect(
        freshRide3dGps(
          phpLive: fix(
              age: const Duration(minutes: 11),
              ttl: const Duration(minutes: 30)),
          now: now,
        ),
        isNull,
      );
      // Timestamped implausibly in the future.
      expect(
        freshRide3dGps(
          phpLive: fix(age: const Duration(minutes: -5)),
          now: now,
        ),
        isNull,
      );
      // No report time: age can never be labelled.
      expect(
        freshRide3dGps(
          phpLive: LivePosition(
            lat: 24.0,
            lng: 90.0,
            expiresAt: now.add(const Duration(minutes: 5)),
          ),
          now: now,
        ),
        isNull,
      );
      expect(freshRide3dGps(now: now), isNull);
    });

    test('payload carries route-km, age anchors and speed', () {
      final gps = fix(age: const Duration(minutes: 2), speedKmh: 62);
      final payload = buildRide3dGpsPayload(routeKm: 123.5, gps: gps);
      expect(payload['routeKm'], 123.5);
      expect(payload['reportedAtMs'],
          gps.reportedAt!.millisecondsSinceEpoch);
      expect(
          payload['expiresAtMs'], gps.expiresAt!.millisecondsSinceEpoch);
      expect(payload['speedKmh'], 62);
    });
  });
}
