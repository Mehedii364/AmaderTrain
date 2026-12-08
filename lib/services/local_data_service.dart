import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/services.dart';

import '../map/estimated_position.dart';
import '../map/map_layers.dart';
import '../map/track_geometry.dart';
import '../models/station.dart';
import '../models/station_day.dart';
import '../models/train.dart';
import 'api_service.dart';

/// Offline-first dataset: the bundled TT-54 JSON assets
/// (assets/data/*.json, generated from database/seeds/ by
/// tools/convert_seeds.py).
///
/// Search, timetables, station boards and fares all work without internet.
/// The [TrainRepository] falls back to the server only when the local
/// data cannot answer (e.g. a train added after the dataset was built).
///
/// Honesty rules enforced here:
/// - Trains with no stops report scheduleAvailable = false; the UI shows
///   "Schedule not available yet" and no times or fares.
/// - Station platform is always null locally (the source has no platform
///   data) — the board shows "Platform unknown".
/// - Fares keep their fare_updated_at; the UI labels them with the
///   2016-source note and never as current prices.
class LocalDataService {
  LocalDataService({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  bool _loaded = false;
  bool _faresLoaded = false;

  List<TrainSummary> _trains = [];
  final Map<String, TrainSummary> _trainsBySlug = {};
  final Map<int, TrainSummary> _trainsById = {};
  final Map<int, Station> _stationsById = {};
  final Map<String, Station> _stationsBySlug = {};
  final Map<int, List<TrainStop>> _stopsByTrain = {};
  final Map<int, List<Fare>> _faresByTrain = {};
  String _source = '';
  TrackGeometry? _trackGeometry;
  MapLayers? _mapLayers;

  bool get isLoaded => _loaded;

  /// Rail-following track geometry (assets/data/track_geometry.json,
  /// OpenStreetMap), or null when the asset is missing/broken — the
  /// map estimate and the 3D ride then fall back to straight
  /// station-to-station segments.
  TrackGeometry? get trackGeometry => _trackGeometry;

  /// Full-Bangladesh map layers (v2.18.0,
  /// assets/data/map_layers.json): whole rail network, bridges,
  /// level crossings, highways, station district/junction metadata.
  /// Null when the asset is missing/broken — the live map then
  /// shows only the train routes, exactly as before.
  MapLayers? get mapLayers => _mapLayers;

  String get source => _source;

  /// Loads a bundled data asset. Assets ship gzip-compressed
  /// (`<path>.gz`) to keep the APK small; falls back to the plain
  /// JSON when no compressed copy exists (tests, older bundles).
  Future<String> _loadDataString(String path) async {
    try {
      final data = await _bundle.load('$path.gz');
      return utf8.decode(gzip.decode(data.buffer.asUint8List()));
    } catch (_) {
      return _bundle.loadString(path);
    }
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final trainsJson = jsonDecode(
      await _loadDataString('assets/data/trains.json'),
    ) as Map<String, dynamic>;
    _source = trainsJson['source'] as String? ?? '';
    for (final row in (trainsJson['trains'] as List<dynamic>)) {
      final r = row as List<dynamic>;
      final train = TrainSummary(
        id: (r[0] as num).toInt(),
        slug: r[4] as String,
        trainNumber: r[1] as String,
        nameEn: r[2] as String,
        nameBn: r[3] as String,
        trainType: r[5] as String?,
        origin: null, // resolved below once stations load
        destination: null,
        offDay: r[8] as String?,
        scheduleAvailable: false, // set below once stops load
        scheduleUpdatedAt: r[10] as String?,
        sourceName: _source,
      );
      _trains.add(train);
      _trainsBySlug[train.slug] = train;
      _trainsById[train.id] = train;
    }

    final stationsJson = jsonDecode(
      await _loadDataString('assets/data/stations.json'),
    ) as Map<String, dynamic>;

    // Verified station coordinates (assets/data/station_coordinates.json,
    // OpenStreetMap). 405 of 527 stations have verified coordinates
    // (2026-12-01..03). Stations missing from the overlay keep null
    // coordinates — the app must never place them on the real map. A
    // missing or broken overlay file is not fatal: coordinates just
    // stay null.
    final coordLat = <String, double>{};
    final coordLng = <String, double>{};
    try {
      final coordsJson = jsonDecode(
        await _loadDataString('assets/data/station_coordinates.json'),
      ) as Map<String, dynamic>;
      for (final row in (coordsJson['stations'] as List<dynamic>)) {
        final m = row as Map<String, dynamic>;
        final slug = m['slug'] as String?;
        final lat = (m['lat'] as num?)?.toDouble();
        final lng = (m['lng'] as num?)?.toDouble();
        if (slug != null && lat != null && lng != null) {
          coordLat[slug] = lat;
          coordLng[slug] = lng;
        }
      }
    } catch (_) {
      // No verified coordinates available; stations stay coordinate-less.
    }

    // Rail-following track geometry (v2.17.1): polylines along the
    // real OSM rail line between stations. A missing or broken
    // asset is not fatal: estimates fall back to straight segments.
    try {
      final geometryJson = jsonDecode(
        await _loadDataString('assets/data/track_geometry.json'),
      ) as Map<String, dynamic>;
      _trackGeometry = TrackGeometry.fromJson(geometryJson);
    } catch (_) {
      _trackGeometry = null;
    }

    // Full-Bangladesh map layers (v2.18.0). A missing or broken
    // asset is not fatal: layer toggles simply stay hidden.
    try {
      final layersJson = jsonDecode(
        await _loadDataString('assets/data/map_layers.json'),
      ) as Map<String, dynamic>;
      final parsed = MapLayers.fromJson(layersJson);
      // An empty/placeholder dataset must not surface layer toggles
      // with nothing behind them.
      _mapLayers = parsed.railLines.isEmpty ? null : parsed;
    } catch (_) {
      _mapLayers = null;
    }

    for (final row in (stationsJson['stations'] as List<dynamic>)) {
      final r = row as List<dynamic>;
      final station = Station(
        id: (r[0] as num).toInt(),
        slug: r[4] as String,
        nameEn: r[1] as String,
        nameBn: r[2] as String,
        code: r[3] as String?,
        lat: coordLat[r[4] as String] ?? (r[5] as num?)?.toDouble(),
        lng: coordLng[r[4] as String] ?? (r[6] as num?)?.toDouble(),
        // Column 7 (2026-12-03 station merge): service status flag,
        // absent in older datasets.
        status: r.length > 7 ? r[7] as String? : null,
      );
      _stationsById[station.id] = station;
      _stationsBySlug[station.slug] = station;
    }

    final schedulesJson = jsonDecode(
      await _loadDataString('assets/data/schedules.json'),
    ) as Map<String, dynamic>;
    for (final row in (schedulesJson['stops'] as List<dynamic>)) {
      final r = row as List<dynamic>;
      final trainId = (r[0] as num).toInt();
      final station = _stationsById[(r[1] as num).toInt()];
      if (station == null) continue;
      final stop = TrainStop(
        station: station,
        stopSequence: (r[2] as num).toInt(),
        arrivalTime: r[3] as String?,
        departureTime: r[4] as String?,
        distanceKm: (r[5] as num?)?.toDouble(),
        dayOffset: (r[6] as num?)?.toInt() ?? 0,
      );
      (_stopsByTrain[trainId] ??= []).add(stop);
    }

    // Resolve origin/destination + schedule availability on the summaries.
    final trainsJson2 = trainsJson['trains'] as List<dynamic>;
    _trains = [];
    _trainsBySlug.clear();
    _trainsById.clear();
    for (final row in trainsJson2) {
      final r = row as List<dynamic>;
      final id = (r[0] as num).toInt();
      final train = TrainSummary(
        id: id,
        slug: r[4] as String,
        trainNumber: r[1] as String,
        nameEn: r[2] as String,
        nameBn: r[3] as String,
        trainType: r[5] as String?,
        origin: _stationsById[(r[6] as num?)?.toInt()],
        destination: _stationsById[(r[7] as num?)?.toInt()],
        offDay: r[8] as String?,
        scheduleAvailable: (_stopsByTrain[id] ?? []).isNotEmpty,
        scheduleUpdatedAt: r[10] as String?,
        sourceName: _source,
      );
      _trains.add(train);
      _trainsBySlug[train.slug] = train;
      _trainsById[train.id] = train;
    }
    _loaded = true;
  }

  Future<void> _ensureFares() async {
    if (_faresLoaded) return;
    final faresJson = jsonDecode(
      await _loadDataString('assets/data/fares.json'),
    ) as Map<String, dynamic>;
    for (final row in (faresJson['fares'] as List<dynamic>)) {
      final r = row as List<dynamic>;
      final trainId = (r[0] as num).toInt();
      final from = _stationsById[(r[1] as num).toInt()];
      final to = _stationsById[(r[2] as num).toInt()];
      final fare = Fare(
        fromStation: from?.nameEn,
        toStation: to?.nameEn,
        fromStationBn: from?.nameBn,
        toStationBn: to?.nameBn,
        travelClass: r[3] as String,
        fareBdt: (r[4] as num).toDouble(),
        fareUpdatedAt: r[5] as String?,
        // r[6]: source code (0 = published_chart, 1 = computed_official_rate);
        // r[7]: fare distance km. Both optional for legacy datasets.
        source: r.length > 6
            ? switch ((r[6] as num?)?.toInt()) {
                0 => 'published_chart',
                1 => 'computed_official_rate',
                _ => null,
              }
            : null,
        fareDistanceKm:
            r.length > 7 ? (r[7] as num?)?.toDouble() : null,
      );
      (_faresByTrain[trainId] ??= []).add(fare);
    }
    _faresLoaded = true;
  }

  static bool _matches(String haystack, String needle) =>
      haystack.toLowerCase().contains(needle);

  Future<List<TrainSummary>> searchTrains({
    String? q,
    String? from,
    String? to,
  }) async {
    await ensureLoaded();
    final needle = q?.trim().toLowerCase();
    var results = _trains.where((train) {
      if (needle == null || needle.isEmpty) return true;
      return _matches(train.nameEn, needle) ||
          _matches(train.nameBn, needle) ||
          _matches(train.trainNumber, needle) ||
          _matches(train.slug, needle);
    }).toList();
    final hasFrom = from != null && from.trim().isNotEmpty;
    final hasTo = to != null && to.trim().isNotEmpty;
    if (hasFrom || hasTo) {
      final fromStation = _findStation(from?.trim());
      final toStation = _findStation(to?.trim());
      results = results.where((train) {
        final stops = _stopsByTrain[train.id] ?? [];
        final fromSeq = fromStation == null
            ? -1
            : _sequenceOf(stops, fromStation.id);
        final toSeq =
            toStation == null ? -1 : _sequenceOf(stops, toStation.id);
        if (fromStation != null && fromSeq < 0) return false;
        if (toStation != null && toSeq < 0) return false;
        if (fromStation != null && toStation != null) {
          return fromSeq < toSeq;
        }
        return true;
      }).toList();
    }
    return results;
  }

  int _sequenceOf(List<TrainStop> stops, int stationId) {
    for (final stop in stops) {
      if (stop.station.id == stationId) return stop.stopSequence;
    }
    return -1;
  }

  Station? _findStation(String? query) {
    if (query == null || query.isEmpty) return null;
    final needle = query.toLowerCase();
    for (final station in _stationsById.values) {
      if (station.slug == needle ||
          station.nameEn.toLowerCase() == needle ||
          station.nameBn == query) {
        return station;
      }
    }
    for (final station in _stationsById.values) {
      if (_matches(station.nameEn, needle) ||
          _matches(station.nameBn, needle)) {
        return station;
      }
    }
    return null;
  }

  Future<TrainDetail> getTrainDetail(String slug) async {
    await ensureLoaded();
    final train = _trainsBySlug[slug];
    if (train == null) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Train not found.',
      );
    }
    await _ensureFares();
    final stops = List<TrainStop>.from(_stopsByTrain[train.id] ?? []);
    final fares = List<Fare>.from(_faresByTrain[train.id] ?? []);
    return TrainDetail(
      train: train,
      sourceUrl: null,
      stops: stops,
      fares: fares,
      scheduleAvailable: stops.isNotEmpty,
    );
  }

  Future<List<Station>> searchStations({String? q}) async {
    await ensureLoaded();
    final needle = q?.trim().toLowerCase();
    final stations = _stationsById.values.toList()
      ..sort((a, b) => a.nameEn.compareTo(b.nameEn));
    if (needle == null || needle.isEmpty) return stations;
    return stations
        .where(
          (s) =>
              _matches(s.nameEn, needle) ||
              _matches(s.nameBn, needle) ||
              (s.code != null && _matches(s.code!, needle)) ||
              _matches(s.slug, needle),
        )
        .toList();
  }

  Station? stationBySlug(String slug) => _stationsBySlug[slug];

  Station? stationById(int id) => _stationsById[id];

  TrainSummary? trainBySlug(String slug) => _trainsBySlug[slug];

  TrainSummary? trainById(int id) => _trainsById[id];

  List<TrainStop> stopsForTrain(int trainId) =>
      List<TrainStop>.unmodifiable(_stopsByTrain[trainId] ?? []);

  /// All trains with bundled stops (route planner, v2.15.0).
  List<TrainSummary> get allTrains => List.unmodifiable(_trains);

  /// All stations (route planner picker, v2.15.0).
  List<Station> get allStations {
    final list = _stationsById.values.toList()
      ..sort((a, b) => a.nameEn.compareTo(b.nameEn));
    return list;
  }

  /// Trains currently running, from the bundled timetable.
  ///
  /// A train counts as running when [now] is between its origin
  /// departure and its final arrival — today's journey, or yesterday's
  /// for overnight trains (dayOffset stops). Trains whose off-day
  /// matches the journey date are excluded. Fares are empty: this is
  /// for the live map's estimated positions only, never a fare display.
  Future<List<RunningTrain>> trainsRunningNow({DateTime? now}) async {
    await ensureLoaded();
    final current = now ?? DateTime.now();
    const weekdays = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final results = <RunningTrain>[];
    for (final train in _trains) {
      final stops = _stopsByTrain[train.id] ?? [];
      if (stops.isEmpty) continue;
      for (final base in <DateTime>[
        DateTime(current.year, current.month, current.day)
            .subtract(const Duration(days: 1)),
        DateTime(current.year, current.month, current.day),
      ]) {
        if (train.offDay != null &&
            train.offDay!.toLowerCase() ==
                weekdays[base.weekday - 1].toLowerCase()) {
          continue;
        }
        final dep = _stopDateTime(stops.first, base, useArrival: false);
        final arr = _stopDateTime(stops.last, base, useArrival: true);
        if (dep == null || arr == null) continue;
        if (!current.isBefore(dep) && !current.isAfter(arr)) {
          results.add(
            RunningTrain(
              detail: TrainDetail(
                train: train,
                sourceUrl: null,
                stops: List<TrainStop>.from(stops),
                fares: const [],
                scheduleAvailable: true,
              ),
              journeyDate: base,
            ),
          );
          break;
        }
      }
    }
    return results;
  }

  /// Station board from the bundled timetable: trains due at [slug]
  /// within the next hour (and the past 10 minutes, for just-departed
  /// trains). Computed for today and yesterday (dayOffset stops).
  /// Platform is always null — the source has no platform data.
  Future<StationBoard> getStationBoard(String slug, {DateTime? now}) async {
    await ensureLoaded();
    final station = _stationsBySlug[slug];
    if (station == null) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Station not found.',
      );
    }
    final current = now ?? DateTime.now();
    final windowStart = current.subtract(const Duration(minutes: 10));
    final windowEnd = current.add(const Duration(hours: 1));
    final entries = <BoardEntry>[];
    for (final train in _trains) {
      final stops = _stopsByTrain[train.id] ?? [];
      for (final stop in stops) {
        if (stop.station.id != station.id) continue;
        for (final baseDate in <DateTime>[
          DateTime(current.year, current.month, current.day)
              .subtract(const Duration(days: 1)),
          DateTime(current.year, current.month, current.day),
        ]) {
          final arr = _stopDateTime(stop, baseDate, useArrival: true);
          final dep = _stopDateTime(stop, baseDate, useArrival: false);
          final due = dep ?? arr;
          if (due == null) continue;
          if (due.isBefore(windowStart) || due.isAfter(windowEnd)) continue;
          entries.add(
            BoardEntry(
              train: train,
              arrivalTime: arr != null ? _hhmm(arr) : null,
              departureTime: dep != null ? _hhmm(dep) : null,
              platform: null,
              status: 'scheduled',
            ),
          );
          break; // one entry per train per station
        }
      }
    }
    entries.sort((a, b) {
      final aTime = a.departureTime ?? a.arrivalTime ?? '';
      final bTime = b.departureTime ?? b.arrivalTime ?? '';
      return aTime.compareTo(bTime);
    });
    return StationBoard(
      station: station,
      generatedAt: current.toIso8601String(),
      trainsDue: entries,
      note: null,
    );
  }

  /// Full-day station board (v2.18.0): every TT-54 train stopping
  /// at [slug] on [date] (default today), sorted by scheduled
  /// time, with weekly off-day trains flagged instead of hidden.
  /// Works fully offline from the bundled dataset.
  Future<StationDayBoard> stationDayBoard(
    String slug, {
    DateTime? date,
  }) async {
    await ensureLoaded();
    final station = _stationsBySlug[slug];
    if (station == null) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Station not found.',
      );
    }
    return buildStationDayBoard(
      trains: _trains,
      stopsByTrain: _stopsByTrain,
      stationId: station.id,
      date: date ?? DateTime.now(),
    );
  }

  static DateTime? _stopDateTime(
    TrainStop stop,
    DateTime baseDate, {
    required bool useArrival,
  }) {
    final raw = useArrival ? stop.arrivalTime : stop.departureTime;
    final time = _parseTime(raw) ??
        _parseTime(useArrival ? stop.departureTime : stop.arrivalTime);
    if (time == null) return null;
    return baseDate.add(time).add(Duration(days: stop.dayOffset));
  }

  static Duration? _parseTime(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final s = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
    if (h == null || m == null) return null;
    return Duration(hours: h, minutes: m, seconds: s);
  }

  static String _hhmm(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';
}
