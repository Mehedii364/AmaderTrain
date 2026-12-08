import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Full-Bangladesh map layers (v2.18.0): the whole rail network,
/// stations with district + junction flags, rail bridges, level
/// crossings and national highways, bundled offline in
/// `assets/data/map_layers.json`.
///
/// Sources (see the asset's `source` field for the exact wording):
/// OpenStreetMap (ODbL 1.0) rail ways / bridges / level crossings /
/// highways, the app's verified station coordinates (Timetable 54
/// station list), and COD-AB district boundaries for the district
/// each station falls in.
///
/// Honesty rules, same as the rest of the app:
/// - A feature appears only where its source actually has it. A
///   station without verified coordinates keeps null lat/lng and is
///   never drawn on the real map.
/// - `confidence` is carried through from the dataset: anything not
///   verified stays labelled যাচাই বাকি in the UI.
/// - OSM geometry lengths are geometry lengths, not Bangladesh
///   Railway's official route-kilometres.
class MapLayers {
  const MapLayers({
    required this.railLines,
    required this.roads,
    required this.bridges,
    required this.crossings,
    required this.stationMeta,
    required this.stats,
  });

  /// Whole-network rail polylines (main + branch, BD-clipped).
  final List<RailLine> railLines;

  /// National highways / major roads for map context.
  final List<RoadLine> roads;

  /// Rail bridges: verified major bridges plus named OSM bridges.
  final List<BridgeFeature> bridges;

  /// Level crossings (OSM `railway=level_crossing` nodes).
  final List<CrossingFeature> crossings;

  /// Station id -> district / junction / confidence metadata.
  final Map<int, StationMeta> stationMeta;

  /// Dataset counts for the About/report surfaces.
  final Map<String, num> stats;

  factory MapLayers.fromJson(Map<String, dynamic> json) {
    List<LatLng> pts(dynamic raw) {
      if (raw is! List<dynamic>) return const [];
      return [
        for (final p in raw)
          if (p is List<dynamic> && p.length >= 2)
            LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ];
    }

    final railLines = <RailLine>[];
    final rawRail = json['railLines'];
    if (rawRail is List<dynamic>) {
      for (final raw in rawRail) {
        if (raw is! Map<String, dynamic>) continue;
        final points = pts(raw['pts']);
        if (points.length < 2) continue;
        railLines.add(RailLine(
          points: points,
          usage: raw['usage'] as String? ?? 'main',
          km: (raw['km'] as num?)?.toDouble() ?? 0,
        ));
      }
    }

    final roads = <RoadLine>[];
    final rawRoads = json['roads'];
    if (rawRoads is List<dynamic>) {
      for (final raw in rawRoads) {
        if (raw is! Map<String, dynamic>) continue;
        final points = pts(raw['pts']);
        if (points.length < 2) continue;
        roads.add(RoadLine(
          points: points,
          ref: raw['ref'] as String?,
          name: raw['name'] as String?,
          roadClass: raw['class'] as String? ?? 'primary',
        ));
      }
    }

    final bridges = <BridgeFeature>[];
    final rawBridges = json['bridges'];
    if (rawBridges is List<dynamic>) {
      for (final raw in rawBridges) {
        if (raw is! Map<String, dynamic>) continue;
        final lat = (raw['lat'] as num?)?.toDouble();
        final lng = (raw['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) continue;
        bridges.add(BridgeFeature(
          id: raw['id'] as String? ?? '',
          nameEn: raw['nameEn'] as String? ?? '',
          nameBn: raw['nameBn'] as String? ?? '',
          riverBn: raw['riverBn'] as String?,
          riverEn: raw['riverEn'] as String?,
          point: LatLng(lat, lng),
          points: pts(raw['pts']),
          lengthM: (raw['lengthM'] as num?)?.toDouble(),
          openedYear: (raw['openedYear'] as num?)?.toInt(),
          major: raw['major'] == true,
          confidence: raw['confidence'] as String? ?? 'যাচাই বাকি',
        ));
      }
    }

    final crossings = <CrossingFeature>[];
    final rawCrossings = json['crossings'];
    if (rawCrossings is List<dynamic>) {
      for (final raw in rawCrossings) {
        // Compact form: [lat, lng, flags] — flags bit0 barrier,
        // bit1 bell, bit2 lights (from OSM crossing:* tags).
        if (raw is List<dynamic> && raw.length >= 2) {
          final flags = raw.length >= 3 ? (raw[2] as num).toInt() : 0;
          crossings.add(CrossingFeature(
            point: LatLng(
              (raw[0] as num).toDouble(),
              (raw[1] as num).toDouble(),
            ),
            hasBarrier: flags & 1 != 0,
            hasBell: flags & 2 != 0,
            hasLights: flags & 4 != 0,
          ));
        }
      }
    }

    final stationMeta = <int, StationMeta>{};
    final rawStations = json['stations'];
    if (rawStations is List<dynamic>) {
      for (final raw in rawStations) {
        if (raw is! Map<String, dynamic>) continue;
        final id = (raw['id'] as num?)?.toInt();
        if (id == null) continue;
        stationMeta[id] = StationMeta(
          districtEn: raw['districtEn'] as String?,
          districtBn: raw['districtBn'] as String?,
          junction: raw['junction'] == true,
          confidence: raw['confidence'] as String? ?? 'যাচাই বাকি',
        );
      }
    }

    final stats = <String, num>{};
    final rawStats = json['stats'];
    if (rawStats is Map<String, dynamic>) {
      for (final entry in rawStats.entries) {
        if (entry.value is num) stats[entry.key] = entry.value as num;
      }
    }

    return MapLayers(
      railLines: railLines,
      roads: roads,
      bridges: bridges,
      crossings: crossings,
      stationMeta: stationMeta,
      stats: stats,
    );
  }

  /// Crossings within [maxMeters] of any point of [route], in route
  /// order (nearest route index first). Used to place crossing
  /// scenes + bell/horn events in the 3D ride.
  List<CrossingFeature> crossingsNear(List<LatLng> route,
      {double maxMeters = 60}) {
    if (route.isEmpty || crossings.isEmpty) return const [];
    final scored = <(int, CrossingFeature)>[];
    for (final c in crossings) {
      final hit = _nearestOnRoute(c.point, route);
      if (hit.$2 <= maxMeters) scored.add((hit.$1, c));
    }
    scored.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final s in scored) s.$2];
  }

  /// Bridges whose centre lies within [maxMeters] of [route].
  List<BridgeFeature> bridgesNear(List<LatLng> route,
      {double maxMeters = 400}) {
    if (route.isEmpty || bridges.isEmpty) return const [];
    final scored = <(int, BridgeFeature)>[];
    for (final b in bridges) {
      final hit = _nearestOnRoute(b.point, route);
      if (hit.$2 <= maxMeters) scored.add((hit.$1, b));
    }
    scored.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final s in scored) s.$2];
  }
}

/// Nearest route vertex index and distance (metres) from [p] to the route
/// polyline, measuring to segments — not only to vertices — so a feature
/// lying on the line between two sparse vertices still counts as near.
(int, double) _nearestOnRoute(LatLng p, List<LatLng> route) {
  var bestIdx = 0;
  var bestM = _haversineM(p, route.first);
  for (var i = 0; i + 1 < route.length; i++) {
    final d = _pointToSegmentM(p, route[i], route[i + 1]);
    if (d < bestM) {
      bestM = d;
      bestIdx = i;
    }
  }
  return (bestIdx, bestM);
}

/// Point-to-segment distance in metres via a local equirectangular
/// projection (accurate enough at Bangladesh scale).
double _pointToSegmentM(LatLng p, LatLng a, LatLng b) {
  const r = 6371000.0;
  final lat0 = a.latitude * math.pi / 180;
  double x(LatLng q) => (q.longitude - a.longitude) * math.pi / 180 * r * math.cos(lat0);
  double y(LatLng q) => (q.latitude - a.latitude) * math.pi / 180 * r;
  final bx = x(b), by = y(b);
  final px = x(p), py = y(p);
  final len2 = bx * bx + by * by;
  var t = len2 == 0 ? 0.0 : (px * bx + py * by) / len2;
  if (t < 0) t = 0;
  if (t > 1) t = 1;
  final dx = px - t * bx, dy = py - t * by;
  return math.sqrt(dx * dx + dy * dy);
}

double _haversineM(LatLng a, LatLng b) {
  const r = 6371000.0;
  final dLat = (b.latitude - a.latitude) * math.pi / 180;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final s = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(a.latitude * math.pi / 180) *
          math.cos(b.latitude * math.pi / 180) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(s)));
}

class RailLine {
  const RailLine({required this.points, required this.usage, required this.km});

  final List<LatLng> points;
  final String usage;
  final double km;
}

class RoadLine {
  const RoadLine({
    required this.points,
    required this.ref,
    required this.name,
    required this.roadClass,
  });

  final List<LatLng> points;
  final String? ref;
  final String? name;
  final String roadClass;
}

class BridgeFeature {
  const BridgeFeature({
    required this.id,
    required this.nameEn,
    required this.nameBn,
    required this.riverBn,
    required this.riverEn,
    required this.point,
    required this.points,
    required this.lengthM,
    required this.openedYear,
    required this.major,
    required this.confidence,
  });

  final String id;
  final String nameEn;
  final String nameBn;
  final String? riverBn;
  final String? riverEn;
  final LatLng point;

  /// Bridge deck polyline along the rail line (may be empty for
  /// point-only records).
  final List<LatLng> points;
  final double? lengthM;
  final int? openedYear;

  /// Verified major bridge (named river crossing) vs a smaller
  /// named OSM bridge.
  final bool major;
  final String confidence;

  String nameFor(String lang) =>
      lang == 'bn' && nameBn.isNotEmpty ? nameBn : nameEn;
}

class CrossingFeature {
  const CrossingFeature({
    required this.point,
    required this.hasBarrier,
    required this.hasBell,
    required this.hasLights,
  });

  final LatLng point;
  final bool hasBarrier;
  final bool hasBell;
  final bool hasLights;
}

class StationMeta {
  const StationMeta({
    required this.districtEn,
    required this.districtBn,
    required this.junction,
    required this.confidence,
  });

  final String? districtEn;
  final String? districtBn;
  final bool junction;
  final String confidence;

  String? districtFor(String lang) =>
      lang == 'bn' ? (districtBn ?? districtEn) : districtEn;
}
