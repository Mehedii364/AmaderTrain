import 'package:latlong2/latlong.dart';

import '../models/journey.dart';
import '../models/train.dart';
import 'track_geometry.dart';

/// A train that is running right now, with the journey date its
/// timetable times belong to. Built by [LocalDataService.trainsRunningNow]
/// from the bundled timetable — never from a live feed.
class RunningTrain {
  const RunningTrain({required this.detail, required this.journeyDate});

  final TrainDetail detail;
  final DateTime journeyDate;
}

/// Timetable-estimated position of a train on the real map.
///
/// Pure Dart (no Flutter imports), unit-tested in
/// test/estimated_position_test.dart.
///
/// Honesty rules:
/// - The estimate is interpolated between the two nearest stops that
///   have VERIFIED coordinates. A station without coordinates is
///   skipped — never placed on the map, never guessed.
/// - Returns null when no position can be computed (no coordinates
///   around the train at all, or missing timetable times). The UI
///   then shows no estimated marker for that train.
/// - Before departure the train is at its origin station; after the
///   final arrival it is at the destination — both only when those
///   stations have verified coordinates.
/// - This is an ESTIMATE from the timetable, never a live position.
///   The UI must label it "অনুমান — সময়সূচি অনুযায়ী".
/// - When [geometry] is supplied, the estimate is placed along the
///   real rail line between the bracketing stations (v2.17.1);
///   segments without routed geometry keep the straight
///   interpolation between the two stations.
LatLng? estimateTrainPosition({
  required List<TrainStop> stops,
  required DateTime journeyDate,
  required DateTime now,
  TrackGeometry? geometry,
}) {
  if (stops.isEmpty) return null;

  final progress = JourneyProgress.compute(
    stops: stops,
    journeyDate: journeyDate,
    now: now,
  );

  // Not started yet: at the origin station (per timetable).
  if (progress.lastPassedIndex == null) {
    final origin = stops.first.station;
    if (origin.hasCoordinates) {
      return LatLng(origin.lat!, origin.lng!);
    }
    return null;
  }

  // Finished: at the final station.
  if (progress.nextStopIndex == null) {
    final last = stops.last.station;
    if (last.hasCoordinates) {
      return LatLng(last.lat!, last.lng!);
    }
    return null;
  }

  final prevIndex = progress.lastPassedIndex!;
  final nextIndex = progress.nextStopIndex!;
  final prev = stops[prevIndex];
  final next = stops[nextIndex];

  // Fraction of the current leg completed, from the timetable clock.
  final prevDep = stopDateTime(prev, journeyDate, useArrival: false);
  final nextArr = stopDateTime(next, journeyDate, useArrival: true);
  if (prevDep == null || nextArr == null || !nextArr.isAfter(prevDep)) {
    // Times missing: best we can honestly say is the last passed stop.
    if (prev.station.hasCoordinates) {
      return LatLng(prev.station.lat!, prev.station.lng!);
    }
    return null;
  }
  final timeFraction =
      (now.difference(prevDep).inSeconds / nextArr.difference(prevDep).inSeconds)
          .clamp(0.0, 1.0);

  // Distance covered so far along the route, when distances are known.
  double? coveredKm;
  if (prev.distanceKm != null && next.distanceKm != null) {
    coveredKm = prev.distanceKm! +
        (next.distanceKm! - prev.distanceKm!) * timeFraction;
  }

  // Nearest stops with verified coordinates around the train.
  var coordPrevIndex = -1;
  for (var i = prevIndex; i >= 0; i--) {
    if (stops[i].station.hasCoordinates) {
      coordPrevIndex = i;
      break;
    }
  }
  var coordNextIndex = -1;
  for (var i = nextIndex; i < stops.length; i++) {
    if (stops[i].station.hasCoordinates) {
      coordNextIndex = i;
      break;
    }
  }
  if (coordPrevIndex < 0 || coordNextIndex < 0) return null;
  if (coordPrevIndex == coordNextIndex) {
    final station = stops[coordPrevIndex].station;
    return LatLng(station.lat!, station.lng!);
  }

  final coordPrev = stops[coordPrevIndex];
  final coordNext = stops[coordNextIndex];
  double fraction = timeFraction;
  if (coveredKm != null &&
      coordPrev.distanceKm != null &&
      coordNext.distanceKm != null &&
      coordNext.distanceKm! > coordPrev.distanceKm!) {
    fraction = ((coveredKm - coordPrev.distanceKm!) /
            (coordNext.distanceKm! - coordPrev.distanceKm!))
        .clamp(0.0, 1.0);
  }

  // Place the estimate on the real rail line when geometry covers
  // this stretch; otherwise fall back to straight interpolation.
  if (geometry != null) {
    final track = assembleTrack(stops, geometry);
    final fromIndex = track.stopPointIndex[coordPrevIndex];
    final toIndex = track.stopPointIndex[coordNextIndex];
    if (fromIndex != null && toIndex != null) {
      final onRail = pointAlongTrack(track, fromIndex, toIndex, fraction);
      if (onRail != null) return onRail;
    }
  }

  final prevLat = coordPrev.station.lat!;
  final prevLng = coordPrev.station.lng!;
  final nextLat = coordNext.station.lat!;
  final nextLng = coordNext.station.lng!;
  return LatLng(
    prevLat + (nextLat - prevLat) * fraction,
    prevLng + (nextLng - prevLng) * fraction,
  );
}
