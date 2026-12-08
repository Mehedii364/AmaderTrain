import 'package:latlong2/latlong.dart';

import '../map/map_layers.dart';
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
/// - Area graphics (v2.18.3 combined): when the verified map
///   layers are supplied, each stop also carries its district
///   (জেলা) and junction flag from the station record — null
///   when the dataset has no district, so the scene shows no
///   district banner rather than guessing one — plus the
///   verified bridges lying on this route. Bridge names,
///   rivers and lengths come from the dataset; their scene
///   position is interpolated between the surrounding stops'
///   pacing distances (the same schematic pacing as the rest
///   of the scene, never displayed as a verified distance).

/// Whether Journey Feel can be offered for this train.
bool journeyFeelEligible(TrainDetail detail) {
  return detail.scheduleAvailable && detail.stops.length >= 2;
}

/// Whether this train's published fares include an AC class
/// (AC seat / Snigdha / AC berth). The sealed-glass এসি কোচ
/// window mode is offered only then — a train with no AC class
/// in its fare data has no AC coach to sit in. Matching follows
/// layoutForTravelClass's wording. No fare data means unknown,
/// so the AC mode stays hidden rather than invented.
bool journeyFeelHasAcClass(TrainDetail detail) {
  for (final fare in detail.fares) {
    final t = fare.travelClass.toLowerCase();
    if (t.contains('berth') ||
        t.contains('বার্থ') ||
        t.contains('snigdha') ||
        t.contains('স্নিগ্ধা') ||
        t.contains('ac') ||
        t.contains('এসি')) {
      return true;
    }
  }
  return false;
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
    final dep = stopDateTime(
      detail.stops.first,
      base.journeyDate,
      useArrival: false,
    );
    final arr = stopDateTime(
      detail.stops.last,
      base.journeyDate,
      useArrival: true,
    );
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

/// Verified bridges on this train's route, placed on the scene's
/// pacing distances for the Journey Feel engine.
///
/// A bridge is included only when the map-layer dataset places
/// it within 2.5 km of the station-to-station line through the
/// stops that carry verified coordinates (the scene is schematic
/// between stations, so this is a scene-pacing tolerance, not a
/// distance claim). The centre km is interpolated along the
/// nearest such segment; the span uses the dataset length when
/// present. Returns an empty list when layers or coordinates
/// are missing — the scene then simply has no bridge, rather
/// than an invented one.
List<Map<String, dynamic>> journeyFeelBridges({
  required TrainDetail detail,
  required List<double> engineKms,
  required MapLayers? layers,
}) {
  if (layers == null || detail.stops.length < 2) {
    return const <Map<String, dynamic>>[];
  }
  final routeStops = <int>[];
  final route = <LatLng>[];
  for (var i = 0; i < detail.stops.length; i++) {
    final station = detail.stops[i].station;
    if (station.hasCoordinates && station.lat != null && station.lng != null) {
      routeStops.add(i);
      route.add(LatLng(station.lat!, station.lng!));
    }
  }
  if (route.length < 2) return const <Map<String, dynamic>>[];
  final result = <Map<String, dynamic>>[];
  final seen = <String>{};
  for (final bridge in layers.bridgesNear(route, maxMeters: 2500)) {
    if (!seen.add(bridge.id)) continue;
    // Nearest station-to-station segment + projection fraction.
    var bestSeg = 0;
    var bestT = 0.0;
    var bestD = double.infinity;
    for (var i = 0; i + 1 < route.length; i++) {
      final a = route[i];
      final b = route[i + 1];
      final bx = b.longitude - a.longitude;
      final by = b.latitude - a.latitude;
      final px = bridge.point.longitude - a.longitude;
      final py = bridge.point.latitude - a.latitude;
      final len2 = bx * bx + by * by;
      var t = len2 == 0 ? 0.0 : (px * bx + py * by) / len2;
      if (t < 0) t = 0;
      if (t > 1) t = 1;
      final dx = px - t * bx;
      final dy = py - t * by;
      final d = dx * dx + dy * dy;
      if (d < bestD) {
        bestD = d;
        bestSeg = i;
        bestT = t;
      }
    }
    final fromStop = routeStops[bestSeg];
    final toStop = routeStops[bestSeg + 1];
    final centreKm =
        engineKms[fromStop] + (engineKms[toStop] - engineKms[fromStop]) * bestT;
    final halfSpan = ((bridge.lengthM ?? 300) / 2000).clamp(0.15, 3.0);
    result.add(<String, dynamic>{
      'name_bn': bridge.nameBn,
      'name_en': bridge.nameEn,
      'river_bn': bridge.riverBn,
      'river_en': bridge.riverEn,
      'km0': centreKm - halfSpan,
      'km1': centreKm + halfSpan,
      'major': bridge.major,
      'length_m': bridge.lengthM,
    });
  }
  result.sort((a, b) => (a['km0'] as double).compareTo(b['km0'] as double));
  return result;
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
  MapLayers? layers,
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
      // Sealed-glass AC window mode exists only with AC class data.
      'has_ac_class': journeyFeelHasAcClass(detail),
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
          // Area graphics (v2.18.3): verified district + junction
          // from the map-layer station record; null district when
          // the dataset has none — no banner is shown then.
          'district_bn':
              layers?.stationMeta[detail.stops[i].station.id]?.districtBn,
          'district_en':
              layers?.stationMeta[detail.stops[i].station.id]?.districtEn,
          'junction':
              layers?.stationMeta[detail.stops[i].station.id]?.junction ??
              false,
        },
    ],
    'bridges': journeyFeelBridges(
      detail: detail,
      engineKms: engineKms,
      layers: layers,
    ),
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
