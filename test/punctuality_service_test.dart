import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:train_tracker_bd/providers/app_state.dart';
import 'package:train_tracker_bd/services/live_report_store.dart';
import 'package:train_tracker_bd/services/local_data_service.dart';
import 'package:train_tracker_bd/services/punctuality_service.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/widgets/position_source_badge.dart';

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
  );
}

PunctualityObservation _obs(String slug, DateTime date, int delay) =>
    PunctualityObservation(
      trainSlug: slug,
      date: date,
      delayMinutes: delay,
      source: 'passenger_gps',
    );

void main() {
  group('etaRange', () {
    final eta = DateTime(2026, 12, 1, 17, 27);

    test('zero uncertainty is a single time', () {
      final range = etaRange(eta, 0);
      expect(range.isRange, isFalse);
      expect(range.from, eta);
      expect(range.to, eta);
    });

    test('positive uncertainty widens symmetrically', () {
      final range = etaRange(eta, 12);
      expect(range.isRange, isTrue);
      expect(range.from, DateTime(2026, 12, 1, 17, 15));
      expect(range.to, DateTime(2026, 12, 1, 17, 39));
    });
  });

  group('routeKmForPosition', () {
    // A(0 km) — B(100 km) along latitude 23, longitudes 90 → 91.
    final stops = [
      _stop(id: 1, sequence: 1, distanceKm: 0, lat: 23.0, lng: 90.0),
      _stop(id: 2, sequence: 2, distanceKm: 100, lat: 23.0, lng: 91.0),
    ];

    test('midpoint projects to half the route distance', () {
      final km = routeKmForPosition(stops: stops, lat: 23.0, lng: 90.5);
      expect(km, isNotNull);
      expect(km!, closeTo(50, 1.5));
    });

    test('point far from the route is rejected', () {
      expect(routeKmForPosition(stops: stops, lat: 25.0, lng: 90.5), isNull);
    });

    test('missing distances cannot place the point', () {
      final noDistances = [
        _stop(id: 1, sequence: 1, lat: 23.0, lng: 90.0),
        _stop(id: 2, sequence: 2, lat: 23.0, lng: 91.0),
      ];
      expect(
        routeKmForPosition(stops: noDistances, lat: 23.0, lng: 90.5),
        isNull,
      );
    });
  });

  group('bearingDegrees', () {
    test('north is 0, east is 90, south is 180', () {
      const origin = LatLng(23.0, 90.0);
      expect(bearingDegrees(origin, const LatLng(24.0, 90.0)), closeTo(0, 1));
      expect(bearingDegrees(origin, const LatLng(23.0, 91.0)), closeTo(90, 1));
      expect(
        bearingDegrees(origin, const LatLng(22.0, 90.0)),
        closeTo(180, 1),
      );
    });
  });

  group('stopDwellMinutes', () {
    test('departure minus arrival', () {
      final stop = _stop(
        id: 1,
        sequence: 1,
        arrival: '09:00:00',
        departure: '09:05:00',
      );
      expect(stopDwellMinutes(stop), 5);
    });

    test('midnight wrap counts forward', () {
      final stop = _stop(
        id: 1,
        sequence: 1,
        arrival: '23:58:00',
        departure: '00:03:00',
      );
      expect(stopDwellMinutes(stop), 5);
    });

    test('missing time is null', () {
      expect(
        stopDwellMinutes(_stop(id: 1, sequence: 1, departure: '09:05:00')),
        isNull,
      );
    });
  });

  group('segmentDistanceKm', () {
    test('exact from timetable distances', () {
      final stops = [
        _stop(id: 1, sequence: 1, distanceKm: 0),
        _stop(id: 2, sequence: 2, distanceKm: 42),
      ];
      final segment = segmentDistanceKm(stops: stops, index: 1);
      expect(segment, isNotNull);
      expect(segment!.km, 42);
      expect(segment.approximate, isFalse);
    });

    test('approximate from coordinates when distances missing', () {
      final stops = [
        _stop(id: 1, sequence: 1, lat: 23.0, lng: 90.0),
        _stop(id: 2, sequence: 2, lat: 23.0, lng: 91.0),
      ];
      final segment = segmentDistanceKm(stops: stops, index: 1);
      expect(segment, isNotNull);
      expect(segment!.approximate, isTrue);
      // ~102 km at latitude 23.
      expect(segment.km, closeTo(102, 3));
    });

    test('first stop and coord-less stops are null', () {
      final stops = [
        _stop(id: 1, sequence: 1),
        _stop(id: 2, sequence: 2),
      ];
      expect(segmentDistanceKm(stops: stops, index: 0), isNull);
      expect(segmentDistanceKm(stops: stops, index: 1), isNull);
    });
  });

  group('punctualityStats', () {
    final now = DateTime(2026, 12, 8);

    test('below 5 observations nothing is sufficient', () {
      final stats = punctualityStats(
        [_obs('a', now, 3), _obs('a', now, 9)],
        now: now,
      );
      expect(stats.count, 2);
      expect(stats.sufficient, isFalse);
      expect(stats.averageDelay, isNull);
      expect(stats.onTimeRate, isNull);
    });

    test('average and on-time rate (≤5 min) with enough data', () {
      final stats = punctualityStats(
        [
          _obs('a', now, 0),
          _obs('a', now, 3),
          _obs('a', now, 10),
          _obs('a', now, 5),
          _obs('a', now, 20),
        ],
        now: now,
      );
      expect(stats.sufficient, isTrue);
      expect(stats.averageDelay, closeTo(7.6, 0.001));
      expect(stats.onTimeRate, closeTo(0.6, 0.001));
    });

    test('observations older than 30 days are pruned', () {
      final kept = pruneObservations(
        [
          _obs('a', now.subtract(const Duration(days: 31)), 5),
          _obs('a', now.subtract(const Duration(days: 29)), 5),
          _obs('a', now, 5),
        ],
        now,
      );
      expect(kept.length, 2);
    });
  });

  group('dailyAverageDelays', () {
    test('buckets by day, oldest first, null for empty days', () {
      final now = DateTime(2026, 12, 8, 12);
      final values = dailyAverageDelays(
        [
          _obs('a', DateTime(2026, 12, 8), 10),
          _obs('a', DateTime(2026, 12, 8), 20),
          _obs('a', DateTime(2026, 12, 6), 4),
        ],
        days: 7,
        now: now,
      );
      expect(values.length, 7);
      expect(values[6], 15); // today: (10+20)/2
      expect(values[4], 4); // two days ago
      expect(values[5], isNull);
    });
  });

  group('punctualityRanking', () {
    final now = DateTime(2026, 12, 8);

    test('only sufficient trains, best average first', () {
      List<PunctualityObservation> many(String slug, int delay) => [
            for (var i = 0; i < 5; i++) _obs(slug, now, delay),
          ];
      final ranking = punctualityRanking(
        {
          'slow': many('slow', 20),
          'fast': many('fast', 2),
          'thin': [_obs('thin', now, 1)],
        },
        now: now,
      );
      expect(ranking.map((e) => e.trainSlug).toList(), ['fast', 'slow']);
      expect(ranking.first.averageDelay, 2);
    });
  });

  group('PunctualityService storage', () {
    test('record dedupes per day and persists across instances', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final service = PunctualityService(prefs: prefs);
      await service.load();
      final at = DateTime(2026, 12, 8, 10);
      await service.record(trainSlug: 'a', delayMinutes: 12, at: at);
      await service.record(trainSlug: 'a', delayMinutes: 7, at: at);
      expect(service.observationsFor('a').length, 1);
      expect(service.observationsFor('a').single.delayMinutes, 7);

      final reloaded = PunctualityService(prefs: prefs);
      await reloaded.load();
      expect(reloaded.observationsFor('a').single.delayMinutes, 7);
      expect(reloaded.statsFor('a', now: at).sufficient, isFalse);
    });
  });

  group('SourceTierBadge', () {
    Future<void> pumpBadge(
      WidgetTester tester, {
      required bool hasGps,
      required bool routeValidated,
      DateTime? reportedAt,
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = LiveReportStore(local: LocalDataService(), prefs: prefs);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppState>.value(value: AppState()),
            ChangeNotifierProvider<LiveReportStore>.value(value: store),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SourceTierBadge(
                slug: 'train-752',
                hasGps: hasGps,
                routeValidated: routeValidated,
                reportedAt: reportedAt,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('estimate shows timetable basis, no age', (tester) async {
      await pumpBadge(tester, hasGps: false, routeValidated: false);
      // v2.18.0 graphics: the basis IS the label for estimates —
      // one pill reading "Timetable estimate", no age text.
      expect(find.text('Timetable estimate'), findsOneWidget);
      expect(find.textContaining('min ago'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('unvalidated GPS shows single-report tier and age',
        (tester) async {
      await pumpBadge(
        tester,
        hasGps: true,
        routeValidated: false,
        reportedAt: DateTime.now().subtract(const Duration(minutes: 3)),
      );
      expect(find.text('Passenger report'), findsOneWidget);
      expect(find.text('3 min ago'), findsOneWidget);
      expect(find.text('1 passenger sharing'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('route-validated GPS shows verified tier', (tester) async {
      await pumpBadge(
        tester,
        hasGps: true,
        routeValidated: true,
        reportedAt: DateTime.now(),
      );
      expect(find.text('Passenger GPS (verified)'), findsOneWidget);
      expect(find.text('Just now'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
