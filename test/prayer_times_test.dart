import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/services/prayer_times.dart';

void main() {
  // Dhaka, 2 December 2026. Reference values computed independently
  // with the NOAA solar algorithm (declination −21.99°, equation of
  // time +10.6 min): solar noon 11:48, sunrise 06:25, sunset 17:11.
  // Fajr/Isha at 18° depression; Asr Hanafi (shadow factor 2) — the
  // Islamic Foundation Bangladesh convention. Tolerance ±3 minutes
  // absorbs rounding; published timetables may add precautionary
  // minutes and differ slightly.
  final date = DateTime(2026, 12, 2);
  const lat = 23.8103;
  const lng = 90.4125;

  DateTime hm(int h, int m) => DateTime(2026, 12, 2, h, m);

  void expectNear(DateTime actual, DateTime expected, String label) {
    final diff = actual.difference(expected).inMinutes.abs();
    expect(diff, lessThanOrEqualTo(3),
        reason: '$label: got $actual, expected ~$expected');
  }

  group('computePrayerTimes (Dhaka 2026-12-02)', () {
    final times = computePrayerTimes(date: date, latitude: lat, longitude: lng);
    PrayerTime byName(PrayerName name) =>
        times.firstWhere((p) => p.name == name);

    test('returns six entries in chronological order', () {
      expect(times.length, 6);
      for (var i = 1; i < times.length; i++) {
        expect(times[i].time.isAfter(times[i - 1].time), isTrue);
      }
    });

    test('matches astronomical reference within 3 minutes', () {
      expectNear(byName(PrayerName.fajr).time, hm(5, 5), 'Fajr');
      expectNear(byName(PrayerName.sunrise).time, hm(6, 25), 'Sunrise');
      expectNear(byName(PrayerName.dhuhr).time, hm(11, 48), 'Dhuhr');
      expectNear(byName(PrayerName.asr).time, hm(15, 35), 'Asr (Hanafi)');
      expectNear(byName(PrayerName.maghrib).time, hm(17, 11), 'Maghrib');
      expectNear(byName(PrayerName.isha).time, hm(18, 31), 'Isha');
    });

    test('Shafi\'i Asr (factor 1) is earlier than Hanafi Asr', () {
      final shafii = computePrayerTimes(
        date: date,
        latitude: lat,
        longitude: lng,
        asrShadowFactor: 1,
      ).firstWhere((p) => p.name == PrayerName.asr);
      expectNear(shafii.time, hm(14, 50), 'Asr (Shafi\'i)');
      expect(shafii.time.isBefore(byName(PrayerName.asr).time), isTrue);
    });

    test('summer day is longer: Fajr earlier, Maghrib later', () {
      final summer = computePrayerTimes(
        date: DateTime(2026, 6, 15),
        latitude: lat,
        longitude: lng,
      );
      final summerFajr = summer.firstWhere((p) => p.name == PrayerName.fajr);
      final summerMaghrib =
          summer.firstWhere((p) => p.name == PrayerName.maghrib);
      expect(
        summerFajr.time.hour * 60 + summerFajr.time.minute,
        lessThan(5 * 60 + 5),
      );
      expect(
        summerMaghrib.time.hour * 60 + summerMaghrib.time.minute,
        greaterThan(17 * 60 + 11),
      );
    });

    test('eastern longitude shifts times earlier', () {
      final east = computePrayerTimes(
        date: date,
        latitude: lat,
        longitude: lng + 1,
      );
      final eastDhuhr = east.firstWhere((p) => p.name == PrayerName.dhuhr);
      // 1° east ≈ 4 minutes earlier solar noon.
      expectNear(eastDhuhr.time, hm(11, 44), 'Dhuhr +1°E');
    });
  });

  group('nextPrayer', () {
    test('before Fajr: next is Fajr today', () {
      final result = nextPrayer(
        now: hm(4, 0),
        latitude: lat,
        longitude: lng,
      );
      expect(result.prayer.name, PrayerName.fajr);
      expect(result.isTomorrow, isFalse);
    });

    test('midday: next is Asr', () {
      final result = nextPrayer(
        now: hm(13, 0),
        latitude: lat,
        longitude: lng,
      );
      expect(result.prayer.name, PrayerName.asr);
      expect(result.isTomorrow, isFalse);
    });

    test('after Isha: next is tomorrow\'s Fajr', () {
      final result = nextPrayer(
        now: hm(21, 0),
        latitude: lat,
        longitude: lng,
      );
      expect(result.prayer.name, PrayerName.fajr);
      expect(result.isTomorrow, isTrue);
      expect(result.prayer.time.day, 3);
    });

    test('sunrise is never returned as the next prayer', () {
      final result = nextPrayer(
        now: hm(6, 0),
        latitude: lat,
        longitude: lng,
      );
      expect(result.prayer.name, PrayerName.dhuhr);
    });
  });

  group('countdownParts', () {
    test('splits hours and minutes', () {
      final parts = countdownParts(hm(10, 0), hm(11, 48));
      expect(parts.hours, 1);
      expect(parts.minutes, 48);
    });

    test('past targets clamp to zero', () {
      final parts = countdownParts(hm(12, 0), hm(11, 0));
      expect(parts.hours, 0);
      expect(parts.minutes, 0);
    });
  });
}
