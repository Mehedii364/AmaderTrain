import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/station.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_trains_service.dart';
import '../services/local_data_service.dart';
import '../widgets/live_widgets.dart';

/// আশেপাশের ট্রেন রাডার (v2.8.0) — trains near YOU.
///
/// Deliberately different from the Live Map: the Live Map
/// shows every train's line across Bangladesh; the Radar
/// shows only trains around your own position, on a classic
/// radar scope with km rings (5/10/25/50), a rotating sweep,
/// and a nearest-first list with the time each train reaches
/// your nearest station.
///
/// Colours match the map: green = live passenger report,
/// red = late, grey = timetable estimate. Estimates are
/// always labelled অনুমান — never presented as live.
class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key});

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarBlip {
  const _RadarBlip({
    required this.row,
    required this.distanceKm,
    required this.bearingDeg,
    required this.etaText,
  });

  final LiveTrainRow row;
  final double distanceKm;

  /// Bearing from the user to the train (0 = north).
  final double bearingDeg;
  final String etaText;
}

class _RadarScreenState extends State<RadarScreen>
    with SingleTickerProviderStateMixin {
  List<LiveTrainRow> _rows = [];
  List<Station> _stations = [];
  LatLng? _myPos;
  Station? _nearestStation;
  bool _loading = true;
  bool _locationDenied = false;
  double _rangeKm = 25;
  DateTime? _updatedAt;
  Timer? _refreshTimer;
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();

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
    _sweep.dispose();
    super.dispose();
  }

  Future<LatLng?> _myPosition() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        _locationDenied = true;
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return LatLng(pos.latitude, pos.longitude);
    } catch (_) {
      return null;
    }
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
      final myPos = _myPos ?? await _myPosition();
      if (!mounted) return;
      Station? nearest;
      if (myPos != null) {
        var best = double.infinity;
        for (final s in stations) {
          if (!s.hasCoordinates) continue;
          final d = _haversineKm(myPos, LatLng(s.lat!, s.lng!));
          if (d < best) {
            best = d;
            nearest = s;
          }
        }
      }
      setState(() {
        _rows = buildLiveTrainRows(
          running: running,
          reports: reports,
          now: DateTime.now(),
          geometry: local.trackGeometry,
        ).where((row) => row.position != null).toList();
        _stations = stations;
        _myPos = myPos;
        _nearestStation = nearest;
        _loading = false;
        _updatedAt = DateTime.now();
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  static double _haversineKm(LatLng a, LatLng b) {
    const r = 6371.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(a.latitude * math.pi / 180) *
            math.cos(b.latitude * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.asin(math.sqrt(h));
  }

  static double _bearingDeg(LatLng a, LatLng b) {
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final y = math.sin(dLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  String _etaFor(LiveTrainRow row, AppStrings strings, AppState appState) {
    final nearest = _nearestStation;
    if (nearest != null) {
      final lastPassed = row.progress.lastPassedIndex ?? -1;
      for (var i = lastPassed + 1; i < row.stops.length; i++) {
        final stop = row.stops[i];
        if (stop.station.slug == nearest.slug) {
          var at = stopDateTime(stop, row.journeyDate, useArrival: true);
          if (at != null) {
            final delay = row.delayMinutes;
            if (delay != null && delay > 0) {
              at = at.add(Duration(minutes: delay));
            }
            return strings.get('radar_eta_station', {
              'station': nearest.nameFor(appState.language),
              'time': appState.formatTimeOfDay(at),
            });
          }
        }
      }
    }
    final next = row.nextStop;
    final expected = row.nextStopExpected;
    if (next != null && expected != null) {
      return strings.get('radar_eta_next', {
        'station': next.station.nameFor(appState.language),
        'time': appState.formatTimeOfDay(expected),
      });
    }
    return strings.get('radar_eta_unknown');
  }

  List<_RadarBlip> _blips(AppStrings strings, AppState appState) {
    final me = _myPos;
    if (me == null) return const [];
    final out = <_RadarBlip>[];
    for (final row in _rows) {
      final pos = row.position!;
      final d = _haversineKm(me, pos);
      if (d > _rangeKm) continue;
      out.add(_RadarBlip(
        row: row,
        distanceKm: d,
        bearingDeg: _bearingDeg(me, pos),
        etaText: _etaFor(row, strings, appState),
      ));
    }
    out.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    return out;
  }

  Color _colorFor(LiveTrainRow row) {
    if (row.isLate) return const Color(0xFFD32F2F);
    if (row.isLive) return const Color(0xFF1E8E3E);
    return Colors.grey.shade600;
  }

  void _openTrain(LiveTrainRow row) {
    Navigator.pushNamed(context, '/train', arguments: row.train.slug);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final blips = _blips(strings, appState);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('radar_title')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: strings.get('refresh'),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(
                  strings.get('radar_explain'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                if (_nearestStation != null)
                  Text(
                    strings.get('radar_my_station', {
                      'station': _nearestStation!.nameFor(lang),
                    }),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                if (_myPos == null)
                  Card(
                    color: Colors.amber.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(strings.get(
                          _locationDenied
                              ? 'radar_location_denied'
                              : 'radar_location_waiting')),
                    ),
                  ),
                const SizedBox(height: 8),
                // Range selector.
                Wrap(
                  spacing: 6,
                  children: [
                    for (final r in [5.0, 10.0, 25.0, 50.0])
                      ChoiceChip(
                        label: Text(strings.get('radar_range_km', {
                          'km': appState.formatNumber(r.toInt()),
                        })),
                        selected: _rangeKm == r,
                        onSelected: (_) => setState(() => _rangeKm = r),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                // Radar scope.
                Center(
                  child: SizedBox(
                    width: 330,
                    height: 330,
                    child: GestureDetector(
                      onTapDown: (details) =>
                          _onScopeTap(details, blips),
                      child: AnimatedBuilder(
                        animation: _sweep,
                        builder: (context, _) => CustomPaint(
                          painter: _RadarPainter(
                            blips: blips,
                            rangeKm: _rangeKm,
                            sweepAngle: _sweep.value * 2 * math.pi,
                            colorFor: _colorFor,
                            lang: lang,
                          ),
                          size: const Size(330, 330),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Legend.
                Wrap(
                  spacing: 12,
                  children: [
                    _legendDot(const Color(0xFF1E8E3E),
                        strings.get('legend_live')),
                    _legendDot(const Color(0xFFD32F2F),
                        strings.get('radar_late')),
                    _legendDot(Colors.grey.shade600,
                        strings.get('legend_estimated')),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  strings.get('radar_nearest_title'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                if (blips.isEmpty)
                  Text(strings.get('radar_none_in_range'))
                else
                  for (final b in blips)
                    Card(
                      child: ListTile(
                        leading: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(
                                BrPhotos.forTrainType(
                                    b.row.train.trainType),
                                width: 52,
                                height: 52,
                                fit: BoxFit.cover,
                              ),
                            ),
                            Positioned(
                              right: -5,
                              bottom: -5,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: _colorFor(b.row),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: Colors.white, width: 1.5),
                                ),
                                child: Transform.rotate(
                                  angle: (b.row.bearingDegrees ?? 0) *
                                      math.pi /
                                      180,
                                  child: const Icon(Icons.navigation,
                                      color: Colors.white, size: 13),
                                ),
                              ),
                            ),
                          ],
                        ),
                        title: Text(
                            '${b.row.train.trainNumber} ${b.row.train.nameFor(lang)}'),
                        subtitle: Text(
                            '${strings.get('radar_distance', {'km': _kmText(b.distanceKm, lang)} )}'
                            ' · ${b.row.isLive ? strings.get('radar_live') : strings.get('estimated')}'
                            '${b.row.isLate ? ' · ${strings.get('radar_late')}' : ''}'
                            '\n${b.etaText}'),
                        isThreeLine: true,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openTrain(b.row),
                      ),
                    ),
                if (_updatedAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      strings.get('radar_updated', {
                        'time': appState.formatTimeOfDay(_updatedAt!),
                      }),
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 1.5),
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11.5)),
      ],
    );
  }

  void _onScopeTap(TapDownDetails details, List<_RadarBlip> blips) {
    const size = 330.0;
    final center = Offset(size / 2, size / 2);
    final radius = size / 2 - 14;
    _RadarBlip? best;
    var bestDist = 34.0;
    for (final b in blips) {
      final p = _blipOffset(b, center, radius, _rangeKm);
      final d = (details.localPosition - p).distance;
      if (d < bestDist) {
        bestDist = d;
        best = b;
      }
    }
    if (best != null) _openTrain(best.row);
  }

  static String _kmText(double km, String lang) {
    final t = km.toStringAsFixed(1);
    if (lang != 'bn') return t;
    const bn = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    return t.replaceAllMapped(
        RegExp(r'[0-9]'), (m) => bn[int.parse(m[0]!)]);
  }

  static Offset _blipOffset(
      _RadarBlip b, Offset center, double radius, double rangeKm) {
    final r = (b.distanceKm / rangeKm).clamp(0.0, 1.0);
    final ang = b.bearingDeg * math.pi / 180;
    return Offset(
      center.dx + math.sin(ang) * radius * r,
      center.dy - math.cos(ang) * radius * r,
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.blips,
    required this.rangeKm,
    required this.sweepAngle,
    required this.colorFor,
    required this.lang,
  });

  final List<_RadarBlip> blips;
  final double rangeKm;
  final double sweepAngle;
  final Color Function(LiveTrainRow) colorFor;
  final String lang;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 14;

    // Scope background.
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = const Color(0xFF0B2417),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFF1E8E3E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Distance rings with km labels.
    final ringPaint = Paint()
      ..color = const Color(0xFF2E7D46).withOpacity(0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rings = rangeKm <= 5
        ? [1.0, 2.5, 5.0]
        : rangeKm <= 10
            ? [2.5, 5.0, 10.0]
            : rangeKm <= 25
                ? [5.0, 10.0, 25.0]
                : [10.0, 25.0, 50.0];
    for (final km in rings) {
      final r = radius * (km / rangeKm).clamp(0.0, 1.0);
      canvas.drawCircle(center, r, ringPaint);
      _text(canvas, '${km.toInt()}', Offset(center.dx + 3, center.dy - r + 2),
          9, const Color(0xFF8FE3A8));
    }
    // Cross lines + N marker.
    canvas.drawLine(Offset(center.dx - radius, center.dy),
        Offset(center.dx + radius, center.dy), ringPaint);
    canvas.drawLine(Offset(center.dx, center.dy - radius),
        Offset(center.dx, center.dy + radius), ringPaint);
    _text(canvas, 'N', Offset(center.dx, center.dy - radius - 4), 11,
        Colors.white, bold: true, centerText: true);

    // Sweep wedge.
    final sweepPaint = Paint()
      ..shader = SweepGradient(
        startAngle: sweepAngle - 0.9,
        endAngle: sweepAngle,
        colors: [
          const Color(0xFF2EE66B).withOpacity(0.0),
          const Color(0xFF2EE66B).withOpacity(0.35),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, sweepPaint);
    canvas.drawLine(
      center,
      Offset(center.dx + math.sin(sweepAngle) * radius,
          center.dy - math.cos(sweepAngle) * radius),
      Paint()
        ..color = const Color(0xFF2EE66B)
        ..strokeWidth = 2,
    );

    // Centre = you.
    canvas.drawCircle(center, 5, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      5,
      Paint()
        ..color = const Color(0xFFC9A227)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Blips: brighten as the sweep passes.
    for (final b in blips) {
      final r = (b.distanceKm / rangeKm).clamp(0.0, 1.0);
      final ang = b.bearingDeg * math.pi / 180;
      final p = Offset(
        center.dx + math.sin(ang) * radius * r,
        center.dy - math.cos(ang) * radius * r,
      );
      var diff = (sweepAngle - ang) % (2 * math.pi);
      if (diff < 0) diff += 2 * math.pi;
      final glow = diff < 1.2 ? 1 - diff / 1.2 : 0.0;
      final color = colorFor(b.row);
      // Live (passenger-reported) trains emit an expanding pulse
      // ring synced to the sweep; estimates stay static.
      if (b.row.isLive) {
        final phase = (sweepAngle / (2 * math.pi)) % 1.0;
        canvas.drawCircle(
          p,
          10 + phase * 16,
          Paint()
            ..color = color.withOpacity((1 - phase) * 0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      canvas.drawCircle(
        p,
        10 + glow * 6,
        Paint()..color = color.withOpacity(0.25 + glow * 0.5),
      );
      canvas.drawCircle(p, 8, Paint()..color = color);
      canvas.drawCircle(
        p,
        8,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      // Direction arrow.
      final dir = (b.row.bearingDegrees ?? b.bearingDeg) * math.pi / 180;
      final tip = Offset(
          p.dx + math.sin(dir) * 13, p.dy - math.cos(dir) * 13);
      canvas.drawLine(
        p,
        tip,
        Paint()
          ..color = Colors.white
          ..strokeWidth = 2.4,
      );
      // Train number beside the blip.
      _text(
        canvas,
        b.row.train.trainNumber,
        Offset(p.dx + 11, p.dy - 6),
        10.5,
        Colors.white,
        bold: true,
      );
    }
  }

  void _text(Canvas canvas, String text, Offset pos, double fontSize,
      Color color,
      {bool bold = false, bool centerText = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas,
        centerText ? Offset(pos.dx - tp.width / 2, pos.dy) : pos);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) => true;
}
