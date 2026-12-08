import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/l10n/app_strings.dart';
import 'package:train_tracker_bd/models/train.dart';
import 'package:train_tracker_bd/providers/app_state.dart';
import 'package:train_tracker_bd/widgets/fare_label.dart';

void main() {
  final en = AppStrings('en');
  final state = AppState();

  group('fareAmountText', () {
    test('computed fares carry the "~" prefix', () {
      const fare = Fare(
        travelClass: 'shovon_chair',
        fareBdt: 595,
        source: 'computed_official_rate',
      );
      expect(fareAmountText(fare, en, state), '~৳595');
    });

    test('published fares carry no "~"', () {
      const fare = Fare(
        travelClass: 'shovon_chair',
        fareBdt: 595,
        source: 'published_chart',
      );
      expect(fareAmountText(fare, en, state), '৳595');
    });

    test('unknown-source fares carry no "~"', () {
      const fare = Fare(travelClass: 'shovon_chair', fareBdt: 595);
      expect(fareAmountText(fare, en, state), '৳595');
    });
  });

  group('fareIncludesVat', () {
    test('AC classes include 15% VAT', () {
      for (final travelClass in ['snigdha', 'ac_seat', 'ac_berth']) {
        expect(
          fareIncludesVat(Fare(travelClass: travelClass, fareBdt: 100)),
          isTrue,
          reason: travelClass,
        );
      }
    });

    test('non-AC classes do not claim VAT inclusion', () {
      for (final travelClass in ['shovon_chair', 'shovon', 'mail']) {
        expect(
          fareIncludesVat(Fare(travelClass: travelClass, fareBdt: 100)),
          isFalse,
          reason: travelClass,
        );
      }
    });
  });

  group('fareOnlineTotalBdt', () {
    test('adds only the Tk 20 service charge (VAT never re-added)', () {
      const acFare = Fare(
        travelClass: 'snigdha',
        fareBdt: 1000,
        source: 'computed_official_rate',
      );
      // 1000 + 20 service charge; NOT 1000 * 1.15 + 20.
      expect(fareOnlineTotalBdt(acFare), 1020);
    });
  });

  group('AppState time and digit helpers', () {
    test('formatTimetableTime respects 12/24 preference', () async {
      final s = AppState();
      expect(s.formatTimetableTime('13:05:00'), contains('1:05'));
      await s.setClockFormat('24');
      expect(s.formatTimetableTime('13:05:00'), '13:05');
    });

    test('formatTimetableTime never invents a time', () {
      final s = AppState();
      expect(s.formatTimetableTime(null), '');
      expect(s.formatTimetableTime('not-a-time'), 'not-a-time');
    });

    test('toBnDigits converts only in Bangla mode', () async {
      final s = AppState();
      expect(s.toBnDigits('752'), '752');
      await s.setLanguage('bn');
      expect(s.toBnDigits('752'), '৭৫২');
      expect(s.formatNumber(131), '১৩১');
    });
  });
}
