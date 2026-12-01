import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../models/live_report.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_trains_service.dart';
import '../services/local_data_service.dart';

enum _RadarFilter { all, late, onTime, up }

/// Radar — whole-Bangladesh map with every running train as a
/// direction arrow, plus station dots.
///
/// - Arrow direction = the train's direction of travel between the
///   nearest stops with verified coordinates. When the direction
///   cannot be computed, a plain train icon is shown instead.
/// - Red = late, green = on time, grey = estimate (delay unknown).
///   Only trains with a computable position are plotted — the rest
///   are listed in the live list, not on the map.
/// - Station dots: only the 71 stations with verified coordinates.
/// - Filters: সবগুলো / বিলম্বিত / সময়মতো / আপ (ঢাকাগামী).
///   "আপ" means the train's destination is Dhaka.
/// - Tapping a train opens its detail screen.
///
/// Live positions are passenger GPS reports; estimates come from the
/// timetable. Both are labelled on the legend line.
class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key});

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  List<LiveTrainRow> _rows = [];
  List<LatLng> _stationDots = [];
  bool _loading = true;
  DateTime? _updatedAt;
  Timer? _refreshTimer;
  _RadarFilter _filter = _RadarFilter.all;

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _load(),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final local = context.read<LocalDataService>();
    final api = context.read<ApiService>();
    try {
      final running = await local.trainsRunningNow();
      List<LiveReport> reports = [];
      try {
        reports = await api.getAllLive();
      } catch (_) {
        reports = [];
      }
      final stations = await local.searchStations();
      if (!mounted) return;
      setState(() {
        _rows = buildLiveTrainRows(
          running: running,
          reports: reports,
          now: DateTime.now(),
        ).where((row) => row.position != null).toList();
        _stationDots = [
          for (final station in stations)
            if (station.hasCoordinates)
              LatLng(station.lat!, station.lng!),
        ];
        _loading = false;
        _updatedAt = DateTime.now();
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<LiveTrainRow> get _visible {
    return _rows.where((row) {
      switch (_filter) {
        case _RadarFilter.all:
          return true;
        case _RadarFilter.late:
          return row.isLate;
        case _RadarFilter.onTime:
          return row.isOnTime;
        case _RadarFilter.up:
          return row.isUpToDhaka;
      }
    }).toList();
  }

  Color _colorFor(LiveTrainRow row) {
    if (row.isLate) return Colors.red.shade700;
    if (row.isOnTime) return Colors.green.shade700;
    return Colors.grey.shade600;
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('radar')),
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
            options: const MapOptions(
              initialCenter: LatLng(
                AppConfig.defaultMapLat,
                AppConfig.defaultMapLng,
              ),
              initialZoom: 7,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.mehedi364.traintracker',
              ),
              MarkerLayer(
                markers: [
                  // Station dots (verified coordinates only).
                  for (final point in _stationDots)
                    Marker(
                      point: point,
                      width: 8,
                      height: 8,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.grey.shade700,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  // Train arrows.
                  for (final row in _visible)
                    Marker(
                      point: row.position!,
                      width: 44,
                      height: 44,
                      child: GestureDetector(
                        onTap: () => Navigator.pushNamed(
                          context,
                          '/train',
                          arguments: row.train.slug,
                        ),
                        child: Transform.rotate(
                          angle: row.bearingDegrees == null
                              ? 0
                              : row.bearingDegrees! * math.pi / 180,
                          child: Container(
                            decoration: BoxDecoration(
                              color: _colorFor(row),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              row.bearingDegrees == null
                                  ? Icons.train
                                  : Icons.navigation,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution(strings.get('osm_attribution')),
                ],
              ),
            ],
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip(context, strings, _RadarFilter.all, 'filter_all'),
                      const SizedBox(width: 4),
                      _filterChip(context, strings, _RadarFilter.late, 'filter_late'),
                      const SizedBox(width: 4),
                      _filterChip(context, strings, _RadarFilter.onTime, 'filter_on_time'),
                      const SizedBox(width: 4),
                      _filterChip(context, strings, _RadarFilter.up, 'filter_up'),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_visible.isEmpty)
            Center(
              child: Card(
                margin: const EdgeInsets.all(32),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.radar, size: 40),
                      const SizedBox(height: 8),
                      Text(
                        strings.get('no_live_trains'),
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        strings.get('no_live_trains_detail'),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Text(
                  strings.get('radar_legend', {
                    'time': _updatedAt == null
                        ? '—'
                        : context
                            .read<AppState>()
                            .formatTimeOfDay(_updatedAt!),
                  }),
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(
    BuildContext context,
    AppStrings strings,
    _RadarFilter filter,
    String labelKey,
  ) {
    final selected = _filter == filter;
    return FilterChip(
      label: Text(strings.get(labelKey)),
      selected: selected,
      onSelected: (_) => setState(() => _filter = filter),
    );
  }
}
