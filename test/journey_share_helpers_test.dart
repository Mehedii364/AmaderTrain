import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/l10n/app_strings.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/services/journey_share_helpers.dart';

Station _station(int id, String slug, String nameEn) => Station(
      id: id,
      slug: slug,
      nameEn: nameEn,
      nameBn: '',
    );

TrainStop _stop(
  Station station,
  int sequence, {
  String? arrival,
  String? departure,
  int dayOffset = 0,
}) =>
    TrainStop(
      station: station,
      stopSequence: sequence,
      arrivalTime: arrival,
      departureTime: departure,
      dayOffset: dayOffset,
    );

TrainDetail _detail(List<TrainStop> stops, List<Fare> fares) => TrainDetail(
      train: const TrainSummary(
        id: 1,
        slug: 'example-express',
        trainNumber: '701',
        nameEn: 'Example Express',
        nameBn: 'উদাহরণ এক্সপ্রেস',
        scheduleAvailable: true,
      ),
      stops: stops,
      fares: fares,
      scheduleAvailable: true,
    );

void main() {
  final dhaka = _station(1, 'dhaka', 'Dhaka');
  final tongi = _station(2, 'tongi', 'Tongi');
  final chattogram = _station(3, 'chattogram', 'Chattogram');
  final stops = [
    _stop(dhaka, 1, departure: '08:00:00'),
    _stop(tongi, 2, arrival: '08:40:00', departure: '08:45:00'),
    _stop(chattogram, 3, arrival: '14:30:00'),
  ];
  final fares = [
    const Fare(
      fromStation: 'Dhaka',
      toStation: 'Chattogram',
      travelClass: 'snigdha',
      fareBdt: 900,
      source: 'computed_official_rate',
    ),
    const Fare(
      fromStation: 'Dhaka',
      toStation: 'Chattogram',
      travelClass: 'shovon_chair',
      fareBdt: 450,
      source: 'published_chart',
    ),
    const Fare(
      fromStation: 'Dhaka',
      toStation: 'Tongi',
      travelClass: 'shovon',
      fareBdt: 60,
    ),
    const Fare(
      fromStation: 'tongi',
      toStation: 'chattogram',
      travelClass: 'shovon',
      fareBdt: 400,
    ),
  ];

  group('stopTimeLabel', () {
    test('trims seconds and pads hours', () {
      expect(stopTimeLabel('08:05:00'), '08:05');
      expect(stopTimeLabel('8:05:00'), '08:05');
      expect(stopTimeLabel('23:59:59'), '23:59');
    });

    test('returns null for missing or malformed times', () {
      expect(stopTimeLabel(null), isNull);
      expect(stopTimeLabel(''), isNull);
      expect(stopTimeLabel('not-a-time'), isNull);
    });
  });

  group('fareSourceKey', () {
    test('maps provenance to the existing labels', () {
      expect(
        fareSourceKey(fares[1]),
        'fare_published_label',
      );
      expect(
        fareSourceKey(fares[0]),
        'fare_computed_label',
      );
    });

    test('unknown provenance is labelled unverified, never official', () {
      expect(fareSourceKey(fares[2]), 'fare_unverified');
      expect(
        fareSourceKey(
          const Fare(travelClass: 'shovon', fareBdt: 10, source: 'other'),
        ),
        'fare_unverified',
      );
    });
  });

  group('fare formatting', () {
    test('formatFareBdt keeps whole taka whole', () {
      expect(formatFareBdt(450), '450');
      expect(formatFareBdt(0), '0');
      expect(formatFareBdt(450.5), '450.50');
    });

    test('fareClassLabel localises known classes and keeps raw ones', () {
      const strings = AppStrings('en');
      expect(fareClassLabel('shovon_chair', strings), 'Shovon Chair');
      expect(fareClassLabel('mystery_class', strings), 'mystery_class');
    });

    test('dateOnlyLabel strips time parts and stays null when absent', () {
      expect(dateOnlyLabel('2026-12-03T10:00:00'), '2026-12-03');
      expect(dateOnlyLabel('2026-12-03 10:00:00'), '2026-12-03');
      expect(dateOnlyLabel('2026-12-03'), '2026-12-03');
      expect(dateOnlyLabel(null), isNull);
      expect(dateOnlyLabel(''), isNull);
    });
  });

  group('faresForLeg', () {
    test('returns only the exact leg, cheapest first', () {
      final detail = _detail(stops, fares);
      final leg = faresForLeg(detail, stops[0], stops[2]);
      expect(leg.length, 2);
      expect(leg.first.travelClass, 'shovon_chair');
      expect(leg.last.travelClass, 'snigdha');
    });

    test('matches slug labels as well as names', () {
      final detail = _detail(stops, fares);
      final leg = faresForLeg(detail, stops[1], stops[2]);
      expect(leg.length, 1);
      expect(leg.single.fareBdt, 400);
    });

    test('is empty for a reversed leg or a leg without fares', () {
      final detail = _detail(stops, fares);
      expect(faresForLeg(detail, stops[2], stops[0]), isEmpty);
      expect(faresForLeg(detail, stops[0], stops[0]), isEmpty);
      final noFares = _detail(stops, const []);
      expect(faresForLeg(noFares, stops[0], stops[2]), isEmpty);
    });
  });

  group('fare legs for the PDF', () {
    test('groupFaresByLeg groups and sorts inside each leg', () {
      final legs = groupFaresByLeg(fares);
      expect(legs.length, 3);
      final dhakaChattogram = legs.firstWhere(
        (leg) => leg.fromLabel == 'Dhaka' && leg.toLabel == 'Chattogram',
      );
      expect(dhakaChattogram.fares.first.fareBdt, 450);
      expect(dhakaChattogram.fares.last.fareBdt, 900);
    });

    test('sortedFareLegs orders legs along the route', () {
      final legs = sortedFareLegs(_detail(stops, fares));
      expect(legs.first.fromLabel, 'Dhaka');
      expect(legs.first.toLabel, 'Tongi');
      expect(legs.last.fromLabel, 'tongi');
    });

    test('resolveFareStationName localises and falls back honestly', () {
      expect(resolveFareStationName('Dhaka', stops, 'en'), 'Dhaka');
      expect(resolveFareStationName('nowhere', stops, 'en'), 'nowhere');
      expect(resolveFareStationName(null, stops, 'en'), '—');
    });

    test('stationSequenceForLabel resolves names and slugs', () {
      expect(stationSequenceForLabel('Tongi', stops), 2);
      expect(stationSequenceForLabel('tongi', stops), 2);
      expect(stationSequenceForLabel('nowhere', stops), isNull);
    });
  });

  group('JourneyShareData.fromStops', () {
    test('uses departure at origin and arrival at destination', () {
      final data = JourneyShareData.fromStops(
        detail: _detail(stops, fares),
        fromStop: stops[0],
        toStop: stops[2],
        journeyDate: DateTime(2026, 12, 3, 18, 30),
        fare: fares[1],
      );
      expect(data.departureTime, '08:00:00');
      expect(data.arrivalTime, '14:30:00');
      expect(data.arrivalDayOffset, 0);
      expect(data.journeyDate, DateTime(2026, 12, 3));
      expect(data.trainNameFor('bn'), 'উদাহরণ এক্সপ্রেস');
      expect(data.trainNameFor('en'), 'Example Express');
    });

    test('falls back to the other time and computes next-day arrival', () {
      final overnightStops = [
        _stop(dhaka, 1, arrival: '22:00:00'),
        _stop(chattogram, 2, departure: '05:30:00', dayOffset: 1),
      ];
      final data = JourneyShareData.fromStops(
        detail: _detail(overnightStops, const []),
        fromStop: overnightStops[0],
        toStop: overnightStops[1],
        journeyDate: DateTime(2026, 12, 3),
      );
      expect(data.departureTime, '22:00:00');
      expect(data.arrivalTime, '05:30:00');
      expect(data.arrivalDayOffset, 1);
      expect(data.fare, isNull);
    });
  });

  group('misc helpers', () {
    test('formatDistanceKm hides unknown distances', () {
      const strings = AppStrings('en');
      expect(formatDistanceKm(null, strings), '—');
      expect(formatDistanceKm(120, strings), '120 km');
      expect(formatDistanceKm(120.46, strings), '120.5 km');
    });

    test('formatDateLong and formatDateShort include the year', () {
      expect(formatDateLong(DateTime(2026, 12, 3), 'en'), contains('2026'));
      expect(formatDateShort(DateTime(2026, 12, 3), 'en'), '3 Dec 2026');
    });

    test('safeFileSlug strips unsafe characters', () {
      expect(safeFileSlug('701'), '701');
      expect(safeFileSlug('70/1 x'), '70-1-x');
      expect(safeFileSlug(''), 'train');
    });

    test('sortedStops orders by sequence without mutating the detail', () {
      final detail = _detail([stops[2], stops[0], stops[1]], const []);
      final sorted = sortedStops(detail);
      expect(sorted.map((s) => s.stopSequence), [1, 2, 3]);
      expect(detail.stops.first.stopSequence, 3);
    });
  });
}
