import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../map/track_geometry.dart';
import '../models/journey.dart';
import '../models/train.dart';

/// Punctuality tracking + GPS delay/ETA math (v2.18.0).
///
/// Two responsibilities:
///
/// 1. **GPS position math** — [routeKmForPosition] places a GPS
///    fix on the train's rail route (timetable route-km), which
///    feeds the contract functions `delayMinutesFromGps` /
///    `etaUncertaintyMinutes` in `journey.dart` (passenger-GPS
///    workstream) and doubles as route validation for the
///    reliability tier. [etaRange], [bearingDegrees],
///    [stopDwellMinutes] and [segmentDistanceKm] are the display
///    helpers built on top.
///
/// 2. **Punctuality observations** — GPS-verified delay observations
///    stored on-device per train for 30 days (SharedPreferences
///    JSON). An observation is just a date + delay minutes + source;
///    no coordinates are ever stored. Statistics (average delay,
///    on-time rate, 7/30-day charts, ranking) are shown only with at
///    least [PunctualityService.minSamples] observations — below
///    that the UI says data is still building up. Nothing here is
///    official railway data; every number is a passenger-GPS
///    estimate and must be labelled as such.

// ---------------------------------------------------------------------------
// GPS position math
// ---------------------------------------------------------------------------

/// ETA display range: [eta] ± [uncertaintyMinutes]. [isRange] is
/// false when the uncertainty is 0 (single, GPS-validated time).
/// Callers pass 0 for a route-validated GPS position (single time
/// + "যাত্রীর GPS" label) and `etaUncertaintyMinutes(...)` from
/// journey.dart otherwise.
({DateTime from, DateTime to, bool isRange}) etaRange(
  DateTime eta,
  int uncertaintyMinutes,
) {
  if (uncertaintyMinutes <= 0) {
    return (from: eta, to: eta, isRange: false);
  }
  final span = Duration(minutes: uncertaintyMinutes);
  return (from: eta.subtract(span), to: eta.add(span), isRange: true);
}

/// Route-kilometres (timetable distance) of a GPS point on this
/// train's route, or null when the point cannot be placed honestly.
///
/// The point is projected onto the rail line between the stops that
/// carry both verified coordinates and verified route distances.
/// With [geometry] the projection follows the real rail polyline;
/// without it, straight station-to-station segments are used. A
/// point more than [_maxRouteDistanceKm] from the line is rejected
/// (the GPS fix is not on this route — e.g. a sharer on another
/// train), so a non-null result doubles as route validation.
double? routeKmForPosition({
  required List<TrainStop> stops,
  required double lat,
  required double lng,
  TrackGeometry? geometry,
}) {
  final anchors = <int>[
    for (var i = 0; i < stops.length; i++)
      if (stops[i].station.hasCoordinates && stops[i].distanceKm != null) i,
  ];
  if (anchors.length < 2) return null;
  // Route distances must increase along the anchors.
  for (var a = 0; a + 1 < anchors.length; a++) {
    if (stops[anchors[a + 1]].distanceKm! <=
        stops[anchors[a]].distanceKm!) {
      return null;
    }
  }

  final point = LatLng(lat, lng);

  // Preferred path: project onto the assembled rail track.
  final track = assembleTrack(stops, geometry);
  if (track.isUsable) {
    final fromIndex = track.stopPointIndex[anchors.first];
    final toIndex = track.stopPointIndex[anchors.last];
    if (fromIndex != null && toIndex != null && toIndex > fromIndex) {
      final cumulative = trackCumulativeKm(track);
      final projection = _projectOnPolyline(
        point,
        track.points,
        fromIndex,
        toIndex,
      );
      if (projection != null) {
        if (projection.distanceKm > _maxRouteDistanceKm) return null;
        final trackKm = cumulative[projection.segmentIndex] +
            projection.fraction *
                (cumulative[projection.segmentIndex + 1] -
                    cumulative[projection.segmentIndex]);
        return _routeKmFromTrackKm(
          stops: stops,
          anchors: anchors,
          track: track,
          cumulative: cumulative,
          trackKm: trackKm,
        );
      }
    }
  }

  // Fallback: straight segments between consecutive anchors.
  var bestKm = double.infinity;
  double? bestRouteKm;
  for (var a = 0; a + 1 < anchors.length; a++) {
    final from = stops[anchors[a]];
    final to = stops[anchors[a + 1]];
    final seg = _projectOnSegment(
      point,
      LatLng(from.station.lat!, from.station.lng!),
      LatLng(to.station.lat!, to.station.lng!),
    );
    if (seg.distanceKm < bestKm) {
      bestKm = seg.distanceKm;
      bestRouteKm = from.distanceKm! +
          seg.fraction * (to.distanceKm! - from.distanceKm!);
    }
  }
  if (bestRouteKm == null || bestKm > _maxRouteDistanceKm) return null;
  return bestRouteKm;
}

/// Farthest a GPS point may sit from the rail line and still count
/// as "on this route". Generous for GPS jitter, tight enough to
/// reject a fix from a parallel road or another line.
const double _maxRouteDistanceKm = 2.0;

/// Maps a distance along the assembled track to timetable route-km
/// by interpolating between the surrounding anchor stops.
double? _routeKmFromTrackKm({
  required List<TrainStop> stops,
  required List<int> anchors,
  required AssembledTrack track,
  required List<double> cumulative,
  required double trackKm,
}) {
  for (var a = 0; a + 1 < anchors.length; a++) {
    final fromIdx = track.stopPointIndex[anchors[a]];
    final toIdx = track.stopPointIndex[anchors[a + 1]];
    if (fromIdx == null || toIdx == null) continue;
    final fromTrackKm = cumulative[fromIdx];
    final toTrackKm = cumulative[toIdx];
    if (toTrackKm <= fromTrackKm) continue;
    if (trackKm < fromTrackKm || trackKm > toTrackKm) continue;
    final fraction = (trackKm - fromTrackKm) / (toTrackKm - fromTrackKm);
    final fromKm = stops[anchors[a]].distanceKm!;
    final toKm = stops[anchors[a + 1]].distanceKm!;
    return fromKm + fraction * (toKm - fromKm);
  }
  return null;
}

/// Cumulative rail distance (km) at every point of [track]
/// (index-parallel to `track.points`).
List<double> trackCumulativeKm(AssembledTrack track) {
  final cumulative = <double>[0];
  for (var i = 0; i + 1 < track.points.length; i++) {
    cumulative.add(
      cumulative.last +
          haversineKm(
            track.points[i].latitude,
            track.points[i].longitude,
            track.points[i + 1].latitude,
            track.points[i + 1].longitude,
          ),
    );
  }
  return cumulative;
}

({int segmentIndex, double fraction, double distanceKm})?
    _projectOnPolyline(
  LatLng point,
  List<LatLng> points,
  int fromIndex,
  int toIndex,
) {
  var bestDistance = double.infinity;
  var bestSegment = -1;
  var bestFraction = 0.0;
  for (var i = fromIndex; i < toIndex; i++) {
    final seg = _projectOnSegment(point, points[i], points[i + 1]);
    if (seg.distanceKm < bestDistance) {
      bestDistance = seg.distanceKm;
      bestSegment = i;
      bestFraction = seg.fraction;
    }
  }
  if (bestSegment < 0) return null;
  return (
    segmentIndex: bestSegment,
    fraction: bestFraction,
    distanceKm: bestDistance,
  );
}

/// Projects [point] onto segment [a]→[b] in a local equirectangular
/// frame (longitude scaled by cos(latitude)). Returns the clamped
/// fraction along the segment and the point-to-segment distance.
({double fraction, double distanceKm}) _projectOnSegment(
  LatLng point,
  LatLng a,
  LatLng b,
) {
  const kmPerDegreeLat = 111.32;
  final scale = math.cos(a.latitude * math.pi / 180) * kmPerDegreeLat;
  final ax = a.longitude * scale;
  final ay = a.latitude * kmPerDegreeLat;
  final bx = b.longitude * scale;
  final by = b.latitude * kmPerDegreeLat;
  final px = point.longitude * scale;
  final py = point.latitude * kmPerDegreeLat;
  final dx = bx - ax;
  final dy = by - ay;
  final lengthSq = dx * dx + dy * dy;
  var fraction = 0.0;
  if (lengthSq > 0) {
    fraction = ((px - ax) * dx + (py - ay) * dy) / lengthSq;
    fraction = fraction.clamp(0.0, 1.0);
  }
  final projX = ax + fraction * dx;
  final projY = ay + fraction * dy;
  final dist = math.sqrt(
    (px - projX) * (px - projX) + (py - projY) * (py - projY),
  );
  return (fraction: fraction, distanceKm: dist);
}

/// Compass bearing from [from] to [to] in degrees (0 = north,
/// 90 = east), for rotating the train direction arrow.
double bearingDegrees(LatLng from, LatLng to) {
  const distance = Distance();
  final bearing = distance.bearing(from, to);
  return ((bearing % 360) + 360) % 360;
}

// ---------------------------------------------------------------------------
// Stop dwell + segment distance (train detail)
// ---------------------------------------------------------------------------

/// Dwell time at [stop] in whole minutes (departure − arrival), or
/// null when either time is missing. A departure just after
/// midnight following a late-evening arrival wraps by +24 h.
int? stopDwellMinutes(TrainStop stop) {
  final arr = parseTimetableTime(stop.arrivalTime);
  var dep = parseTimetableTime(stop.departureTime);
  if (arr == null || dep == null) return null;
  if (dep < arr) dep += const Duration(days: 1);
  return (dep - arr).inMinutes;
}

/// Distance from the previous stop to `stops[index]`.
///
/// Exact (verified timetable distances) when both stops carry
/// `distanceKm`; otherwise measured along the rail geometry and
/// flagged [approximate] (the UI prefixes "~"); null when neither
/// is available (the UI shows "—"). [track] / [cumulative] may be
/// precomputed by the caller to avoid reassembling per stop.
({double km, bool approximate})? segmentDistanceKm({
  required List<TrainStop> stops,
  required int index,
  TrackGeometry? geometry,
  AssembledTrack? track,
  List<double>? cumulative,
}) {
  if (index <= 0 || index >= stops.length) return null;
  final prev = stops[index - 1];
  final stop = stops[index];
  if (prev.distanceKm != null && stop.distanceKm != null) {
    final diff = stop.distanceKm! - prev.distanceKm!;
    if (diff >= 0) return (km: diff, approximate: false);
    return null;
  }
  if (!prev.station.hasCoordinates || !stop.station.hasCoordinates) {
    return null;
  }
  final assembled = track ?? assembleTrack(stops, geometry);
  if (!assembled.isUsable) return null;
  final fromIndex = assembled.stopPointIndex[index - 1];
  final toIndex = assembled.stopPointIndex[index];
  if (fromIndex == null || toIndex == null || toIndex <= fromIndex) {
    return null;
  }
  final cum = cumulative ?? trackCumulativeKm(assembled);
  final km = cum[toIndex] - cum[fromIndex];
  if (km < 0) return null;
  return (km: km, approximate: true);
}

// ---------------------------------------------------------------------------
// Punctuality observations
// ---------------------------------------------------------------------------

/// One GPS-verified delay observation. Date + delay + source only —
/// never coordinates (no location history, Phase গ rule).
class PunctualityObservation {
  const PunctualityObservation({
    required this.trainSlug,
    required this.date,
    required this.delayMinutes,
    required this.source,
  });

  final String trainSlug;

  /// Day the observation belongs to (local date of the journey).
  final DateTime date;
  final int delayMinutes;

  /// 'passenger_gps' for route-validated GPS delays.
  final String source;

  String get dayKey =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {
        'train_slug': trainSlug,
        'date': dayKey,
        'delay_minutes': delayMinutes,
        'source': source,
      };

  factory PunctualityObservation.fromJson(Map<String, dynamic> json) {
    final parsed = DateTime.tryParse(json['date'] as String? ?? '');
    return PunctualityObservation(
      trainSlug: json['train_slug'] as String? ?? '',
      date: parsed == null
          ? DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime(parsed.year, parsed.month, parsed.day),
      delayMinutes: (json['delay_minutes'] as num?)?.toInt() ?? 0,
      source: json['source'] as String? ?? 'passenger_gps',
    );
  }
}

/// Summary statistics for one train. [averageDelay] and
/// [onTimeRate] are null until [sufficient] — an under-sampled
/// average must never reach the UI as a fact.
class PunctualityStats {
  const PunctualityStats({
    required this.count,
    required this.sufficient,
    this.averageDelay,
    this.onTimeRate,
  });

  final int count;
  final bool sufficient;

  /// Mean delay in minutes (positive = late). Null unless sufficient.
  final double? averageDelay;

  /// Share of observations with delay ≤ 5 minutes (0..1).
  /// Null unless sufficient.
  final double? onTimeRate;
}

/// One row of the punctuality ranking (sufficient trains only).
class PunctualityRankEntry {
  const PunctualityRankEntry({
    required this.trainSlug,
    required this.averageDelay,
    required this.count,
  });

  final String trainSlug;
  final double averageDelay;
  final int count;
}

/// Observations inside the retention window ending [now]
/// (today + previous 29 days = 30 days of data).
List<PunctualityObservation> pruneObservations(
  List<PunctualityObservation> observations,
  DateTime now, {
  int retentionDays = PunctualityService.retentionDays,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final cutoff = today.subtract(Duration(days: retentionDays - 1));
  return observations.where((o) => !o.date.isBefore(cutoff)).toList();
}

/// Statistics over [observations] (pruned to the retention window
/// first). Pure, unit-tested.
PunctualityStats punctualityStats(
  List<PunctualityObservation> observations, {
  DateTime? now,
  int minSamples = PunctualityService.minSamples,
}) {
  final kept = pruneObservations(observations, now ?? DateTime.now());
  final count = kept.length;
  final sufficient = count >= minSamples;
  if (!sufficient) {
    return PunctualityStats(count: count, sufficient: false);
  }
  final total = kept.fold<int>(0, (sum, o) => sum + o.delayMinutes);
  final onTime = kept.where((o) => o.delayMinutes <= 5).length;
  return PunctualityStats(
    count: count,
    sufficient: true,
    averageDelay: total / count,
    onTimeRate: onTime / count,
  );
}

/// Average delay per day for the last [days] days (oldest first),
/// null for days without observations. Drives the mini bar charts.
List<double?> dailyAverageDelays(
  List<PunctualityObservation> observations, {
  required int days,
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final sums = List<double>.filled(days, 0);
  final counts = List<int>.filled(days, 0);
  for (final obs in observations) {
    final day = DateTime(obs.date.year, obs.date.month, obs.date.day);
    final age = today.difference(day).inDays;
    if (age < 0 || age >= days) continue;
    final index = days - 1 - age;
    sums[index] += obs.delayMinutes;
    counts[index] += 1;
  }
  return List<double?>.generate(
    days,
    (i) => counts[i] == 0 ? null : sums[i] / counts[i],
  );
}

/// Ranking of trains with enough observations, best (lowest average
/// delay) first. Trains below the sample threshold never appear.
List<PunctualityRankEntry> punctualityRanking(
  Map<String, List<PunctualityObservation>> byTrain, {
  DateTime? now,
  int minSamples = PunctualityService.minSamples,
}) {
  final entries = <PunctualityRankEntry>[];
  for (final entry in byTrain.entries) {
    final stats = punctualityStats(
      entry.value,
      now: now,
      minSamples: minSamples,
    );
    if (!stats.sufficient || stats.averageDelay == null) continue;
    entries.add(
      PunctualityRankEntry(
        trainSlug: entry.key,
        averageDelay: stats.averageDelay!,
        count: stats.count,
      ),
    );
  }
  entries.sort((a, b) => a.averageDelay.compareTo(b.averageDelay));
  return entries;
}

/// On-device punctuality store (SharedPreferences JSON, 30 days).
///
/// Screens may use it through the provider tree when registered, or
/// instantiate + [load] it directly — the storage format is the
/// same either way, so both paths stay consistent.
class PunctualityService extends ChangeNotifier {
  PunctualityService({SharedPreferences? prefs}) : _prefs = prefs;

  SharedPreferences? _prefs;

  static const String storageKey = 'punctuality_observations_v1';
  static const int retentionDays = 30;

  /// Minimum observations before any statistic is shown.
  static const int minSamples = 5;

  final Map<String, List<PunctualityObservation>> _byTrain = {};
  bool _loaded = false;

  bool get isLoaded => _loaded;

  Future<SharedPreferences> _prefsOrLoad() async =>
      _prefs ??= await SharedPreferences.getInstance();

  /// Loads persisted observations (pruning anything older than the
  /// retention window). Safe to call repeatedly.
  Future<void> load() async {
    try {
      final prefs = await _prefsOrLoad();
      final raw = prefs.getString(storageKey);
      _byTrain.clear();
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final list = entry.value;
          if (list is! List) continue;
          _byTrain[entry.key] = pruneObservations(
            list
                .whereType<Map<String, dynamic>>()
                .map(PunctualityObservation.fromJson)
                .toList(),
            DateTime.now(),
          );
        }
      }
    } catch (_) {
      // Corrupt cache or unavailable storage: start fresh
      // rather than crash (also keeps widget tests hermetic).
      _byTrain.clear();
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await _prefsOrLoad();
    await prefs.setString(
      storageKey,
      jsonEncode({
        for (final entry in _byTrain.entries)
          entry.key: entry.value.map((o) => o.toJson()).toList(),
      }),
    );
  }

  /// Records one GPS-verified delay observation. One observation
  /// per train per day per source — a newer reading the same day
  /// replaces the older one, so repeated screen ticks never inflate
  /// the sample count.
  Future<void> record({
    required String trainSlug,
    required int delayMinutes,
    String source = 'passenger_gps',
    DateTime? at,
  }) async {
    if (!_loaded) await load();
    final when = at ?? DateTime.now();
    final observation = PunctualityObservation(
      trainSlug: trainSlug,
      date: DateTime(when.year, when.month, when.day),
      delayMinutes: delayMinutes,
      source: source,
    );
    final list = _byTrain.putIfAbsent(trainSlug, () => []);
    // Refresh ticks re-record constantly: skip the write when
    // today's stored value is already this exact reading.
    final existing = list.where(
      (o) => o.dayKey == observation.dayKey && o.source == source,
    );
    if (existing.isNotEmpty &&
        existing.first.delayMinutes == delayMinutes) {
      return;
    }
    list.removeWhere(
      (o) => o.dayKey == observation.dayKey && o.source == source,
    );
    list.add(observation);
    _byTrain[trainSlug] = pruneObservations(list, when);
    await _persist();
    notifyListeners();
  }

  List<PunctualityObservation> observationsFor(String trainSlug) =>
      List<PunctualityObservation>.unmodifiable(
        _byTrain[trainSlug] ?? const [],
      );

  PunctualityStats statsFor(String trainSlug, {DateTime? now}) =>
      punctualityStats(observationsFor(trainSlug), now: now);

  List<PunctualityRankEntry> ranking({DateTime? now}) =>
      punctualityRanking(_byTrain, now: now);

  /// 1-based rank of [trainSlug] among sufficient trains, or null
  /// when the train does not have enough observations yet.
  int? rankOf(String trainSlug, {DateTime? now}) {
    final ranked = ranking(now: now);
    for (var i = 0; i < ranked.length; i++) {
      if (ranked[i].trainSlug == trainSlug) return i + 1;
    }
    return null;
  }
}
