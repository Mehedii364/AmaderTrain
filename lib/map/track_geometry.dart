import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/train.dart';

/// Rail-following track geometry (v2.17.1 map fix).
///
/// Bundled asset `assets/data/track_geometry.json` (OpenStreetMap
/// railway ways, ODbL 1.0): for each pair of consecutive stations the
/// polyline along the real rail line, routed on the OSM rail graph
/// 2026-12-07. Before this, the 3D ride drew a smooth curve through
/// station points only, so between stations the train visibly cut
/// corners off the real track on the satellite ground (measured up
/// to 7.3 km off the line on train 752).
///
/// Honesty rules, same as the rest of the app:
/// - Geometry exists only where the OSM rail graph routed cleanly
///   between two stations with verified coordinates. Missing pairs
///   fall back to a straight segment between the two stations —
///   never an invented path.
/// - The train's position along the track is still the timetable
///   estimate; geometry only decides WHERE that estimate is drawn.
class TrackGeometry {
  const TrackGeometry({required this.pairs, required this.stations});

  /// 'lowStationId-highStationId' -> points along the rail line,
  /// oriented from the lower station id to the higher one.
  final Map<String, List<LatLng>> pairs;

  /// Station id -> the station's position projected onto the rail line.
  final Map<int, LatLng> stations;

  factory TrackGeometry.fromJson(Map<String, dynamic> json) {
    LatLng point(dynamic raw) {
      final p = raw as List<dynamic>;
      return LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble());
    }

    final pairs = <String, List<LatLng>>{};
    final rawPairs = json['pairs'];
    if (rawPairs is Map<String, dynamic>) {
      for (final entry in rawPairs.entries) {
        final pts = (entry.value as List<dynamic>).map(point).toList();
        if (pts.length >= 2) pairs[entry.key] = pts;
      }
    }
    final stations = <int, LatLng>{};
    final rawStations = json['stations'];
    if (rawStations is Map<String, dynamic>) {
      for (final entry in rawStations.entries) {
        final id = int.tryParse(entry.key);
        if (id != null) stations[id] = point(entry.value);
      }
    }
    return TrackGeometry(pairs: pairs, stations: stations);
  }

  /// Rail polyline from station [fromId] to station [toId], oriented
  /// in travel direction, or null when no routed geometry exists.
  List<LatLng>? segmentBetween(int fromId, int toId) {
    if (fromId == toId) return null;
    final key = fromId < toId ? '$fromId-$toId' : '$toId-$fromId';
    final pts = pairs[key];
    if (pts == null) return null;
    return fromId < toId ? pts : pts.reversed.toList();
  }
}

/// A train's full track assembled from its stops: the polyline plus,
/// for every stop, the index of its rail-projected position in the
/// polyline (null for stops without verified coordinates).
class AssembledTrack {
  const AssembledTrack({
    required this.points,
    required this.stopPointIndex,
    required this.fallbackSegments,
  });

  final List<LatLng> points;

  /// Parallel to the stops list passed to [assembleTrack].
  final List<int?> stopPointIndex;

  /// How many inter-station segments had no routed geometry and fell
  /// back to a straight line between the two stations.
  final int fallbackSegments;

  bool get isUsable => points.length >= 2;
}

/// Assembles the track for [stops] from [geometry] (which may be
/// null, e.g. asset missing — then every segment is a straight
/// fallback between verified station coordinates).
///
/// Only stops with verified coordinates anchor the track; a stop
/// without coordinates is skipped, exactly like the map estimate.
AssembledTrack assembleTrack(List<TrainStop> stops, TrackGeometry? geometry) {
  final points = <LatLng>[];
  final stopPointIndex = List<int?>.filled(stops.length, null);
  var fallbackSegments = 0;

  final coordIndexes = <int>[
    for (var i = 0; i < stops.length; i++)
      if (stops[i].station.hasCoordinates) i,
  ];
  if (coordIndexes.isEmpty) {
    return AssembledTrack(
      points: points,
      stopPointIndex: stopPointIndex,
      fallbackSegments: 0,
    );
  }

  LatLng stationPoint(TrainStop stop) =>
      LatLng(stop.station.lat!, stop.station.lng!);

  for (var k = 0; k < coordIndexes.length; k++) {
    final stopIndex = coordIndexes[k];
    final stop = stops[stopIndex];
    if (k == 0) {
      final projected = geometry?.stations[stop.station.id];
      points.add(projected ?? stationPoint(stop));
      stopPointIndex[stopIndex] = 0;
      continue;
    }
    final prevStop = stops[coordIndexes[k - 1]];
    final segment =
        geometry?.segmentBetween(prevStop.station.id, stop.station.id);
    if (segment == null) {
      fallbackSegments++;
      points.add(stationPoint(stop));
      stopPointIndex[stopIndex] = points.length - 1;
      continue;
    }
    // Append the routed segment, skipping its first point when it is
    // the junction point already at the end of the track.
    var start = 0;
    if (points.isNotEmpty &&
        (points.last.latitude - segment.first.latitude).abs() < 1e-9 &&
        (points.last.longitude - segment.first.longitude).abs() < 1e-9) {
      start = 1;
    }
    for (var i = start; i < segment.length; i++) {
      points.add(segment[i]);
    }
    stopPointIndex[stopIndex] = points.length - 1;
  }

  return AssembledTrack(
    points: points,
    stopPointIndex: stopPointIndex,
    fallbackSegments: fallbackSegments,
  );
}

double _haversineKm(LatLng a, LatLng b) {
  const r = 6371.0;
  final dLat = (b.latitude - a.latitude) * math.pi / 180;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final s = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(a.latitude * math.pi / 180) *
          math.cos(b.latitude * math.pi / 180) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(s)));
}

/// The point at [fraction] (0..1) of the rail distance between track
/// point indexes [fromIndex] and [toIndex] of [track]. Returns null
/// when the indexes do not describe a usable stretch.
LatLng? pointAlongTrack(
  AssembledTrack track,
  int fromIndex,
  int toIndex,
  double fraction,
) {
  final points = track.points;
  if (fromIndex < 0 ||
      toIndex >= points.length ||
      fromIndex >= toIndex) {
    return null;
  }
  final f = fraction.clamp(0.0, 1.0);
  if (f <= 0) return points[fromIndex];
  if (f >= 1) return points[toIndex];

  var totalKm = 0.0;
  final cumulative = <double>[0];
  for (var i = fromIndex; i < toIndex; i++) {
    totalKm += _haversineKm(points[i], points[i + 1]);
    cumulative.add(totalKm);
  }
  if (totalKm <= 0) return points[fromIndex];

  final targetKm = totalKm * f;
  var seg = 0;
  while (seg < cumulative.length - 2 && cumulative[seg + 1] < targetKm) {
    seg++;
  }
  final segKm = cumulative[seg + 1] - cumulative[seg];
  final segFraction = segKm <= 0 ? 0.0 : (targetKm - cumulative[seg]) / segKm;
  final a = points[fromIndex + seg];
  final b = points[fromIndex + seg + 1];
  return LatLng(
    a.latitude + (b.latitude - a.latitude) * segFraction,
    a.longitude + (b.longitude - a.longitude) * segFraction,
  );
}
