import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/services/search_match.dart';

Station _station(
  int id,
  String nameEn,
  String nameBn, {
  String? code,
  String? slug,
}) =>
    Station(
      id: id,
      slug: slug ?? nameEn.toLowerCase().replaceAll(' ', '-'),
      nameEn: nameEn,
      nameBn: nameBn,
      code: code,
    );

void main() {
  group('normalizeForSearch', () {
    test('lowercases and strips Latin diacritics', () {
      expect(normalizeForSearch('Café'), 'cafe');
      expect(normalizeForSearch('DHAKA'), 'dhaka');
    });

    test('converts Bangla digits to Latin digits', () {
      expect(normalizeForSearch('৭৫২'), '752');
    });

    test('drops punctuation and slug hyphens', () {
      expect(normalizeForSearch("Cox's Bazar"), 'coxs bazar');
      expect(normalizeForSearch('coxs-bazar'), 'coxs bazar');
    });

    test('Bangla nukta variants normalize together', () {
      // য় written with nukta vs য without.
      expect(normalizeForSearch('ময়মনসিংহ'), normalizeForSearch('মযমনসিংহ'));
    });
  });

  group('matchTier', () {
    test('exact, prefix, word-prefix, contains', () {
      expect(matchTier('dhaka', 'dhaka'), 0);
      expect(matchTier('dha', 'dhaka'), 1);
      expect(matchTier('bazar', 'coxs bazar'), 2);
      expect(matchTier('haka', 'dhaka'), 3);
    });

    test('fuzzy tolerates up to two edits', () {
      expect(matchTier('gaibanda', 'gaibandha'), 4);
      expect(matchTier('chattogrm', 'chattogram'), 4);
      expect(matchTier('xyzqq', 'dhaka'), isNull);
    });

    test('short queries do not fuzzy-match', () {
      expect(matchTier('dka', 'dhaka'), isNull);
    });
  });

  group('rankStations', () {
    final stations = [
      _station(148, 'Gaibandha', 'গাইবান্ধা'),
      _station(123, 'Dhaka', 'ঢাকা'),
      _station(460, 'Elenga', 'এলেঙ্গা', code: 'ELE'),
      _station(97, 'Chatmohar', 'চাটমোহর'),
    ];

    test('empty query returns all stations unchanged', () {
      expect(rankStations(stations, '').length, stations.length);
    });

    test('matches Bangla names', () {
      final results = rankStations(stations, 'গাইবান্ধা');
      expect(results.first.nameEn, 'Gaibandha');
    });

    test('matches station code', () {
      final results = rankStations(stations, 'ele');
      expect(results.map((s) => s.nameEn), contains('Elenga'));
    });

    test('misspellings still find the station', () {
      final results = rankStations(stations, 'gaibanda');
      expect(results.first.nameEn, 'Gaibandha');
    });

    test('exact match ranks before contains match', () {
      final results = rankStations(stations, 'dhaka');
      expect(results.first.nameEn, 'Dhaka');
    });

    test('no match returns empty', () {
      expect(rankStations(stations, 'zzzzzz'), isEmpty);
    });
  });

  group('rankTrains', () {
    final trains = [
      const TrainSummary(
        id: 1,
        slug: 'lalmoni-express',
        trainNumber: '752',
        nameEn: 'Lalmoni Express',
        nameBn: 'লালমনি এক্সপ্রেস',
        scheduleAvailable: true,
      ),
      const TrainSummary(
        id: 2,
        slug: 'subarna-express',
        trainNumber: '701',
        nameEn: 'Subarna Express',
        nameBn: 'সুবর্ণ এক্সপ্রেস',
        scheduleAvailable: true,
      ),
    ];

    test('matches train number typed in Bangla digits', () {
      final results = rankTrains(trains, '৭৫২');
      expect(results.first.trainNumber, '752');
    });

    test('matches Bangla train name', () {
      final results = rankTrains(trains, 'সুবর্ণ');
      expect(results.first.trainNumber, '701');
    });

    test('bestStationMatch resolves free text', () {
      final stations = [
        _station(123, 'Dhaka', 'ঢাকা'),
        _station(148, 'Gaibandha', 'গাইবান্ধা'),
      ];
      expect(bestStationMatch(stations, 'gaibanda')?.nameEn, 'Gaibandha');
      expect(bestStationMatch(stations, 'nowhereville'), isNull);
    });
  });
}
