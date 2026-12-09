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

    test('background tick without a fix still auto-stops', () {
      // Screen off inside a station: the tick has no fresh fix,
      // so the speed is null and the arrival + 15 rule decides.
      final arrival = now.subtract(const Duration(minutes: 20));
      expect(autoStopSpeedKmh(null), isNull);
      expect(
        destinationAutoStopTriggered(
          progress: progress(finished: true),
          speedKmh: autoStopSpeedKmh(null),
          now: now,
          scheduledArrival: arrival,
          ownAtDestination: false,
        ),
        isTrue,
      );
    });

    test('background tick without a fix does not stop early', () {
      final arrival = now.subtract(const Duration(minutes: 5));
      expect(
        destinationAutoStopTriggered(
          progress: progress(finished: true),
          speedKmh: autoStopSpeedKmh(null),
          now: now,
          scheduledArrival: arrival,
          ownAtDestination: false,
        ),
        isFalse,
      );
    });

    test('route-end rule triggers auto-stop on its own', () {
      expect(
        destinationAutoStopTriggered(
          progress: progress(finished: false),
          speedKmh: 60,
          now: now,
          ownAtDestination: true,
        ),
        isTrue,
      );
    });

    test('autoStopSpeedKmh converts m/s and rejects negatives', () {
      expect(autoStopSpeedKmh(10), 36);
      expect(autoStopSpeedKmh(0), 0);
      expect(autoStopSpeedKmh(-1), isNull);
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

  // ---- Route validation / tiers / merge / delay / detection ----
  //
  // Test route: three stations due north, 0.1° of latitude
  // apart (≈11.12 km per leg), 15 minutes per leg.
  //   A 23.80 dep 10:00 → B 23.90 arr 10:15 dep 10:16 → C 24.00 arr 10:31
  final journeyDate = DateTime.utc(2026, 12, 8);
  TrainStop stopAt(
    int seq,
    double lat, {
    String? arr,
    String? dep,
  }) =>
      TrainStop(
        station: Station(
          id: seq,
          slug: 'st$seq',
          nameEn: 'Station $seq',
          nameBn: 'স্টেশন $seq',
          lat: lat,
          lng: 90.40,
        ),
        stopSequence: seq,
        arrivalTime: arr,
        departureTime: dep,
      );
  final stops = <TrainStop>[
    stopAt(1, 23.80, dep: '10:00:00'),
    stopAt(2, 23.90, arr: '10:15:00', dep: '10:16:00'),
    stopAt(3, 24.00, arr: '10:31:00'),
  ];
  final route = buildRoutePath(stops, journeyDate: journeyDate);
  final legKm = stopRouteKmAnchors(stops, journeyDate)[1]!;

  GpsFix fixAt(
    double lat, {
    double lng = 90.40,
    double? speed = 50,
    double? heading,
    double? accuracy,
    required DateTime at,
  }) =>
      GpsFix(
        lat: lat,
        lng: lng,
        speedKmh: speed,
        headingDeg: heading,
        accuracyM: accuracy,
        at: at,
      );

  group('buildRoutePath + projectOntoRoute', () {
    test('anchors stops and projects a mid-leg fix', () {
      expect(route.isUsable, isTrue);
      expect(route.stopRouteKm[0], 0);
      expect(route.stopRouteKm[1], closeTo(11.12, 0.05));
      expect(route.totalKm, closeTo(22.24, 0.1));

      final projection = projectOntoRoute(route, 23.85, 90.40)!;
      expect(projection.routeKm, closeTo(legKm / 2, 0.05));
      expect(projection.distanceM, lessThan(5));
      expect(projection.bearingDeg, closeTo(0, 1)); // due north
    });

    test('measures perpendicular distance off the route', () {
      // +0.005° lng at lat 23.85 ≈ 508 m east of the line.
      final projection = projectOntoRoute(route, 23.85, 90.405)!;
      expect(projection.distanceM, closeTo(508, 25));
    });

    test('a route with fewer than two coordinate stops is unusable', () {
      final bare = buildRoutePath([stops.first], journeyDate: journeyDate);
      expect(bare.isUsable, isFalse);
      expect(projectOntoRoute(bare, 23.8, 90.4), isNull);
    });
  });

  group('validateGpsFix', () {
    test('accepts an on-route fix and marks it route-checked', () {
      final result = validateGpsFix(
        fix: fixAt(23.85, at: now),
        route: route,
      );
      expect(result.accepted, isTrue);
      expect(result.routeChecked, isTrue);
      expect(result.reason, isNull);
    });

    test('rejects a fix far from the route', () {
      // +0.01° lng ≈ 1017 m off the line: beyond 500 m + allowance.
      final result = validateGpsFix(
        fix: fixAt(23.85, lng: 90.41, at: now),
        route: route,
      );
      expect(result.accepted, isFalse);
      expect(result.reason, GpsRejectReason.offRoute);
    });

    test('accuracy allowance widens the route corridor, capped', () {
      // ≈610 m off: inside 500 + 200 allowance, outside 500 + 50.
      final wide = validateGpsFix(
        fix: fixAt(23.85, lng: 90.406, accuracy: 200, at: now),
        route: route,
      );
      expect(wide.accepted, isTrue);
      final narrow = validateGpsFix(
        fix: fixAt(23.85, lng: 90.406, accuracy: 50, at: now),
        route: route,
      );
      expect(narrow.accepted, isFalse);
      expect(narrow.reason, GpsRejectReason.offRoute);
    });

    test('rejects implausible speed', () {
      final result = validateGpsFix(
        fix: fixAt(23.85, speed: 200, at: now),
        route: route,
      );
      expect(result.accepted, isFalse);
      expect(result.reason, GpsRejectReason.implausibleSpeed);
    });

    test('rejects a teleport between fixes', () {
      final prev = fixAt(23.85, at: now);
      final prevProjection = projectOntoRoute(route, prev.lat, prev.lng);
      // ~15.5 km further along the route 45 s later: impossible.
      final result = validateGpsFix(
        fix: fixAt(23.99, at: now.add(const Duration(seconds: 45))),
        route: route,
        previous: prev,
        previousProjection: prevProjection,
      );
      expect(result.accepted, isFalse);
      expect(result.reason, GpsRejectReason.teleport);
    });

    test('accepts normal progress between fixes', () {
      final prev = fixAt(23.85, at: now);
      final prevProjection = projectOntoRoute(route, prev.lat, prev.lng);
      // ~1.11 km in 90 s ≈ 44 km/h: a real train.
      final result = validateGpsFix(
        fix: fixAt(23.86, at: now.add(const Duration(seconds: 90))),
        route: route,
        previous: prev,
        previousProjection: prevProjection,
      );
      expect(result.accepted, isTrue);
      expect(result.routeChecked, isTrue);
    });

    test('rejects backward travel beyond jitter', () {
      final prev = fixAt(23.90, at: now);
      final prevProjection = projectOntoRoute(route, prev.lat, prev.lng);
      // Back 5.56 km in 120 s: fits the speed cap, wrong way.
      final result = validateGpsFix(
        fix: fixAt(23.85, at: now.add(const Duration(seconds: 120))),
        route: route,
        previous: prev,
        previousProjection: prevProjection,
      );
      expect(result.accepted, isFalse);
      expect(result.reason, GpsRejectReason.wrongDirection);
    });

    test('heading opposing the route rejects only at speed', () {
      final fast = validateGpsFix(
        fix: fixAt(23.85, speed: 60, heading: 180, at: now),
        route: route,
      );
      expect(fast.accepted, isFalse);
      expect(fast.reason, GpsRejectReason.wrongDirection);

      final along = validateGpsFix(
        fix: fixAt(23.85, speed: 60, heading: 10, at: now),
        route: route,
      );
      expect(along.accepted, isTrue);

      final slow = validateGpsFix(
        fix: fixAt(23.85, speed: 5, heading: 180, at: now),
        route: route,
      );
      expect(slow.accepted, isTrue);
    });

    test('unknown route accepts but never route-checks', () {
      final result = validateGpsFix(fix: fixAt(23.85, at: now), route: null);
      expect(result.accepted, isTrue);
      expect(result.routeChecked, isFalse);
      expect(result.reason, GpsRejectReason.routeUnknown);
    });
  });

  group('reliabilityTier', () {
    test('no GPS is always the estimate tier', () {
      expect(
        reliabilityTier(
          hasGps: false,
          validationPassed: true,
          agreeingSharers: 5,
          confirmVotes: 5,
          rejectVotes: 0,
        ),
        ReliabilityTier.estimate,
      );
    });

    test('validated + two agreeing sharers is verified', () {
      expect(
        reliabilityTier(
          hasGps: true,
          validationPassed: true,
          agreeingSharers: 2,
          confirmVotes: 0,
          rejectVotes: 0,
        ),
        ReliabilityTier.gpsVerified,
      );
    });

    test('validated + two confirmations is verified', () {
      expect(
        reliabilityTier(
          hasGps: true,
          validationPassed: true,
          agreeingSharers: 1,
          confirmVotes: 2,
          rejectVotes: 0,
        ),
        ReliabilityTier.gpsVerified,
      );
    });

    test('a single uncorroborated report stays a single report', () {
      expect(
        reliabilityTier(
          hasGps: true,
          validationPassed: true,
          agreeingSharers: 1,
          confirmVotes: 1,
          rejectVotes: 0,
        ),
        ReliabilityTier.singleReport,
      );
    });

    test('corroboration without validation never verifies', () {
      expect(
        reliabilityTier(
          hasGps: true,
          validationPassed: false,
          agreeingSharers: 4,
          confirmVotes: 4,
          rejectVotes: 0,
        ),
        ReliabilityTier.singleReport,
      );
    });

    test('outnumbering wrong-votes demote a verified position', () {
      expect(
        reliabilityTier(
          hasGps: true,
          validationPassed: true,
          agreeingSharers: 3,
          confirmVotes: 1,
          rejectVotes: 2,
        ),
        ReliabilityTier.singleReport,
      );
    });
  });

  group('mergeSharerPositions', () {
    test('median position with all sharers agreeing', () {
      final merged = mergeSharerPositions([
        fixAt(23.800, at: now),
        fixAt(23.801, at: now),
        fixAt(23.802, at: now),
      ])!;
      expect(merged.lat, closeTo(23.801, 1e-9));
      expect(merged.sharerCount, 3);
      expect(merged.agreeingCount, 3);
    });

    test('a far outlier cannot drag the median dot', () {
      final merged = mergeSharerPositions([
        fixAt(23.800, at: now),
        fixAt(23.801, at: now),
        fixAt(24.500, at: now),
      ])!;
      expect(merged.lat, closeTo(23.801, 1e-9));
      expect(merged.agreeingCount, 2);
    });

    test('empty input merges to nothing', () {
      expect(mergeSharerPositions(const []), isNull);
    });
  });

  group('parseRtdbSharers', () {
    test('parses the multi-sharer node shape', () {
      final node = <String, dynamic>{
        'aaaa1111bbbb2222': rtdbPayload(
          lat: 23.85,
          lng: 90.4,
          reportedAt: now.subtract(const Duration(minutes: 1)),
          deviceHash: 'aaaa1111bbbb2222',
        ),
        'cccc3333dddd4444': rtdbPayload(
          lat: 23.86,
          lng: 90.4,
          reportedAt: now.subtract(const Duration(minutes: 2)),
          deviceHash: 'cccc3333dddd4444',
        ),
      };
      final entries = parseRtdbSharers('subarna-express', node, now);
      expect(entries.length, 2);
    });

    test('drops an entry written under another sharer key', () {
      final node = <String, dynamic>{
        'aaaa1111bbbb2222': rtdbPayload(
          lat: 23.85,
          lng: 90.4,
          reportedAt: now.subtract(const Duration(minutes: 1)),
          deviceHash: 'cccc3333dddd4444',
        ),
      };
      expect(parseRtdbSharers('subarna-express', node, now), isEmpty);
    });

    test('still parses the legacy single-entry shape', () {
      final legacy = rtdbPayload(
        lat: 23.85,
        lng: 90.4,
        reportedAt: now.subtract(const Duration(minutes: 1)),
        deviceHash: 'aaaa1111bbbb2222',
      );
      final entries = parseRtdbSharers('subarna-express', legacy, now);
      expect(entries.length, 1);
      expect(entries.single.lat, 23.85);
    });
  });

  group('position votes', () {
    test('payload round-trips through the parser', () {
      final payload = voteRtdbPayload(
        confirm: true,
        at: now.subtract(const Duration(minutes: 1)),
        voterHash: 'aaaa1111bbbb2222',
      );
      final vote =
          parseVoteEntry('subarna-express', 'aaaa1111bbbb2222', payload, now);
      expect(vote, isNotNull);
      expect(vote!.confirm, isTrue);
    });

    test('expired and foreign-key votes are dropped', () {
      final expired = voteRtdbPayload(
        confirm: true,
        at: now.subtract(const Duration(minutes: 20)),
        voterHash: 'aaaa1111bbbb2222',
      );
      expect(
        parseVoteEntry('subarna-express', 'aaaa1111bbbb2222', expired, now),
        isNull,
      );
      final foreign = voteRtdbPayload(
        confirm: false,
        at: now,
        voterHash: 'cccc3333dddd4444',
      );
      expect(
        parseVoteEntry('subarna-express', 'aaaa1111bbbb2222', foreign, now),
        isNull,
      );
    });

    test('tally counts one current vote per voter', () {
      PositionVote vote(String hash, bool confirm, DateTime at) => PositionVote(
            trainSlug: 'subarna-express',
            voterHash: hash,
            confirm: confirm,
            at: at,
            expiresAt: at.add(const Duration(minutes: 10)),
          );
      final tally = tallyPositionVotes([
        vote('a', true, now.subtract(const Duration(minutes: 3))),
        vote('a', false, now.subtract(const Duration(minutes: 1))),
        vote('b', true, now.subtract(const Duration(minutes: 2))),
        vote('c', true, now.subtract(const Duration(minutes: 30))),
      ], now);
      expect(tally.confirm, 1); // b only; a changed to false, c expired
      expect(tally.reject, 1);
    });
  });

  group('delay from GPS route-km', () {
    final halfLeg = legKm / 2;
    final midLegTime = DateTime.utc(2026, 12, 8, 10, 7, 30);

    test('on-time train reads zero delay', () {
      expect(
        delayMinutesFromGps(
          stops: stops,
          journeyDate: journeyDate,
          gpsRouteKm: halfLeg,
          now: midLegTime,
        ),
        0,
      );
    });

    test('a train 10 minutes behind reads +10', () {
      expect(
        delayMinutesFromGps(
          stops: stops,
          journeyDate: journeyDate,
          gpsRouteKm: halfLeg,
          now: midLegTime.add(const Duration(minutes: 10)),
        ),
        10,
      );
    });

    test('an early train reads negative', () {
      expect(
        delayMinutesFromGps(
          stops: stops,
          journeyDate: journeyDate,
          gpsRouteKm: halfLeg,
          now: midLegTime.subtract(const Duration(minutes: 5)),
        ),
        -5,
      );
    });

    test('no GPS means delay unknown, never invented', () {
      expect(
        delayMinutesFromGps(
          stops: stops,
          journeyDate: journeyDate,
          gpsRouteKm: null,
          now: midLegTime,
        ),
        isNull,
      );
    });

    test('past-the-end GPS clamps to the final arrival', () {
      expect(
        delayMinutesFromGps(
          stops: stops,
          journeyDate: journeyDate,
          gpsRouteKm: 999,
          now: DateTime.utc(2026, 12, 8, 10, 41),
        ),
        10, // final arrival 10:31
      );
    });

    test('scheduled route-km follows the timetable curve', () {
      expect(
        scheduledRouteKmAt(
          stops: stops,
          journeyDate: journeyDate,
          at: midLegTime,
        ),
        closeTo(halfLeg, 0.05),
      );
    });

    test('ETA uncertainty tiers are ±3 / ±6 / ±12', () {
      expect(etaUncertaintyMinutes(gpsValidated: true, hasGps: true), 3);
      expect(etaUncertaintyMinutes(gpsValidated: false, hasGps: true), 6);
      expect(etaUncertaintyMinutes(gpsValidated: false, hasGps: false), 12);
    });
  });

  group('detectTrainCandidates', () {
    TrainDetectionInput input() => TrainDetectionInput(
          train: train(),
          stops: stops,
          journeyDate: journeyDate,
          route: route,
        );
    final midLegTime = DateTime.utc(2026, 12, 8, 10, 7, 30);

    test('finds the train the fix is riding', () {
      final candidates = detectTrainCandidates(
        fix: fixAt(23.85, at: midLegTime),
        running: [input()],
        now: midLegTime,
      );
      expect(candidates.length, 1);
      expect(candidates.single.train.slug, 'subarna-express');
      expect(candidates.single.kmOffset.abs(), lessThan(0.1));
    });

    test('a fix off every route detects nothing', () {
      final candidates = detectTrainCandidates(
        fix: fixAt(23.85, lng: 91.50, at: midLegTime),
        running: [input()],
        now: midLegTime,
      );
      expect(candidates, isEmpty);
    });

    test('a fix ahead of the timetable window detects nothing', () {
      // 09:00: the train has not left; a mid-route fix cannot be it.
      final early = DateTime.utc(2026, 12, 8, 9, 0);
      final candidates = detectTrainCandidates(
        fix: fixAt(23.85, at: early),
        running: [input()],
        now: early,
      );
      expect(candidates, isEmpty);
    });

    test('a late train still detects, with a negative offset', () {
      final late = midLegTime.add(const Duration(minutes: 25));
      final candidates = detectTrainCandidates(
        fix: fixAt(23.85, at: late),
        running: [input()],
        now: late,
      );
      expect(candidates.length, 1);
      expect(candidates.single.kmOffset, lessThan(0));
    });
  });

  group('ownRoutePosition + offline queue', () {
    test('finds the next station ahead', () {
      final own = ownRoutePosition(
        route: route,
        stops: stops,
        fix: fixAt(23.85, at: now),
      )!;
      expect(own.nextStopIndex, 1);
      expect(own.kmToNextStop, closeTo(legKm / 2, 0.05));
      expect(own.atDestination, isFalse);
    });

    test('destination needs route end AND stopped', () {
      final stopped = ownRoutePosition(
        route: route,
        stops: stops,
        fix: fixAt(24.00, speed: 0, at: now),
      )!;
      expect(stopped.atDestination, isTrue);
      final rolling = ownRoutePosition(
        route: route,
        stops: stops,
        fix: fixAt(24.00, speed: 60, at: now),
      )!;
      expect(rolling.atDestination, isFalse);
    });

    test('queued fix actions', () {
      expect(
        queuedFixAction(queuedAt: null, now: now, sessionActive: true),
        QueuedFixAction.drop,
      );
      expect(
        queuedFixAction(
          queuedAt: now.subtract(const Duration(seconds: 10)),
          now: now,
          sessionActive: false,
        ),
        QueuedFixAction.drop,
      );
      expect(
        queuedFixAction(
          queuedAt: now.subtract(const Duration(seconds: 30)),
          now: now,
          sessionActive: true,
        ),
        QueuedFixAction.publishQueued,
      );
      expect(
        queuedFixAction(
          queuedAt: now.subtract(const Duration(seconds: 120)),
          now: now,
          sessionActive: true,
        ),
        QueuedFixAction.publishFresh,
      );
    });
  });

  group('LiveReportStore tiers, sharers and votes', () {
    LiveReportStore storeWithRoute() => LiveReportStore(
          local: LocalDataService(),
          routeResolver: (_) => route,
        );

    ParsedGpsEntry sharerEntry(
      String hash,
      double lat,
      DateTime at, {
      double lng = 90.40,
    }) =>
        ParsedGpsEntry(
          trainSlug: 'subarna-express',
          lat: lat,
          lng: lng,
          speedKmh: 50,
          reportedAt: at,
          expiresAt: at.add(const Duration(minutes: 10)),
          deviceHash: hash,
        );

    test('one validated sharer is a single report', () {
      final store = storeWithRoute();
      store.mergeGpsEntries(
        [sharerEntry('aaaa1111bbbb2222', 23.85, now)],
        now: now,
      );
      expect(store.sharerCountFor('subarna-express', now: now), 1);
      expect(store.routeValidatedFor('subarna-express', now: now), isTrue);
      expect(
        store.tierFor('subarna-express', now: now),
        ReliabilityTier.singleReport,
      );
    });

    test('two agreeing validated sharers verify the position', () {
      final store = storeWithRoute();
      store.mergeGpsEntries([
        sharerEntry('aaaa1111bbbb2222', 23.850, now),
        sharerEntry('cccc3333dddd4444', 23.851, now),
      ], now: now);
      expect(store.sharerCountFor('subarna-express', now: now), 2);
      expect(
        store.tierFor('subarna-express', now: now),
        ReliabilityTier.gpsVerified,
      );
      final report = store.reportFor('subarna-express', now: now)!;
      expect(report.position.lat, closeTo(23.8505, 1e-9)); // median
    });

    test('an off-route first fix never reaches the map', () {
      final store = storeWithRoute();
      // ~1 km east of the line.
      store.mergeGpsEntries(
        [sharerEntry('aaaa1111bbbb2222', 23.85, now, lng: 90.41)],
        now: now,
      );
      expect(store.reportFor('subarna-express', now: now), isNull);
      expect(store.sharerCountFor('subarna-express', now: now), 0);
      expect(
        store.tierFor('subarna-express', now: now),
        ReliabilityTier.estimate,
      );
    });

    test('a teleport demotes the sharer and the dot stays put', () {
      final store = storeWithRoute();
      store.mergeGpsEntries(
        [sharerEntry('aaaa1111bbbb2222', 23.85, now)],
        now: now,
      );
      final later = now.add(const Duration(seconds: 45));
      store.mergeGpsEntries(
        [sharerEntry('aaaa1111bbbb2222', 23.99, later)],
        now: later,
      );
      final report = store.reportFor('subarna-express', now: later)!;
      expect(report.position.lat, 23.85); // unmoved
      expect(store.routeValidatedFor('subarna-express', now: later), isFalse);
      expect(
        store.tierFor('subarna-express', now: later),
        ReliabilityTier.singleReport,
      );
    });

    test('two confirmations promote one validated sharer', () {
      final store = storeWithRoute();
      store.mergeGpsEntries(
        [sharerEntry('aaaa1111bbbb2222', 23.85, now)],
        now: now,
      );
      PositionVote vote(String hash) => PositionVote(
            trainSlug: 'subarna-express',
            voterHash: hash,
            confirm: true,
            at: now,
            expiresAt: now.add(const Duration(minutes: 10)),
          );
      store.recordVote(vote('voter1111aaaa2222'));
      expect(
        store.tierFor('subarna-express', now: now),
        ReliabilityTier.singleReport,
      );
      store.recordVote(vote('voter3333bbbb4444'));
      expect(
        store.tierFor('subarna-express', now: now),
        ReliabilityTier.gpsVerified,
      );
      expect(store.voteTallyFor('subarna-express', now: now).confirm, 2);
    });

    test('myVoteFor reflects this device vote and expiry', () {
      final store = storeWithRoute();
      store.setMyVoterHash('aaaa1111bbbb2222');
      store.recordVote(PositionVote(
        trainSlug: 'subarna-express',
        voterHash: 'aaaa1111bbbb2222',
        confirm: false,
        at: now,
        expiresAt: now.add(const Duration(minutes: 10)),
      ));
      expect(store.myVoteFor('subarna-express', now: now), isFalse);
      expect(
        store.myVoteFor(
          'subarna-express',
          now: now.add(const Duration(minutes: 11)),
        ),
        isNull,
      );
    });
  });
}
