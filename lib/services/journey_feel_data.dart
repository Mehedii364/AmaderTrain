import '../models/journey.dart';
import '../models/train.dart';
import 'ride_3d_web_data.dart';

/// Data bridge for Journey Feel (যাত্রার অনুভূতি, v2.18.1).
///
/// Pure Dart (no Flutter imports) so the eligibility rule, the
/// stoppage math and the payload shape are unit-tested in
/// test/journey_feel_data_test.dart.
///
/// Honesty rules, same as the rest of the app:
/// - Journey Feel is a passenger-seat experience of the timetable:
///   the scene stops at EVERY scheduled stop of the selected train
///   (Timetable 54 stop list) and the position is a timetable
///   interpolation labelled আনুমানিক — never live GPS. A passenger
///   live-report delay only shifts the displayed clock/ETA; delay
///   is never invented.
/// - Unlike the real-3D ride, Journey Feel needs no station
///   coordinates (the station scenes are schematic), so any train
///   with a published schedule and at least 2 stops can open it.
/// - Stops without verified times or distances are passed through
///   as null; stoppage (যাত্রাবিরতি) is computed only when both an
///   arrival and a departure exist. The engine still needs a km
///   per stop to pace the scene, so [journeyFeelEngineKms] derives
///   schematic pacing distances by interpolation between verified
///   anchors — those values pace the animation only and are never
///   displayed as verified distances (the payload keeps the real
///   `distance_km` beside them, null when unverified).
/// - On the train's weekly off-day the journey opens with
///   আজ চলবে না plus the next running day, and plays as a
///   timetable preview (সময়সূচি প্রিভিউ).

/// Whether Journey Feel can be offered for this train.
bool journeyFeelEligible(TrainDetail detail) {
  return detail.scheduleAvailable && detail.stops.length >= 2;
}

/// Stoppage (যাত্রাবিরতি) in minutes at [stop], or null when it
/// cannot be computed honestly (missing arrival or departure).
/// A departure earlier than the arrival is a past-midnight
/// stoppage and wraps by one day.
int? journeyFeelStoppageMinutes(TrainStop stop) {
  final arr = parseTimetableTime(stop.arrivalTime);
  final dep = parseTimetableTime(stop.departureTime);
  if (arr == null || dep == null) return null;
  var minutes = dep.inMinutes - arr.inMinutes;
  if (minutes < 0) minutes += 24 * 60;
  return minutes;
}

const List<String> _weekdayNames = <String>[
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

bool _isOffDay(TrainDetail detail, DateTime date) {
  final offDay = detail.train.offDay;
  if (offDay == null || offDay.isEmpty) return false;
  return offDay.toLowerCase() == _weekdayNames[date.weekday - 1].toLowerCase();
}

/// The journey Journey Feel should show right now.
class JourneyFeelJourney {
  const JourneyFeelJourney({
    required this.journeyDate,
    required this.offDayToday,
    required this.nextRunningDate,
    required this.runningNow,
  });

  /// Local midnight of the journey's departure date.
  final DateTime journeyDate;

  /// True when today is the train's weekly off-day and no journey
  /// from yesterday is still running.
  final bool offDayToday;

  /// First date (today or later) the train runs again. Equals
  /// [journeyDate] when the train runs today.
  final DateTime nextRunningDate;

  /// True when [now] falls inside this journey's scheduled span
  /// (first departure .. final arrival) on a running day. When
  /// false the scene is a timetable preview.
  final bool runningNow;

  /// True when the scene must be labelled সময়সূচি প্রিভিউ.
  bool get isPreview => offDayToday || !runningNow;
}

/// Picks the journey to display, reusing the 3D ride's selection
/// (yesterday's journey while an overnight train is still running,
/// otherwise today's) and adding the next-running-day and
/// running-now facts the Journey Feel HUD needs.
JourneyFeelJourney selectJourneyFeelJourney({
  required TrainDetail detail,
  required DateTime now,
}) {
  final base = selectRide3dWebJourney(detail: detail, now: now);
  final today = DateTime(now.year, now.month, now.day);
  var nextRunning = today;
  if (base.offDayToday) {
    // One weekly off-day: the next running day is within a week.
    for (var i = 1; i <= 7; i++) {
      final candidate = today.add(Duration(days: i));
      if (!_isOffDay(detail, candidate)) {
        nextRunning = candidate;
        break;
      }
    }
  }
  var runningNow = false;
  if (!base.offDayToday && detail.stops.isNotEmpty) {
    final dep =
        stopDateTime(detail.stops.first, base.journeyDate, useArrival: false);
    final arr =
        stopDateTime(detail.stops.last, base.journeyDate, useArrival: true);
    if (dep != null && arr != null) {
      runningNow = !now.isBefore(dep) && !now.isAfter(arr);
    }
  }
  return JourneyFeelJourney(
    journeyDate: base.journeyDate,
    offDayToday: base.offDayToday,
    nextRunningDate: nextRunning,
    runningNow: runningNow,
  );
}

/// Schematic pacing distance (km) per stop for the scene engine.
///
/// Verified `distanceKm` anchors are kept as-is; gaps are filled
/// by linear interpolation between the surrounding anchors, and
/// leading/trailing gaps by extending the nearest anchor slope
/// (or a plain 25 km step when the timetable carries no verified
/// distance at all). The result is strictly increasing so every
/// segment has positive length. These values pace the animation
/// only — callers must not present them as verified distances.
List<double> journeyFeelEngineKms(List<TrainStop> stops) {
  final n = stops.length;
  if (n == 0) return const <double>[];
  const step = 25.0;
  final known = <int, double>{
    for (var i = 0; i < n; i++)
      if (stops[i].distanceKm != null) i: stops[i].distanceKm!,
  };
  final kms = List<double>.filled(n, 0);
  if (known.isEmpty) {
    for (var i = 0; i < n; i++) {
      kms[i] = i * step;
    }
    return kms;
  }
  final anchors = known.keys.toList()..sort();
  for (final i in anchors) {
    kms[i] = known[i]!;
  }
  // Interior gaps: linear interpolation between anchors.
  for (var a = 0; a + 1 < anchors.length; a++) {
    final from = anchors[a];
    final to = anchors[a + 1];
    for (var i = from + 1; i < to; i++) {
      final f = (i - from) / (to - from);
      kms[i] = kms[from] + (kms[to] - kms[from]) * f;
    }
  }
  // Leading gap: extend backwards from the first anchor.
  final first = anchors.first;
  if (first > 0) {
    final slope = anchors.length > 1
        ? (kms[anchors[1]] - kms[first]) / (anchors[1] - first)
        : step;
    final perStop = slope > 0 ? slope : step;
    for (var i = first - 1; i >= 0; i--) {
      kms[i] = kms[i + 1] - perStop;
    }
    // The route origin is 0 km by definition; keep the scene's
    // first stop at the origin when extrapolation goes negative.
    if (kms[0] < 0) {
      final shift = -kms[0];
      for (var i = 0; i < first; i++) {
        kms[i] += shift;
      }
    }
  }
  // Trailing gap: extend forwards from the last anchor.
  final last = anchors.last;
  if (last < n - 1) {
    final slope = anchors.length > 1
        ? (kms[last] - kms[anchors[anchors.length - 2]]) /
            (last - anchors[anchors.length - 2])
        : step;
    final perStop = slope > 0 ? slope : step;
    for (var i = last + 1; i < n; i++) {
      kms[i] = kms[i - 1] + perStop;
    }
  }
  // Strictly increasing so every segment paces forward.
  for (var i = 1; i < n; i++) {
    if (kms[i] <= kms[i - 1]) kms[i] = kms[i - 1] + 0.5;
  }
  return kms;
}

String? _hhmm(String? raw) {
  final parsed = parseTimetableTime(raw);
  if (parsed == null) return null;
  final hours = parsed.inHours.toString().padLeft(2, '0');
  final minutes = (parsed.inMinutes % 60).toString().padLeft(2, '0');
  return '$hours:$minutes';
}

String _bnDigits(String text) {
  const digits = <String>['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
  return text.replaceAllMapped(
    RegExp(r'[0-9]'),
    (m) => digits[int.parse(m.group(0)!)],
  );
}

/// Builds the payload consumed by assets/3d/journey_feel.html
/// through `JF.setStops(stops, train)` + `JF.startApp(...)`.
/// [offDayLabel] is the localized weekly off-day name
/// (AppStrings.weekdayLabel). [delayMinutes] is the live-report
/// delay estimate, or null when no live data exists — delay is
/// never invented.
Map<String, dynamic> buildJourneyFeelPayload({
  required TrainDetail detail,
  required DateTime now,
  required String offDayLabel,
  int? delayMinutes,
}) {
  final journey = selectJourneyFeelJourney(detail: detail, now: now);
  final engineKms = journeyFeelEngineKms(detail.stops);
  var startIndex = 0;
  if (journey.runningNow) {
    final progress = JourneyProgress.compute(
      stops: detail.stops,
      journeyDate: journey.journeyDate,
      now: now,
    );
    startIndex = progress.lastPassedIndex ?? 0;
    if (progress.isFinished) startIndex = 0;
  }
  return <String, dynamic>{
    'train': <String, dynamic>{
      'no': detail.train.trainNumber,
      'no_bn': _bnDigits(detail.train.trainNumber),
      'name_bn': detail.train.nameBn,
      'name_en': detail.train.nameEn,
      'from_bn': detail.stops.isEmpty ? '' : detail.stops.first.station.nameBn,
      'to_bn': detail.stops.isEmpty ? '' : detail.stops.last.station.nameBn,
      'offday_bn': offDayLabel,
      'timetable_bn': '৫৪',
    },
    'stops': <Map<String, dynamic>>[
      for (var i = 0; i < detail.stops.length; i++)
        <String, dynamic>{
          'name_bn': detail.stops[i].station.nameBn,
          'name_en': detail.stops[i].station.nameEn,
          'arr': _hhmm(detail.stops[i].arrivalTime),
          'dep': _hhmm(detail.stops[i].departureTime),
          // Engine pacing distance (schematic when interpolated).
          'km': engineKms[i],
          // Verified timetable distance, null when unverified.
          'distance_km': detail.stops[i].distanceKm,
          'km_verified': detail.stops[i].distanceKm != null,
          'dayOffset': detail.stops[i].dayOffset,
          'hasCoordinates': detail.stops[i].station.hasCoordinates,
          'lat': detail.stops[i].station.lat,
          'lng': detail.stops[i].station.lng,
          'stoppage_minutes': journeyFeelStoppageMinutes(detail.stops[i]),
        },
    ],
    'offDayToday': journey.offDayToday,
    'preview': journey.isPreview,
    'runningNow': journey.runningNow,
    'journeyDateMs': journey.journeyDate.millisecondsSinceEpoch,
    'nextRunningDayMs': journey.nextRunningDate.millisecondsSinceEpoch,
    'nowMs': now.millisecondsSinceEpoch,
    'delayMinutes': delayMinutes,
    'startIndex': startIndex,
  };
}
