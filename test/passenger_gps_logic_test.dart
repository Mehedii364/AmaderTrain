import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/journey.dart';
import 'package:train_tracker_bd/models/live_report.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/services/live_report_store.dart';
import 'package:train_tracker_bd/services/local_data_service.dart';
import 'package:train_tracker_bd/services/passenger_gps_logic.dart';

/// Passenger GPS session logic (Phase গ): device hashing, RTDB
/// payload/parse validation, newest-wins merge, report age and
/// the destination auto-stop rule. All pure — no Firebase, no GPS.
void main() {
  final now = DateTime.utc(2026, 12, 8, 10, 0);

  TrainSummary train() => const TrainSummary(
        id: 1,
        slug: 'subarna-express',
        trainNumber: '701',
        nameEn: 'Subarna Express',
        nameBn: 'সুবর্ণ এক্সপ্রেস',
        scheduleAvailable: true,
      );

  LiveReport reportAt(DateTime at, {double lat = 23.8}) => LiveReport(
        train: train(),
        position: LivePosition(
          lat: lat,
          lng: 90.4,
          reportedAt: at,
          expiresAt: at.add(const Duration(minutes: 10)),
        ),
      );

  group('deviceHashFor', () {
    test('is stable, 16 hex chars and never the raw id', () {
      final hash = deviceHashFor('abc123device');
      expect(hash, deviceHashFor('abc123device'));
      expect(hash.length, 16);
      expect(RegExp(r'^[0-9a-f]{16}$').hasMatch(hash), isTrue);
      expect(hash, isNot('abc123device'));
    });

    test('differs per device id', () {
      expect(deviceHashFor('device-a'), isNot(deviceHashFor('device-b')));
    });
  });

  group('rtdbPayload', () {
    test('carries position, speed, ts, 10-minute expiry and hash', () {
      final payload = rtdbPayload(
        lat: 23.8,
        lng: 90.4,
        speedKmh: 72,
        reportedAt: now,
        deviceHash: '0123456789abcdef',
      );
      expect(payload['lat'], 23.8);
      expect(payload['lng'], 90.4);
      expect(payload['speedKmh'], 72);
      expect(payload['ts'], now.millisecondsSinceEpoch);
      expect(
        payload['expiresAt'],
        now.add(const Duration(minutes: 10)).millisecondsSinceEpoch,
      );
      expect(payload['deviceHash'], '0123456789abcdef');
    });

    test('omits speed when unknown (never invents one)', () {
      final payload = rtdbPayload(
        lat: 23.8,
        lng: 90.4,
        reportedAt: now,
        deviceHash: '0123456789abcdef',
      );
      expect(payload.containsKey('speedKmh'), isFalse);
    });
  });

  group('parseRtdbEntry', () {
    Map<String, dynamic> valid() => rtdbPayload(
          lat: 23.8,
          lng: 90.4,
          speedKmh: 60,
          reportedAt: now.subtract(const Duration(minutes: 2)),
          deviceHash: '0123456789abcdef',
        );

    test('accepts a fresh, plausible entry', () {
      final entry = parseRtdbEntry('subarna-express', valid(), now);
      expect(entry, isNotNull);
      expect(entry!.lat, 23.8);
      expect(entry.speedKmh, 60);
      expect(entry.reportedAt, now.subtract(const Duration(minutes: 2)));
    });

    test('rejects expired entries and stop tombstones', () {
      final expired = valid()
        ..['ts'] = now.subtract(const Duration(minutes: 20)).millisecondsSinceEpoch
        ..['expiresAt'] =
            now.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch;
      expect(parseRtdbEntry('subarna-express', expired, now), isNull);

      final tombstone = valid()
        ..['expiresAt'] = now.millisecondsSinceEpoch;
      expect(parseRtdbEntry('subarna-express', tombstone, now), isNull);
    });

    test('rejects positions outside Bangladesh', () {
      final outside = valid()..['lat'] = 51.5;
      expect(parseRtdbEntry('subarna-express', outside, now), isNull);
    });

    test('rejects implausible speed', () {
      final fast = valid()..['speedKmh'] = 300;
      expect(parseRtdbEntry('subarna-express', fast, now), isNull);
    });

    test('rejects an expiry more than 15 minutes after the report', () {
      final longLived = valid()
        ..['expiresAt'] =
            now.add(const Duration(minutes: 30)).millisecondsSinceEpoch;
      expect(parseRtdbEntry('subarna-express', longLived, now), isNull);
    });

    test('rejects future reports beyond clock skew', () {
      final future = valid()
        ..['ts'] = now.add(const Duration(minutes: 10)).millisecondsSinceEpoch
        ..['expiresAt'] =
            now.add(const Duration(minutes: 20)).millisecondsSinceEpoch;
      expect(parseRtdbEntry('subarna-express', future, now), isNull);
    });

    test('rejects malformed entries', () {
      expect(parseRtdbEntry('subarna-express', null, now), isNull);
      expect(parseRtdbEntry('subarna-express', 'nope', now), isNull);
      final noHash = valid()..remove('deviceHash');
      expect(parseRtdbEntry('subarna-express', noHash, now), isNull);
    });
  });

  group('newest-wins merge', () {
    test('shouldReplaceReport: strictly newer wins', () {
      final older = now.subtract(const Duration(minutes: 3));
      expect(shouldReplaceReport(null, now), isTrue);
      expect(shouldReplaceReport(older, now), isTrue);
      expect(shouldReplaceReport(now, now), isFalse);
      expect(shouldReplaceReport(now, older), isFalse);
    });

    test('newerReport picks the fresher report', () {
      final a = reportAt(now.subtract(const Duration(minutes: 4)));
      final b = reportAt(now.subtract(const Duration(minutes: 1)));
      expect(newerReport(a, b), same(b));
      expect(newerReport(b, a), same(b));
      expect(newerReport(null, a), same(a));
      expect(newerReport(a, null), same(a));
    });
  });

  group('gpsAgeParts', () {
    test('under a minute reads as just now', () {
      final parts = gpsAgeParts(now.subtract(const Duration(seconds: 30)), now);
      expect(parts.justNow, isTrue);
    });

    test('whole minutes, floored', () {
      final parts = gpsAgeParts(
        now.subtract(const Duration(minutes: 2, seconds: 40)),
        now,
      );
      expect(parts.justNow, isFalse);
      expect(parts.minutes, 2);
    });

    test('future timestamps never read negative', () {
      final parts = gpsAgeParts(now.add(const Duration(minutes: 1)), now);
      expect(parts.justNow, isTrue);
      expect(parts.minutes, 0);
    });
  });

  group('shouldAutoStopAtDestination', () {
    JourneyProgress progress({required bool finished}) {
      const stop = TrainStop(
        station: Station(id: 1, slug: 'dhaka', nameEn: 'Dhaka', nameBn: 'ঢাকা'),
        stopSequence: 1,
        arrivalTime: '10:00:00',
      );
      return JourneyProgress(
        stops: const [stop],
        now: now,
        lastPassedIndex: finished ? 0 : null,
        nextStopIndex: finished ? null : 0,
        progressFraction: finished ? 1 : 0.5,
      );
    }

    test('does not stop mid-journey', () {
      expect(
        shouldAutoStopAtDestination(
          progress: progress(finished: false),
          speedKmh: 0,
          now: now,
        ),
        isFalse,
      );
    });

    test('stops at the destination once the train is stopped', () {
      expect(
        shouldAutoStopAtDestination(
          progress: progress(finished: true),
          speedKmh: 0,
          now: now,
        ),
        isTrue,
      );
    });

    test('a delayed train still moving keeps sharing', () {
      expect(
        shouldAutoStopAtDestination(
          progress: progress(finished: true),
          speedKmh: 65,
          now: now,
        ),
        isFalse,
      );
    });

    test('without speed, waits 15 minutes past scheduled arrival', () {
      final arrival = now.subtract(const Duration(minutes: 5));
      expect(
        shouldAutoStopAtDestination(
          progress: progress(finished: true),
          now: now,
          scheduledArrival: arrival,
        ),
        isFalse,
      );
      expect(
        shouldAutoStopAtDestination(
          progress: progress(finished: true),
          now: now.add(const Duration(minutes: 11)),
          scheduledArrival: arrival,
        ),
        isTrue,
      );
    });
  });

  group('LiveReportStore GPS merge + history', () {
    ParsedGpsEntry entry(DateTime at, {double lat = 23.8}) => ParsedGpsEntry(
          trainSlug: 'subarna-express',
          lat: lat,
          lng: 90.4,
          speedKmh: 55,
          reportedAt: at,
          expiresAt: at.add(const Duration(minutes: 10)),
          deviceHash: '0123456789abcdef',
        );

    test('RTDB entries merge newest-wins and expire out', () {
      final store = LiveReportStore(local: LocalDataService());
      final first = entry(now.subtract(const Duration(minutes: 3)));
      expect(store.mergeGpsEntries([first], now: now), 1);
      expect(store.reportFor('subarna-express', now: now), isNotNull);

      // Same timestamp again (own echo): no change.
      expect(store.mergeGpsEntries([first], now: now), 0);

      // Newer entry replaces the stored position.
      final newer = entry(now.subtract(const Duration(minutes: 1)), lat: 23.9);
      expect(store.mergeGpsEntries([newer], now: now), 1);
      expect(
        store.reportFor('subarna-express', now: now)!.position.lat,
        23.9,
      );

      // Expired entries never enter the store.
      final expired = entry(now.subtract(const Duration(minutes: 30)));
      expect(store.mergeGpsEntries([expired], now: now), 0);
    });

    test('share history holds one event per session, stop clears', () {
      final store = LiveReportStore(local: LocalDataService());
      store.addReport(
        trainSlug: 'subarna-express',
        lat: 23.8,
        lng: 90.4,
        reportedAt: now,
        mine: true,
      );
      // Session refresh: no new history event.
      store.addReport(
        trainSlug: 'subarna-express',
        lat: 23.81,
        lng: 90.41,
        reportedAt: now.add(const Duration(seconds: 45)),
        mine: true,
        recordShareEvent: false,
      );
      expect(store.myShareEvents.length, 1);
      expect(store.myShareEvents.single.trainSlug, 'subarna-express');
      expect(store.myShareEvents.single.at, now);

      store.clearMyReport('subarna-express');
      expect(store.myActiveReport, isNull);
      expect(store.reportFor('subarna-express', now: now), isNull);
    });
  });

  group('LivePosition.ageAt', () {
    test('reports age and clamps future timestamps to zero', () {
      final position = LivePosition(
        lat: 23.8,
        lng: 90.4,
        reportedAt: now.subtract(const Duration(minutes: 3)),
        expiresAt: now.add(const Duration(minutes: 7)),
      );
      expect(position.ageAt(now), const Duration(minutes: 3));
      expect(
        position.ageAt(now.subtract(const Duration(minutes: 5))),
        Duration.zero,
      );
    });
  });
}
