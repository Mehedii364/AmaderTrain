import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:train_tracker_bd/map/map_layers.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/services/journey_feel_data.dart';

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
}) => TrainStop(
  station: _station(id, coords: coords),
  stopSequence: id,
  arrivalTime: arr,
  departureTime: dep,
  distanceKm: km,
  dayOffset: dayOffset,
);

TrainDetail _detail(
  List<TrainStop> stops, {
  String? offDay,
  bool scheduleAvailable = true,
  List<Fare> fares = const [],
}) => TrainDetail(
  train: TrainSummary(
    id: 205,
    slug: '752-lalmoni-express',
    trainNumber: '752',
    nameEn: 'Lalmoni Express',
    nameBn: 'লালমনি এক্সপ্রেস',
    offDay: offDay,
    scheduleAvailable: scheduleAvailable,
  ),
  stops: stops,
  fares: fares,
  scheduleAvailable: scheduleAvailable,
);

void main() {
  group('journeyFeelEligible', () {
    test('accepts two stops even without any coordinates', () {
      final detail = _detail([
        _stop(1, coords: false, dep: '10:40:00'),
        _stop(2, coords: false, arr: '19:55:00'),
      ]);
      expect(journeyFeelEligible(detail), isTrue);
    });

    test('rejects fewer than 2 stops', () {
      expect(
        journeyFeelEligible(_detail([_stop(1, dep: '10:40:00')])),
        isFalse,
      );
      expect(journeyFeelEligible(_detail(const [])), isFalse);
    });

    test('rejects a train without a published schedule', () {
      final detail = _detail([
        _stop(1, dep: '10:40:00'),
        _stop(2, arr: '19:55:00'),
      ], scheduleAvailable: false);
      expect(journeyFeelEligible(detail), isFalse);
    });
  });

  group('journeyFeelHasAcClass', () {
    final stops = [_stop(1, dep: '10:40:00'), _stop(2, arr: '19:55:00')];

    test('true for AC fare classes (EN and Bangla wording)', () {
      for (final cls in ['Snigdha', 'AC Seat', 'AC Berth', 'স্নিগ্ধা', 'এসি সিট']) {
        final detail = _detail(
          stops,
          fares: [Fare(travelClass: cls, fareBdt: 100)],
        );
        expect(journeyFeelHasAcClass(detail), isTrue, reason: cls);
      }
    });

    test('false for non-AC classes and for missing fare data', () {
      final detail = _detail(
        stops,
        fares: const [
          Fare(travelClass: 'Shovon Chair', fareBdt: 100),
          Fare(travelClass: 'mail', fareBdt: 50),
        ],
      );
      expect(journeyFeelHasAcClass(detail), isFalse);
      expect(journeyFeelHasAcClass(_detail(stops)), isFalse);
    });

    test('payload carries has_ac_class for the engine', () {
      final detail = _detail(
        stops,
        fares: const [Fare(travelClass: 'Snigdha', fareBdt: 100)],
      );
      final payload = buildJourneyFeelPayload(
        detail: detail,
        now: DateTime(2026, 12, 8, 12),
        offDayLabel: '',
      );
      expect((payload['train'] as Map)['has_ac_class'], isTrue);
    });
  });

  group('journeyFeelStoppageMinutes', () {
    test('computes a normal stoppage', () {
      expect(
        journeyFeelStoppageMinutes(_stop(1, arr: '12:27:00', dep: '12:29:00')),
        2,
      );
      expect(
        journeyFeelStoppageMinutes(_stop(1, arr: '19:32:00', dep: '19:37:00')),
        5,
      );
    });

    test('returns null when either time is missing', () {
      expect(journeyFeelStoppageMinutes(_stop(1, dep: '10:40:00')), isNull);
      expect(journeyFeelStoppageMinutes(_stop(1, arr: '19:55:00')), isNull);
      expect(journeyFeelStoppageMinutes(_stop(1)), isNull);
    });

    test('wraps a past-midnight stoppage by one day', () {
      expect(
        journeyFeelStoppageMinutes(_stop(1, arr: '23:58:00', dep: '00:03:00')),
        5,
      );
    });

    test('zero stoppage stays zero', () {
      expect(
        journeyFeelStoppageMinutes(_stop(1, arr: '12:00:00', dep: '12:00:00')),
        0,
      );
    });
  });

  group('selectJourneyFeelJourney', () {
    final detail = _detail([
      _stop(1, dep: '10:40:00', km: 0),
      _stop(2, arr: '12:27:00', dep: '12:29:00', km: 70.1),
      _stop(3, arr: '19:55:00', km: 455.4),
    ], offDay: 'Saturday');

    test('flags the weekly off-day and the next running day', () {
      // 2026-12-12 is a Saturday.
      final journey = selectJourneyFeelJourney(
        detail: detail,
        now: DateTime(2026, 12, 12, 11, 0),
      );
      expect(journey.offDayToday, isTrue);
      expect(journey.runningNow, isFalse);
      expect(journey.isPreview, isTrue);
      expect(journey.nextRunningDate, DateTime(2026, 12, 13));
    });

    test('running inside the scheduled span on a running day', () {
      // 2026-12-08 is a Tuesday; 12:00 is inside 10:40–19:55.
      final journey = selectJourneyFeelJourney(
        detail: detail,
        now: DateTime(2026, 12, 8, 12, 0),
      );
      expect(journey.offDayToday, isFalse);
      expect(journey.runningNow, isTrue);
      expect(journey.isPreview, isFalse);
      expect(journey.nextRunningDate, DateTime(2026, 12, 8));
    });

    test('before departure is a preview, not running', () {
      final journey = selectJourneyFeelJourney(
        detail: detail,
        now: DateTime(2026, 12, 8, 9, 0),
      );
      expect(journey.offDayToday, isFalse);
      expect(journey.runningNow, isFalse);
      expect(journey.isPreview, isTrue);
    });

    test('no off-day means it runs every day', () {
      final daily = _detail([
        _stop(1, dep: '10:40:00', km: 0),
        _stop(2, arr: '19:55:00', km: 455.4),
      ]);
      final journey = selectJourneyFeelJourney(
        detail: daily,
        now: DateTime(2026, 12, 12, 12, 0),
      );
      expect(journey.offDayToday, isFalse);
      expect(journey.runningNow, isTrue);
    });
  });

  group('journeyFeelEngineKms', () {
    test('keeps verified anchors and interpolates gaps', () {
      final kms = journeyFeelEngineKms([
        _stop(1, km: 0),
        _stop(2),
        _stop(3, km: 100),
        _stop(4),
        _stop(5, km: 160),
      ]);
      expect(kms, [0, 50, 100, 130, 160]);
    });

    test('schematic spacing when no distance is verified', () {
      final kms = journeyFeelEngineKms([_stop(1), _stop(2), _stop(3)]);
      expect(kms, [0, 25, 50]);
    });

    test('extends past the last anchor and stays increasing', () {
      final kms = journeyFeelEngineKms([
        _stop(1, km: 0),
        _stop(2, km: 40),
        _stop(3),
        _stop(4),
      ]);
      expect(kms, [0, 40, 80, 120]);
    });

    test('duplicate verified distances still pace forward', () {
      final kms = journeyFeelEngineKms([
        _stop(1, km: 0),
        _stop(2, km: 50),
        _stop(3, km: 50),
      ]);
      expect(kms[2], greaterThan(kms[1]));
    });

    test('empty stop list gives an empty pacing list', () {
      expect(journeyFeelEngineKms(const []), isEmpty);
    });
  });

  group('buildJourneyFeelPayload', () {
    final detail = _detail([
      _stop(1, dep: '10:40:00', km: 0),
      _stop(2, coords: false, arr: '12:27:00', dep: '12:29:00'),
      _stop(3, arr: '19:55:00', km: 455.4),
    ], offDay: 'Saturday');

    test('carries train, stops and honest nulls', () {
      final payload = buildJourneyFeelPayload(
        detail: detail,
        now: DateTime(2026, 12, 8, 12, 0),
        offDayLabel: 'শনিবার',
      );
      final train = payload['train'] as Map<String, dynamic>;
      expect(train['no'], '752');
      expect(train['no_bn'], '৭৫২');
      expect(train['name_bn'], 'লালমনি এক্সপ্রেস');
      expect(train['offday_bn'], 'শনিবার');
      expect(payload['delayMinutes'], isNull);
      expect(payload['offDayToday'], isFalse);
      expect(payload['preview'], isFalse);
      expect(payload['runningNow'], isTrue);

      final stops = payload['stops'] as List<dynamic>;
      expect(stops.length, 3);
      final first = stops[0] as Map<String, dynamic>;
      expect(first['arr'], isNull);
      expect(first['dep'], '10:40');
      expect(first['distance_km'], 0);
      expect(first['km_verified'], isTrue);
      expect(first['stoppage_minutes'], isNull);

      final second = stops[1] as Map<String, dynamic>;
      expect(second['arr'], '12:27');
      expect(second['dep'], '12:29');
      expect(second['stoppage_minutes'], 2);
      expect(second['distance_km'], isNull);
      expect(second['km_verified'], isFalse);
      expect(second['hasCoordinates'], isFalse);
      expect(second['lat'], isNull);
      // Engine pacing distance is interpolated, never null.
      expect(second['km'], 227.7);

      final third = stops[2] as Map<String, dynamic>;
      expect(third['dep'], isNull);
      expect(third['distance_km'], 455.4);
    });

    test('off-day payload is a preview starting at the origin', () {
      final payload = buildJourneyFeelPayload(
        detail: detail,
        now: DateTime(2026, 12, 12, 12, 0),
        offDayLabel: 'শনিবার',
      );
      expect(payload['offDayToday'], isTrue);
      expect(payload['preview'], isTrue);
      expect(payload['runningNow'], isFalse);
      expect(payload['startIndex'], 0);
      expect(
        payload['nextRunningDayMs'],
        DateTime(2026, 12, 13).millisecondsSinceEpoch,
      );
    });

    test('passes a live-report delay through untouched', () {
      final payload = buildJourneyFeelPayload(
        detail: detail,
        now: DateTime(2026, 12, 8, 12, 0),
        offDayLabel: 'শনিবার',
        delayMinutes: 14,
      );
      expect(payload['delayMinutes'], 14);
    });

    test('start index follows the running journey', () {
      // 13:00 is after the 12:29 departure from stop 2.
      final payload = buildJourneyFeelPayload(
        detail: detail,
        now: DateTime(2026, 12, 8, 13, 0),
        offDayLabel: 'শনিবার',
      );
      expect(payload['startIndex'], 1);
    });
  });

  group('area graphics data (v2.18.3)', () {
    MapLayers layersWith({
      Map<int, StationMeta> stationMeta = const {},
      List<BridgeFeature> bridges = const [],
    }) => MapLayers(
      railLines: const [],
      roads: const [],
      bridges: bridges,
      crossings: const [],
      stationMeta: stationMeta,
      stats: const {},
    );

    BridgeFeature bridge(
      String id,
      double lat,
      double lng, {
      double? lengthM,
    }) => BridgeFeature(
      id: id,
      nameEn: 'Test Bridge $id',
      nameBn: 'টেস্ট সেতু $id',
      riverBn: 'টেস্ট নদী',
      riverEn: 'Test River',
      point: LatLng(lat, lng),
      points: const [],
      lengthM: lengthM,
      openedYear: null,
      major: true,
      confidence: 'verified',
    );

    test('without layers districts stay null and bridges empty', () {
      final detail = _detail([
        _stop(1, dep: '10:40', km: 0),
        _stop(2, arr: '12:27', dep: '12:29', km: 70.1),
        _stop(3, arr: '19:55', km: 455.4),
      ]);
      final payload = buildJourneyFeelPayload(
        detail: detail,
        now: DateTime(2026, 12, 8, 9, 0),
        offDayLabel: 'শনিবার',
      );
      final stops = payload['stops'] as List<dynamic>;
      final first = stops[0] as Map<String, dynamic>;
      expect(first['district_bn'], isNull);
      expect(first['district_en'], isNull);
      expect(first['junction'], isFalse);
      expect(payload['bridges'], isEmpty);
    });

    test('verified district and junction pass through from layers', () {
      final detail = _detail([
        _stop(1, dep: '10:40', km: 0),
        _stop(2, arr: '12:27', dep: '12:29', km: 70.1),
      ]);
      final payload = buildJourneyFeelPayload(
        detail: detail,
        now: DateTime(2026, 12, 8, 9, 0),
        offDayLabel: 'শনিবার',
        layers: layersWith(
          stationMeta: const {
            2: StationMeta(
              districtEn: 'Gaibandha',
              districtBn: 'গাইবান্ধা',
              junction: true,
              confidence: 'verified',
            ),
          },
        ),
      );
      final stops = payload['stops'] as List<dynamic>;
      final first = stops[0] as Map<String, dynamic>;
      final second = stops[1] as Map<String, dynamic>;
      expect(first['district_bn'], isNull);
      expect(second['district_bn'], 'গাইবান্ধা');
      expect(second['district_en'], 'Gaibandha');
      expect(second['junction'], isTrue);
    });

    test('a bridge on the route is placed between its stops', () {
      // Test stations: id1 (23.9, 90.5), id2 (24.0, 90.6),
      // id3 (24.1, 90.7). The bridge sits on segment 1-2.
      final detail = _detail([
        _stop(1, dep: '10:40', km: 0),
        _stop(2, arr: '12:27', dep: '12:29', km: 100),
        _stop(3, arr: '19:55', km: 200),
      ]);
      final bridges = journeyFeelBridges(
        detail: detail,
        engineKms: journeyFeelEngineKms(detail.stops),
        layers: layersWith(
          bridges: [bridge('b1', 23.95, 90.55, lengthM: 4800)],
        ),
      );
      expect(bridges, hasLength(1));
      final placed = bridges.single;
      expect(placed['name_bn'], 'টেস্ট সেতু b1');
      expect(placed['river_bn'], 'টেস্ট নদী');
      expect(placed['km0'] as double, lessThan(50));
      expect(placed['km1'] as double, greaterThan(50));
      expect(placed['km0'] as double, greaterThan(0));
      expect(placed['km1'] as double, lessThan(100));
    });

    test('a bridge far from the route is excluded', () {
      final detail = _detail([
        _stop(1, dep: '10:40', km: 0),
        _stop(2, arr: '12:27', dep: '12:29', km: 100),
      ]);
      final bridges = journeyFeelBridges(
        detail: detail,
        engineKms: journeyFeelEngineKms(detail.stops),
        layers: layersWith(bridges: [bridge('far', 20.0, 85.0)]),
      );
      expect(bridges, isEmpty);
    });

    test('no coordinates means no bridges, never invented ones', () {
      final detail = _detail([
        _stop(1, coords: false, dep: '10:40', km: 0),
        _stop(2, coords: false, arr: '12:27', km: 100),
      ]);
      final bridges = journeyFeelBridges(
        detail: detail,
        engineKms: journeyFeelEngineKms(detail.stops),
        layers: layersWith(bridges: [bridge('b1', 23.95, 90.55)]),
      );
      expect(bridges, isEmpty);
    });
  });
}
