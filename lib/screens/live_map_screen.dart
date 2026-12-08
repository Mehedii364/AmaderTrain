import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/error_view.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../map/estimated_position.dart';
import '../map/track_geometry.dart';
import '../map/map_type.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_report_store.dart';
import '../services/local_data_service.dart';
import '../widgets/live_badge.dart';
import '../widgets/live_widgets.dart';

/// Live map of trains with real map tiles.
///
/// Four tile styles (standard / satellite / hybrid / terrain, all free
/// and keyless) switchable from the map; the choice is saved in
/// SharedPreferences. Markers show the train NAME and number, and
/// animate smoothly between position updates so trains visibly move
/// along their route polyline.
///
/// Two kinds of markers, never confused:
/// - LIVE (coloured): a recent passenger-shared GPS position.
///   Labelled "সরাসরি" and always carries the
///   "User-reported — not official" badge.
/// - ESTIMATED (grey, dashed ring): timetable-estimated position,
///   computed only between stops with VERIFIED coordinates. Labelled
///   "অনুমান — সময়সূচি অনুযায়ী". Shown only for trains that are
///   running now and have no live report.
///
/// Tiles need internet. When they fail to load, the map falls back to
/// an offline view (markers on a plain background) with a notice.
class LiveMapScreen extends StatefulWidget {
  const LiveMapScreen({super.key});

  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen> {
  final MapController _mapController = MapController();

  List<LiveReport> _reports = [];
  List<_EstimatedTrain> _estimated = [];

  /// Rail-following track geometry (v2.17.1), loaded with the local
  /// dataset; null until loaded or when the asset is unavailable.
  TrackGeometry? _geometry;
  Map<String, List<TrainStop>> _liveStops = {};
  bool _loading = true;
  String? _error;
  Timer? _refreshTimer;
  Timer? _tickTimer;

  /// Animated marker positions (live + estimated), keyed by train slug.
  Map<String, LatLng> _displayPositions = {};

  /// Live-report glide: markers move from [_liveFrom] to [_liveTo]
  /// over one refresh interval so trains visibly travel instead of
  /// jumping between reports.
  Map<String, LatLng> _liveFrom = {};
  Map<String, LatLng> _liveTo = {};
  DateTime _liveAnimStart = DateTime.now();

  /// Travel direction per train (true = heading east). The train
  /// illustration faces the way the train is moving.
  Map<String, bool> _facingEast = {};

  LiveReport? _selectedLive;
  _EstimatedTrain? _selectedEstimated;
  List<LatLng> _routePoints = [];

  /// Whole-route mode: the map zooms out to the full route on the
  /// satellite layer. The previous map type is restored on exit.
  bool _fullRouteMode = false;
  MapType? _previousMapType;

  /// Tile failures this session; at [_tileErrorThreshold] the map
  /// switches to the offline view.
  int _tileErrors = 0;
  bool _tilesFailed = false;
  int _mapKey = 0;
  double _mapZoom = AppConfig.defaultMapZoom;

  static const int _tileErrorThreshold = 3;

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(
      AppConfig.liveRefreshInterval,
      (_) => _load(),
    );
    // One-second movement tick: live markers glide between reports
    // and estimated markers follow the timetable clock, so trains
    // move continuously with their location.
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _tickTimer?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  /// Advances every marker to where its train is right now.
  void _tick() {
    if (!mounted) return;
    final now = DateTime.now();
    final next = <String, LatLng>{};

    // Live reports: glide from the previous report position to the
    // latest one across the refresh interval.
    final elapsed = now.difference(_liveAnimStart).inMilliseconds;
    final span = AppConfig.liveRefreshInterval.inMilliseconds;
    final t = span <= 0 ? 1.0 : (elapsed / span).clamp(0.0, 1.0);
    for (final entry in _liveTo.entries) {
      final from = _liveFrom[entry.key] ?? entry.value;
      final to = entry.value;
      next[entry.key] = LatLng(
        from.latitude + (to.latitude - from.latitude) * t,
        from.longitude + (to.longitude - from.longitude) * t,
      );
      final dLng = to.longitude - from.longitude;
      if (dLng.abs() > 1e-7) _facingEast[entry.key] = dLng > 0;
    }

    // Estimated trains: the estimate is a continuous function of
    // the timetable clock, so recomputing it each second makes the
    // train travel along its route in real time.
    for (final est in _estimated) {
      final slug = est.train.slug;
      final position = estimateTrainPosition(
        stops: est.stops,
        journeyDate: est.journeyDate,
        now: now,
        geometry: _geometry,
      );
      if (position == null) {
        final previous = _displayPositions[slug];
        if (previous != null) next[slug] = previous;
        continue;
      }
      final previous = _displayPositions[slug];
      if (previous != null) {
        final dLng = position.longitude - previous.longitude;
        if (dLng.abs() > 1e-7) _facingEast[slug] = dLng > 0;
      }
      next[slug] = position;
    }

    setState(() => _displayPositions = next);
  }

  Future<void> _load() async {
    final api = context.read<ApiService>();
    final local = context.read<LocalDataService>();
    List<LiveReport> reports = _reports;
    String? error;
    try {
      reports = await api.getAllLive();
    } on ApiException catch (e) {
      // Live data is unavailable, but estimated positions from the
      // bundled timetable still work — keep those.
      error = localizedApiError(context.read<AppState>().strings, e);
    }
    List<RunningTrain> running = [];
    try {
      running = await local.trainsRunningNow();
      _geometry = local.trackGeometry;
    } catch (_) {
      running = [];
    }
    if (!mounted) return;
    final now = DateTime.now();
    final liveSlugs = reports.map((r) => r.train.slug).toSet();
    final estimated = <_EstimatedTrain>[];
    for (final rt in running) {
      if (liveSlugs.contains(rt.detail.train.slug)) continue;
      final position = estimateTrainPosition(
        stops: rt.detail.stops,
        journeyDate: rt.journeyDate,
        now: now,
        geometry: local.trackGeometry,
      );
      if (position == null) continue;
      final progress = JourneyProgress.compute(
        stops: rt.detail.stops,
        journeyDate: rt.journeyDate,
        now: now,
      );
      final nextStop = progress.nextStop;
      estimated.add(
        _EstimatedTrain(
          train: rt.detail.train,
          position: position,
          stops: rt.detail.stops,
          journeyDate: rt.journeyDate,
          nextStop: nextStop,
          nextStopTime: nextStop == null
              ? null
              : stopDateTime(nextStop, rt.journeyDate),
        ),
      );
    }
    // Live markers glide from where they are now to the newest
    // report position; first-time trains start at their report.
    _liveFrom = {
      for (final report in reports)
        report.train.slug: _displayPositions[report.train.slug] ??
            LatLng(report.position.lat, report.position.lng),
    };
    _liveTo = {
      for (final report in reports)
        report.train.slug:
            LatLng(report.position.lat, report.position.lng),
    };
    _liveAnimStart = DateTime.now();
    // Rail-line stops for live trains too (v2.7.0): the map
    // draws every running train's line, not only the selected.
    final liveStops = <String, List<TrainStop>>{};
    for (final rt in running) {
      liveStops[rt.detail.train.slug] = rt.detail.stops;
    }
    setState(() {
      _reports = reports;
      _estimated = estimated;
      _liveStops = liveStops;
      _loading = false;
      // Only a hard error when nothing at all can be shown.
      _error = (reports.isEmpty && estimated.isEmpty) ? error : null;
    });
    _tick();
  }

  void _onTileError() {
    _tileErrors++;
    if (_tileErrors >= _tileErrorThreshold && !_tilesFailed && mounted) {
      setState(() => _tilesFailed = true);
    }
  }

  void _retryTiles() {
    setState(() {
      _tileErrors = 0;
      _tilesFailed = false;
      _mapKey++;
    });
  }

  List<LatLng> _routePointsFor(List<TrainStop> stops) {
    // Rail-following route line (v2.17.1): the assembled track along
    // the real OSM rail line; straight station points only when no
    // geometry is available.
    final track = assembleTrack(stops, _geometry);
    if (track.isUsable) return track.points;
    return [
      for (final stop in stops)
        if (stop.station.hasCoordinates)
          LatLng(stop.station.lat!, stop.station.lng!),
    ];
  }

  Future<void> _selectLive(LiveReport report) async {
    final local = context.read<LocalDataService>();
    await local.ensureLoaded();
    if (!mounted) return;
    _geometry = local.trackGeometry;
    setState(() {
      _selectedLive = report;
      _selectedEstimated = null;
      _routePoints = _routePointsFor(
        local.stopsForTrain(report.train.id),
      );
    });
  }

  void _selectEstimated(_EstimatedTrain est) {
    setState(() {
      _selectedLive = null;
      _selectedEstimated = est;
      _routePoints = _routePointsFor(est.stops);
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedLive = null;
      _selectedEstimated = null;
      _routePoints = [];
    });
    _exitFullRoute();
  }

  /// Whole-route mode: satellite layer, camera fitted to the entire
  /// route with all stops. The previous map type is restored on exit.
  void _showFullRoute() {
    if (_routePoints.length < 2) return;
    final appState = context.read<AppState>();
    _previousMapType ??= appState.mapType;
    appState.setMapType(MapType.satellite);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(_routePoints),
        padding: const EdgeInsets.all(48),
      ),
    );
    setState(() => _fullRouteMode = true);
  }

  void _exitFullRoute() {
    if (!_fullRouteMode) return;
    final previous = _previousMapType;
    if (previous != null) {
      context.read<AppState>().setMapType(previous);
    }
    _mapController.move(
      const LatLng(AppConfig.defaultMapLat, AppConfig.defaultMapLng),
      AppConfig.defaultMapZoom,
    );
    setState(() {
      _fullRouteMode = false;
      _previousMapType = null;
    });
  }

  /// Greyscale filter marking an estimated (timetable) train: the
  /// same illustrated train, drained of colour so it can never be
  /// confused with a live passenger-reported train.
  static const List<double> _greyMatrix = <double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ];

  Marker _trainMarker({
    required LatLng point,
    required String label,
    required Color color,
    required bool estimated,
    required bool facingEast,
    required VoidCallback onTap,
    bool stale = false,
  }) {
    // Marker clarity (v2.6.0): larger train image on a white
    // halo with shadow so it reads on satellite + street
    // tiles, a direction arrow, a pulsing ring for live
    // reports, and zoom-aware scaling with a minimum size.
    final scale = (_mapZoom / 10).clamp(0.75, 1.35);
    final effectiveColor = estimated
        ? Colors.grey.shade700
        : stale
            ? const Color(0xFFD35400)
            : const Color(0xFF1E8E3E);
    final trainImage = Image.asset(
      facingEast
          ? 'assets/images/train_marker.png'
          : 'assets/images/train_marker_left.png',
      width: 104 * scale,
      height: 38 * scale,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) => Icon(
        Icons.train,
        color: effectiveColor,
        size: 34 * scale,
      ),
    );
    return Marker(
      point: point,
      width: 190 * scale,
      height: 84 * scale,
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            if (!estimated)
              Positioned(
                bottom: 2,
                child: _PulseRing(color: effectiveColor, size: 54 * scale),
              ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: effectiveColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black38,
                        blurRadius: 5,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        facingEast
                            ? Icons.arrow_forward
                            : Icons.arrow_back,
                        color: Colors.white,
                        size: 13,
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5 * scale,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.88),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: effectiveColor, width: 2),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black45,
                        blurRadius: 6,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: estimated
                      ? ColorFiltered(
                          colorFilter:
                              const ColorFilter.matrix(_greyMatrix),
                          child: trainImage,
                        )
                      : trainImage,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static const _bridgePairs = <List<String>>[
    ['paksey', 'bheramara'],
    ['ibrahimabad', 'bhuiyapur'],
    ['bhairab', 'ashuganj'],
    ['kaunia', 'teesta'],
    ['khulna', 'rupsa'],
  ];

  bool _isBridgeSegment(String a, String b) {
    bool has(String s, String k) => s.toLowerCase().contains(k);
    for (final p in _bridgePairs) {
      if ((has(a, p[0]) && has(b, p[1])) || (has(a, p[1]) && has(b, p[0]))) {
        return true;
      }
    }
    return false;
  }

  /// Bold rail lines for all running trains (v2.7.0).
  List<Polyline> _railPolylines() {
    final lines = <Polyline>[];
    final seen = <String>{};
    void addRoute(List<TrainStop> stops, LatLng? trainPos) {
      // Rail-following route line (v2.17.1).
      final track = assembleTrack(stops, _geometry);
      final pts = track.isUsable
          ? track.points
          : <LatLng>[
              for (final s in stops)
                if (s.station.hasCoordinates)
                  LatLng(s.station.lat!, s.station.lng!),
            ];
      final slugs = <String>[
        for (final s in stops)
          if (s.station.hasCoordinates) s.station.slug,
      ];
      if (pts.length < 2) return;
      final key = '${pts.first.latitude}_${pts.last.latitude}_${pts.length}';
      // Concept glow (v2.14.0): soft green halo + gold casing so
      // routes glow on the dark basemap, deep-green core on top.
      lines.add(Polyline(
        points: pts,
        color: const Color(0xFF2ECC71).withOpacity(0.22),
        strokeWidth: 11,
      ));
      lines.add(Polyline(
        points: pts,
        color: const Color(0xFFC9A227).withOpacity(0.85),
        strokeWidth: 5.5,
      ));
      lines.add(Polyline(
        points: pts,
        color: const Color(0xFF1B4332),
        strokeWidth: 3.2,
      ));
      // Bridge segments in gold on top.
      final coordStopIndexes = <int>[
        for (var i = 0; i < stops.length; i++)
          if (stops[i].station.hasCoordinates) i,
      ];
      for (var k = 0; k + 1 < slugs.length; k++) {
        if (!_isBridgeSegment(slugs[k], slugs[k + 1])) continue;
        List<LatLng> bridgePts;
        if (track.isUsable) {
          final from = track.stopPointIndex[coordStopIndexes[k]];
          final to = track.stopPointIndex[coordStopIndexes[k + 1]];
          if (from == null || to == null || to <= from) continue;
          bridgePts = pts.sublist(from, to + 1);
        } else {
          bridgePts = [pts[k], pts[k + 1]];
        }
        lines.add(Polyline(
          points: bridgePts,
          color: const Color(0xFFC9A227),
          strokeWidth: 4.5,
        ));
      }
      // Travelled portion dimmed: stops before the nearest
      // stop to the train position.
      if (trainPos != null && seen.add(key)) {
        var nearest = 0;
        var best = double.infinity;
        for (var i = 0; i < pts.length; i++) {
          final d = (pts[i].latitude - trainPos.latitude).abs() +
              (pts[i].longitude - trainPos.longitude).abs();
          if (d < best) {
            best = d;
            nearest = i;
          }
        }
        if (nearest > 0) {
          lines.add(Polyline(
            points: pts.sublist(0, nearest + 1),
            color: Colors.grey.withOpacity(0.55),
            strokeWidth: 3.2,
          ));
        }
      }
    }

    for (final est in _estimated) {
      addRoute(est.stops, _displayPositions[est.train.slug] ?? est.position);
    }
    for (final report in _reports) {
      final stops = _liveStops[report.train.slug];
      if (stops != null) {
        addRoute(
          stops,
          _displayPositions[report.train.slug] ??
              LatLng(report.position.lat, report.position.lng),
        );
      }
    }
    return lines;
  }

  /// Station dots + names along the drawn lines (v2.7.0).
  List<Marker> _stationDotMarkers(String lang) {
    final out = <Marker>[];
    final seen = <String>{};
    void addStops(List<TrainStop> stops) {
      for (final s in stops) {
        if (!s.station.hasCoordinates) continue;
        if (!seen.add(s.station.slug)) continue;
        final point = LatLng(s.station.lat!, s.station.lng!);
        out.add(Marker(
          point: point,
          width: _mapZoom >= 10 ? 110 : 14,
          height: _mapZoom >= 10 ? 30 : 14,
          child: _mapZoom >= 10
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.9),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                            color: const Color(0xFF1B4332), width: 1),
                      ),
                      child: Text(
                        s.station.nameFor(lang),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1B4332),
                        ),
                      ),
                    ),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: const Color(0xFF1B4332), width: 2),
                      ),
                    ),
                  ],
                )
              : Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: const Color(0xFF1B4332), width: 2),
                  ),
                ),
        ));
      }
    }

    for (final est in _estimated) {
      addStops(est.stops);
    }
    for (final stops in _liveStops.values) {
      addStops(stops);
    }
    return out;
  }

  Widget _legendRow(Color color, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.5),
            ),
          ),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 11.5)),
        ],
      ),
    );
  }

  /// Train markers with low-zoom clustering (v2.6.0). Below
  /// zoom 9, trains within a 0.35° grid cell collapse into a
  /// count bubble; tapping it zooms to the group.
  List<Marker> _clusteredTrainMarkers(AppStrings strings, String lang) {
    final entries = <({LatLng point, Marker marker})>[];
    final now = DateTime.now();
    for (final report in _reports) {
      final point = _displayPositions[report.train.slug] ??
          LatLng(report.position.lat, report.position.lng);
      final stale = report.position.reportedAt != null &&
          now.difference(report.position.reportedAt!).inMinutes > 10;
      entries.add((
        point: point,
        marker: _trainMarker(
          point: point,
          label:
              '${report.train.trainNumber} ${report.train.nameFor(lang)}',
          color: const Color(0xFF1E8E3E),
          estimated: false,
          stale: stale,
          facingEast: _facingEast[report.train.slug] ?? true,
          onTap: () => _selectLive(report),
        ),
      ));
    }
    for (final est in _estimated) {
      final point = _displayPositions[est.train.slug] ?? est.position;
      entries.add((
        point: point,
        marker: _trainMarker(
          point: point,
          label:
              '${est.train.trainNumber} ${est.train.nameFor(lang)} • ${strings.get('estimated')}',
          color: Colors.grey.shade600,
          estimated: true,
          facingEast: _facingEast[est.train.slug] ?? true,
          onTap: () => _selectEstimated(est),
        ),
      ));
    }
    if (_mapZoom >= 9 || entries.length < 4) {
      return entries.map((e) => e.marker).toList();
    }
    const cell = 0.35;
    final groups = <String, List<({LatLng point, Marker marker})>>{};
    for (final e in entries) {
      final key =
          '${(e.point.latitude / cell).floor()}_${(e.point.longitude / cell).floor()}';
      groups.putIfAbsent(key, () => []).add(e);
    }
    final out = <Marker>[];
    for (final group in groups.values) {
      if (group.length == 1) {
        out.add(group.first.marker);
      } else {
        final pts = group.map((e) => e.point).toList();
        final center = LatLng(
          pts.map((p) => p.latitude).reduce((a, b) => a + b) / pts.length,
          pts.map((p) => p.longitude).reduce((a, b) => a + b) / pts.length,
        );
        out.add(_clusterMarker(center, group.length, pts));
      }
    }
    return out;
  }

  /// Cluster marker (v2.6.0) for low zooms: a count bubble
  /// that zooms in when tapped.
  Marker _clusterMarker(LatLng point, int count, List<LatLng> members) {
    return Marker(
      point: point,
      width: 64,
      height: 64,
      child: GestureDetector(
        onTap: () {
          _mapController.fitCamera(
            CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(members),
              padding: const EdgeInsets.all(60),
            ),
          );
        },
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF1B4332),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 6,
                offset: Offset(0, 3),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            '$count',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final mapType = appState.mapType;
    final myReport = context.watch<LiveReportStore>().myActiveReport;
    final hasSelection =
        _selectedLive != null || _selectedEstimated != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('live_map')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: strings.get('refresh'),
            onPressed: _load,
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            key: ValueKey(_mapKey),
            mapController: _mapController,
            options: MapOptions(
              initialCenter: const LatLng(
                AppConfig.defaultMapLat,
                AppConfig.defaultMapLng,
              ),
              initialZoom: AppConfig.defaultMapZoom,
              onMapEvent: (event) {
                final z = event.camera.zoom;
                if ((z - _mapZoom).abs() > 0.4) {
                  setState(() => _mapZoom = z);
                }
              },
            ),
            children: [
              if (!_tilesFailed) ...[
                TileLayer(
                  urlTemplate: mapType.tileUrlTemplate,
                  userAgentPackageName: 'com.mehedi364.traintracker',
                  subdomains: mapType.subdomains,
                  errorTileCallback: (tile, error, stackTrace) =>
                      _onTileError(),
                ),
                if (mapType.overlayUrlTemplate != null)
                  TileLayer(
                    urlTemplate: mapType.overlayUrlTemplate!,
                    userAgentPackageName: 'com.mehedi364.traintracker',
                    errorTileCallback: (tile, error, stackTrace) =>
                        _onTileError(),
                  ),
              ] else
                Container(color: const Color(0xFFF8F7F2)),
              // Rail lines (v2.7.0): every running train's route
              // drawn bold — white casing + deep-green core so
              // the line is unmistakable on any tile style;
              // bridge segments in gold; travelled part dimmed.
              PolylineLayer(polylines: _railPolylines()),
              if (_routePoints.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _routePoints,
                      color: appState.trainColor,
                      strokeWidth: 3,
                    ),
                  ],
                ),
              if (_mapZoom >= 8.5)
                MarkerLayer(markers: _stationDotMarkers(lang)),
              MarkerLayer(
                markers: [
                  ..._clusteredTrainMarkers(strings, lang),
                  // The user's own position (if they are sharing now)
                  // uses a distinct icon — other users see only the
                  // train marker; this one is visible only to the
                  // sharer on their own device.
                  if (myReport != null)
                    Marker(
                      point: LatLng(
                        myReport.position.lat,
                        myReport.position.lng,
                      ),
                      width: 120,
                      height: 64,
                      alignment: Alignment.bottomCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade700,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                            child: Text(
                              strings.get('you_are_here'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Container(
                            decoration: BoxDecoration(
                              color: Colors.amber.shade700,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2,
                              ),
                            ),
                            child: const Icon(
                              Icons.person_pin_circle,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution(
                    strings.get(mapType.attributionKey),
                  ),
                ],
              ),
            ],
          ),
          // Marker legend (v2.6.0): what each colour means.
          Positioned(
            left: 12,
            bottom: 12,
            child: Card(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _legendRow(const Color(0xFF1E8E3E),
                        strings.get('legend_live')),
                    _legendRow(const Color(0xFFD35400),
                        strings.get('legend_stale')),
                    _legendRow(Colors.grey.shade600,
                        strings.get('legend_estimated')),
                    _legendRow(const Color(0xFFC9A227),
                        strings.get('legend_bridge')),
                    _legendRow(const Color(0xFF1B4332),
                        strings.get('legend_rail_line')),
                  ],
                ),
              ),
            ),
          ),
          // Map-type switcher (standard / satellite / hybrid / terrain).
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(
                  children: MapType.values.map((type) {
                    final selected = type == mapType;
                    return Expanded(
                      child: InkWell(
                        onTap: () =>
                            context.read<AppState>().setMapType(type),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding:
                              const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : null,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            strings.get(type.labelKey),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: selected ? Colors.white : null,
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
          // Live-count glass chip (v2.13.1): live passenger reports
          // vs timetable estimates, always labelled separately.
          Positioned(
            top: 64,
            left: 12,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF0B3D26).withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0xFFC9A227)),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black38,
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_reports
                      .any((r) => r.isActiveAt(DateTime.now())))
                    const LivePulseDot(size: 8)
                  else
                    const Icon(Icons.schedule,
                        size: 16, color: Color(0xFFE3B341)),
                  const SizedBox(width: 6),
                  Text(
                    '${context.read<AppState>().formatNumber(_reports.where((r) => r.isActiveAt(DateTime.now())).length)} ${strings.get('live_reports_now')} · ${context.read<AppState>().formatNumber(_estimated.length)} ${strings.get('legend_estimated')}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Offline notice + retry, when tiles fail to load.
          if (_tilesFailed)
            Positioned(
              top: 64,
              left: 12,
              right: 12,
              child: Card(
                color: Colors.amber.shade100,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.get('map_offline'),
                          style: TextStyle(
                            color: Colors.amber.shade900,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _retryTiles,
                        child: Text(strings.retry),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_error != null &&
              _reports.isEmpty &&
              _estimated.isEmpty)
            Center(
              child: Card(
                margin: const EdgeInsets.all(32),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh),
                        label: Text(strings.retry),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else if (_reports.isEmpty && _estimated.isEmpty)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        strings.get('no_live_trains'),
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.get('no_live_trains_detail'),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () =>
                            Navigator.pushNamed(context, '/share'),
                        icon: const Icon(Icons.share_location),
                        label: Text(strings.get('share_location')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // "You are sharing" chip, shown only to the sharer.
          if (myReport != null && !hasSelection)
            Positioned(
              left: 16,
              right: 16,
              bottom: 24,
              child: Chip(
                avatar: const Icon(Icons.person_pin_circle, size: 18),
                label: Text(strings.get('you_are_sharing')),
                backgroundColor:
                    Theme.of(context).colorScheme.primaryContainer,
              ),
            ),
          // Disclaimer footer, when markers are shown but nothing is
          // selected: live positions are user-reported, not official.
          if (!hasSelection &&
              (_reports.isNotEmpty || _estimated.isNotEmpty))
            Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.85),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    strings.userReportedBadge,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ),
          // Concept top banner (v2.14.0): next station glass pill.
          if (hasSelection) _nextStationBanner(context, strings, lang),
          // Selected-train detail card.
          if (hasSelection) _selectedCard(context, strings, lang),
        ],
      ),
    );
  }

  /// Nearest stop (with verified coordinates) to [pos] among
  /// [stops], with distance in km and compass direction from the
  /// station to the train. Null when no stop has coordinates.
  ({TrainStop stop, double km, String direction})? _nearestStop(
    List<TrainStop> stops,
    LatLng pos,
    String lang,
  ) {
    const distance = Distance();
    TrainStop? best;
    var bestKm = double.infinity;
    for (final s in stops) {
      if (!s.station.hasCoordinates) continue;
      final km = distance.as(
        LengthUnit.Kilometer,
        LatLng(s.station.lat!, s.station.lng!),
        pos,
      );
      if (km < bestKm) {
        bestKm = km;
        best = s;
      }
    }
    if (best == null) return null;
    final bearing = distance.bearing(
      LatLng(best.station.lat!, best.station.lng!),
      pos,
    );
    const dirsEn = [
      'north', 'north-east', 'east', 'south-east',
      'south', 'south-west', 'west', 'north-west',
    ];
    const dirsBn = [
      'উত্তরে', 'উত্তর-পূর্বে', 'পূর্বে', 'দক্ষিণ-পূর্বে',
      'দক্ষিণে', 'দক্ষিণ-পশ্চিমে', 'পশ্চিমে', 'উত্তর-পশ্চিমে',
    ];
    final idx = (((bearing + 360) % 360) / 45).round() % 8;
    return (
      stop: best,
      km: bestKm,
      direction: lang == 'bn' ? dirsBn[idx] : dirsEn[idx],
    );
  }

  /// Concept top glass banner: "পরবর্তী স্টেশন: X" for the
  /// selected train (estimated next stop, or nearest station
  /// ahead for a live report).
  Widget _nextStationBanner(
    BuildContext context,
    AppStrings strings,
    String lang,
  ) {
    final live = _selectedLive;
    final est = _selectedEstimated;
    String? nextName;
    if (est?.nextStop != null) {
      nextName = est!.nextStop!.station.nameFor(lang);
    } else if (live != null) {
      final stops = _liveStops[live.train.slug] ?? const <TrainStop>[];
      final pos = _displayPositions[live.train.slug] ??
          LatLng(live.position.lat, live.position.lng);
      final nearest = _nearestStop(stops, pos, lang);
      nextName = nearest?.stop.station.nameFor(lang);
    }
    if (nextName == null) return const SizedBox.shrink();
    return Positioned(
      top: 112,
      left: 16,
      right: 16,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xE60B3D26),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFC9A227), width: 1.2),
          boxShadow: const [
            BoxShadow(
              color: Colors.black38,
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            const Icon(
              Icons.location_on,
              color: Color(0xFFE3B341),
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${strings.get('next_stop')}: $nextName',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selectedCard(
    BuildContext context,
    AppStrings strings,
    String lang,
  ) {
    final live = _selectedLive;
    final est = _selectedEstimated;
    final train = live?.train ?? est!.train;
    final reported = live?.position.reportedAt != null
        ? DateFormat.Hm().format(live!.position.reportedAt!.toLocal())
        : null;

    // Concept glass detail card (v2.14.0): deep-green glass,
    // gold hairline, position + status lines like the concept.
    final stops = est?.stops ?? _liveStops[train.slug] ?? const <TrainStop>[];
    final pos = _displayPositions[train.slug] ??
        (live != null
            ? LatLng(live.position.lat, live.position.lng)
            : est?.position);
    final nearest =
        pos != null ? _nearestStop(stops, pos, lang) : null;
    final fmtNum = context.read<AppState>().formatNumber;

    return Positioned(
      left: 12,
      right: 12,
      bottom: 12,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xF20B3D26),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFC9A227), width: 1.2),
          boxShadow: const [
            BoxShadow(
              color: Colors.black45,
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: DefaultTextStyle(
            style: const TextStyle(color: Colors.white),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.train, color: Color(0xFFE3B341)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${train.nameFor(lang)} ${train.trainNumber}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70),
                    tooltip: strings.get('close'),
                    onPressed: _clearSelection,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (live != null)
                const LiveBadge()
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white38),
                  ),
                  child: Text(
                    strings.get('estimated_schedule'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              if (nearest != null)
                Text(
                  '${strings.get('position')}: '
                  '${nearest.stop.station.nameFor(lang)} '
                  '${strings.get('from_here')} '
                  '${fmtNum(nearest.km.round())} ${strings.get('km')} '
                  '${nearest.direction}',
                ),
              if (live != null) ...[
                if (live.position.speedKmh != null)
                  Text(
                    '${strings.get('speed')}: '
                    '${fmtNum(live.position.speedKmh!.round())} '
                    '${strings.get('kmh')}',
                  ),
                if (reported != null)
                  Text('${strings.get('reported_at')}: $reported'),
              ] else if (est != null) ...[
                if (est.nextStop != null)
                  Text(
                    '${strings.get('next_stop')}: '
                    '${est.nextStop!.station.nameFor(lang)}'
                    '${est.nextStopTime != null ? ' • ${DateFormat.Hm().format(est.nextStopTime!)}' : ''}',
                  ),
                Text(
                  strings.get('estimated_marker_note'),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/share',
                        arguments: train.slug,
                      ),
                      child: Text(strings.get('im_inside_train')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Color(0xFFC9A227)),
                      ),
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/train',
                        arguments: train.slug,
                      ),
                      child: Text(strings.get('view_train')),
                    ),
                  ),
                ],
              ),
              if (_routePoints.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFC9A227)),
                    ),
                    onPressed: _fullRouteMode ? _exitFullRoute : _showFullRoute,
                    icon: Icon(
                      _fullRouteMode ? Icons.close : Icons.route,
                    ),
                    label: Text(
                      strings.get(
                        _fullRouteMode
                            ? 'exit_full_route'
                            : 'show_full_route',
                      ),
                    ),
                  ),
                ),
              ],
            ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pulsing ring behind a live train marker (v2.6.0) so live
/// trains stand out at a glance on any tile style.
class _PulseRing extends StatefulWidget {
  const _PulseRing({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  State<_PulseRing> createState() => _PulseRingState();
}

class _PulseRingState extends State<_PulseRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final s = widget.size * (0.55 + 0.45 * t);
        return Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: widget.color.withOpacity(0.75 * (1 - t)),
              width: 3,
            ),
          ),
        );
      },
    );
  }
}

/// One train with a timetable-estimated position on the live map.
class _EstimatedTrain {
  const _EstimatedTrain({
    required this.train,
    required this.position,
    required this.stops,
    required this.journeyDate,
    this.nextStop,
    this.nextStopTime,
  });

  final TrainSummary train;
  final LatLng position;
  final List<TrainStop> stops;
  final DateTime journeyDate;
  final TrainStop? nextStop;
  final DateTime? nextStopTime;
}
