import 'dart:math' as math;

/// Prayer-time calculation — pure Dart solar astronomy (NOAA/Meeus
/// low-precision solar position), computed on-device.
///
/// Method (stated in the UI small print): Fajr and Isha at a solar
/// depression of 18°, Asr by the Hanafi shadow factor (2) — the
/// convention used by the Islamic Foundation Bangladesh timetable.
/// Maghrib = sunset (upper limb, −0.833°). Times are calculated,
/// never hardcoded; published timetables may differ by a few
/// minutes (precautionary additions vary by publisher).
///
/// Pure logic, unit-tested against independently computed
/// astronomical values for Dhaka.

/// The five daily prayers (+ sunrise, shown for reference).
enum PrayerName { fajr, sunrise, dhuhr, asr, maghrib, isha }

class PrayerTime {
  const PrayerTime({required this.name, required this.time});

  final PrayerName name;
  final DateTime time;

  String get nameKey => switch (name) {
        PrayerName.fajr => 'prayer_fajr',
        PrayerName.sunrise => 'prayer_sunrise',
        PrayerName.dhuhr => 'prayer_dhuhr',
        PrayerName.asr => 'prayer_asr',
        PrayerName.maghrib => 'prayer_maghrib',
        PrayerName.isha => 'prayer_isha',
      };
}

/// Solar declination (degrees) and equation of time (minutes) for a
/// Julian day — NOAA solar-calculator formulation.
({double declinationDeg, double equationOfTimeMin}) _sunPosition(
  double julianDay,
) {
  final t = (julianDay - 2451545.0) / 36525.0;
  final l0 = (280.46646 + t * (36000.76983 + 0.0003032 * t)) % 360;
  final m = 357.52911 + t * (35999.05029 - 0.0001537 * t);
  final e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t);
  final mRad = _rad(m);
  final c = (1.914602 - t * (0.004817 + 0.000014 * t)) * math.sin(mRad) +
      (0.019993 - 0.000101 * t) * math.sin(2 * mRad) +
      0.000289 * math.sin(3 * mRad);
  final trueLong = l0 + c;
  final omega = 125.04 - 1934.136 * t;
  final lambda = trueLong - 0.00569 - 0.00478 * math.sin(_rad(omega));
  final eps0 = 23 +
      (26 +
              (21.448 -
                      t * (46.815 + t * (0.00059 - t * 0.001813))) /
                  60) /
          60;
  final eps = eps0 + 0.00256 * math.cos(_rad(omega));
  final declination = _deg(math.asin(
    math.sin(_rad(eps)) * math.sin(_rad(lambda)),
  ));
  final y = math.pow(math.tan(_rad(eps / 2)), 2).toDouble();
  final equationOfTime = 4 *
      _deg(
        y * math.sin(_rad(2 * l0)) -
            2 * e * math.sin(mRad) +
            4 * e * y * math.sin(mRad) * math.cos(_rad(2 * l0)) -
            0.5 * y * y * math.sin(_rad(4 * l0)) -
            1.25 * e * e * math.sin(_rad(2 * mRad)),
      );
  return (declinationDeg: declination, equationOfTimeMin: equationOfTime);
}

double _rad(double deg) => deg * math.pi / 180;
double _deg(double rad) => rad * 180 / math.pi;

/// Julian day number for a civil date at noon UT (sufficient for
/// prayer-time precision).
double _julianDay(DateTime date) {
  var y = date.year;
  var m = date.month;
  final d = date.day;
  if (m <= 2) {
    y -= 1;
    m += 12;
  }
  final a = y ~/ 100;
  final b = 2 - a + a ~/ 4;
  return (365.25 * (y + 4716)).floor() +
      (30.6001 * (m + 1)).floor() +
      d +
      b -
      1524.5;
}

/// Hour angle (degrees) at which the sun reaches [altitudeDeg].
double _hourAngleDeg(double latitude, double declination, double altitudeDeg) {
  final cosH = (math.sin(_rad(altitudeDeg)) -
          math.sin(_rad(latitude)) * math.sin(_rad(declination))) /
      (math.cos(_rad(latitude)) * math.cos(_rad(declination)));
  return _deg(math.acos(cosH.clamp(-1.0, 1.0)));
}

/// Computes the day's prayer times for a location.
///
/// [utcOffsetHours] defaults to Bangladesh Standard Time (+6).
/// [fajrAngle]/[ishaAngle] are solar depression angles in degrees.
/// [asrShadowFactor] 2 = Hanafi (Bangladesh convention), 1 = Shafi'i.
List<PrayerTime> computePrayerTimes({
  required DateTime date,
  required double latitude,
  required double longitude,
  double utcOffsetHours = 6,
  double fajrAngle = 18,
  double ishaAngle = 18,
  int asrShadowFactor = 2,
}) {
  final sun = _sunPosition(_julianDay(date) + 0.5);
  final decl = sun.declinationDeg;
  // Solar noon in local minutes.
  final noonMinutes =
      720 - 4 * longitude - sun.equationOfTimeMin + utcOffsetHours * 60;

  DateTime atAltitude(double altitudeDeg, {required bool morning}) {
    final h = _hourAngleDeg(latitude, decl, altitudeDeg);
    final minutes = morning ? noonMinutes - 4 * h : noonMinutes + 4 * h;
    return DateTime(date.year, date.month, date.day)
        .add(Duration(minutes: minutes.round()));
  }

  // Asr: sun altitude where an object's shadow equals
  // factor × height + its noon shadow.
  final noonAltitude = 90 - (latitude - decl).abs();
  final asrAltitude = _deg(math.atan(
    1 / (asrShadowFactor + math.tan(_rad(90 - noonAltitude))),
  ));

  return [
    PrayerTime(name: PrayerName.fajr, time: atAltitude(-fajrAngle, morning: true)),
    PrayerTime(name: PrayerName.sunrise, time: atAltitude(-0.833, morning: true)),
    PrayerTime(
      name: PrayerName.dhuhr,
      time: DateTime(date.year, date.month, date.day)
          .add(Duration(minutes: noonMinutes.round())),
    ),
    PrayerTime(name: PrayerName.asr, time: atAltitude(asrAltitude, morning: false)),
    PrayerTime(name: PrayerName.maghrib, time: atAltitude(-0.833, morning: false)),
    PrayerTime(name: PrayerName.isha, time: atAltitude(-ishaAngle, morning: false)),
  ];
}

/// The next prayer at or after [now] from today's list; when all of
/// today's prayers have passed, returns tomorrow's Fajr (computed
/// for the same location).
({PrayerTime prayer, bool isTomorrow}) nextPrayer({
  required DateTime now,
  required double latitude,
  required double longitude,
  double utcOffsetHours = 6,
  double fajrAngle = 18,
  double ishaAngle = 18,
  int asrShadowFactor = 2,
}) {
  final today = computePrayerTimes(
    date: now,
    latitude: latitude,
    longitude: longitude,
    utcOffsetHours: utcOffsetHours,
    fajrAngle: fajrAngle,
    ishaAngle: ishaAngle,
    asrShadowFactor: asrShadowFactor,
  );
  for (final prayer in today) {
    if (prayer.name == PrayerName.sunrise) continue;
    if (!prayer.time.isBefore(now)) {
      return (prayer: prayer, isTomorrow: false);
    }
  }
  final tomorrow = computePrayerTimes(
    date: now.add(const Duration(days: 1)),
    latitude: latitude,
    longitude: longitude,
    utcOffsetHours: utcOffsetHours,
    fajrAngle: fajrAngle,
    ishaAngle: ishaAngle,
    asrShadowFactor: asrShadowFactor,
  );
  return (prayer: tomorrow.first, isTomorrow: true);
}

/// Human countdown text parts (hours/minutes) until [target].
({int hours, int minutes}) countdownParts(DateTime now, DateTime target) {
  final diff = target.difference(now);
  if (diff.isNegative) return (hours: 0, minutes: 0);
  return (hours: diff.inHours, minutes: diff.inMinutes % 60);
}
