import '../map/track_geometry.dart';
import '../models/journey.dart';
import '../models/train.dart';

/// Data bridge for the true-3D WebView ride (v2.17.0).
///
/// Pure Dart (no Flutter imports) so the eligibility rule and the
/// payload shape are unit-tested in test/ride_3d_web_data_test.dart.
///
/// Honesty rules, same as the rest of the app:
/// - The 3D route is built ONLY from stops with verified coordinates.
///   A train needs at least 3 stops and verified coordinates for at
///   least 70% of its stops; otherwise the real-3D entry stays hidden
///   and the schematic ride / live map remain the honest fallback.
/// - Position is a timetable estimate (shifted by a passenger live
///   report delay when one exists) — never presented as live GPS.
/// - Stops without verified times or distances are passed through as
///   null; the 3D page interpolates between timed anchors and never
///   invents a time or a distance.

/// Minimum share of stops that must carry verified coordinates for
/// the real-3D ride to be offered.
const double ride3dWebMinCoordCoverage = 0.7;

/// Fraction of [detail]'s stops with verified coordinates (0..1).
double ride3dWebCoordCoverage(TrainDetail detail) {
  if (detail.stops.isEmpty) return 0;
  final withCoords =
      detail.stops.where((stop) => stop.station.hasCoordinates).length;
  return withCoords / detail.stops.length;
}

/// Whether the real-3D ride can be offered for this train.
bool ride3dWebEligible(TrainDetail detail) {
  return detail.scheduleAvailable &&
      detail.stops.length >= 3 &&
      ride3dWebCoordCoverage(detail) >= ride3dWebMinCoordCoverage;
}

/// The journey the 3D ride should show right now.
class Ride3dWebJourney {
  const Ride3dWebJourney({
    required this.journeyDate,
    required this.offDayToday,
  });

  /// Local midnight of the journey's departure date.
  final DateTime journeyDate;

  /// True when today is the train's weekly off-day and no journey
  /// from yesterday is still running.
  final bool offDayToday;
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

/// Picks the journey to display: yesterday's journey while it is
/// still running (overnight trains), otherwise today's. Mirrors the
/// selection in LocalDataService.trainsRunningNow.
Ride3dWebJourney selectRide3dWebJourney({
  required TrainDetail detail,
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final stops = detail.stops;
  if (stops.isNotEmpty) {
    for (final base in <DateTime>[
      today.subtract(const Duration(days: 1)),
      today,
    ]) {
      if (_isOffDay(detail, base)) continue;
      final dep = stopDateTime(stops.first, base, useArrival: false);
      final arr = stopDateTime(stops.last, base, useArrival: true);
      if (dep == null || arr == null) continue;
      if (!now.isBefore(dep) && !now.isAfter(arr)) {
        return Ride3dWebJourney(journeyDate: base, offDayToday: false);
      }
    }
  }
  return Ride3dWebJourney(
    journeyDate: today,
    offDayToday: _isOffDay(detail, today),
  );
}

String? _hhmm(String? raw) {
  final parsed = parseTimetableTime(raw);
  if (parsed == null) return null;
  final hours = parsed.inHours.toString().padLeft(2, '0');
  final minutes = (parsed.inMinutes % 60).toString().padLeft(2, '0');
  return '$hours:$minutes';
}

/// Builds the JSON payload consumed by assets/3d/ride.html through
/// `window.setTrainData(...)`. [offDayLabel] is the localized weekly
/// off-day name (AppStrings.weekdayLabel), shown in the off-day
/// banner. [delayMinutes] is the live-report delay estimate, or
/// null when no live data exists — delay is never invented.
///
/// When [geometry] is supplied (v2.17.1), the payload also carries
/// `trackPoints`: the train's track assembled along the real OSM
/// rail line, plus each station's `tp` index into that polyline.
/// The 3D page then runs the train on the rail line itself instead
/// of a curve through station points. Segments without routed
/// geometry are straight station-to-station lines and counted in
/// `trackFallbackSegments`.
Map<String, dynamic> buildRide3dWebPayload({
  required TrainDetail detail,
  required DateTime now,
  required String offDayLabel,
  int? delayMinutes,
  TrackGeometry? geometry,
}) {
  final journey = selectRide3dWebJourney(detail: detail, now: now);
  final track = geometry == null
      ? null
      : assembleTrack(detail.stops, geometry);
  return <String, dynamic>{
    'trainNo': detail.train.trainNumber,
    'nameBn': detail.train.nameBn,
    'nameEn': detail.train.nameEn,
    'app': true,
    'offDayToday': journey.offDayToday,
    'offDayBn': offDayLabel,
    'journeyDateMs': journey.journeyDate.millisecondsSinceEpoch,
    'nowMs': now.millisecondsSinceEpoch,
    'delayMinutes': delayMinutes,
    if (track != null && track.isUsable) ...<String, dynamic>{
      'trackPoints': <List<double>>[
        for (final p in track.points) <double>[p.latitude, p.longitude],
      ],
      'trackFallbackSegments': track.fallbackSegments,
    },
    'stations': <Map<String, dynamic>>[
      for (var i = 0; i < detail.stops.length; i++)
        <String, dynamic>{
          'id': detail.stops[i].station.id,
          'nameBn': detail.stops[i].station.nameBn,
          'nameEn': detail.stops[i].station.nameEn,
          'arr': _hhmm(detail.stops[i].arrivalTime),
          'dep': _hhmm(detail.stops[i].departureTime),
          'km': detail.stops[i].distanceKm,
          'dayOffset': detail.stops[i].dayOffset,
          'lat': detail.stops[i].station.lat,
          'lng': detail.stops[i].station.lng,
          'tp': track?.stopPointIndex[i],
        },
    ],
  };
}
