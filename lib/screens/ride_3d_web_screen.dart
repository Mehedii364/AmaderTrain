import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../l10n/app_strings.dart';
import '../models/journey.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/local_data_service.dart';
import '../services/ride_3d_web_data.dart';
import '../services/train_sound_service.dart';
import '../widgets/error_view.dart';

/// Real 3D ride (v2.17.0): a true Three.js 3D scene in a WebView.
///
/// The scene (assets/3d/ride.html, bundled offline) builds the track
/// from the train's own station coordinates, runs a BR-style train
/// along it and positions it by timetable interpolation — the same
/// honesty rules as the schematic ride: the position is an estimate
/// labelled "আনুমানিক অবস্থান (সময়সূচি অনুযায়ী)", shifted by a
/// passenger live-report delay only when one exists. Satellite
/// ground tiles load online when available; offline the stylized
/// fields keep the ride working.
///
/// Trains without enough verified station coordinates never reach
/// this screen's WebView: they get an explanation plus buttons to
/// the schematic 3D ride and the live map. Any WebView/WebGL
/// failure lands on the same fallback — the app never breaks.
class Ride3DWebScreen extends StatefulWidget {
  const Ride3DWebScreen({super.key, required this.slug});

  final String slug;

  @override
  State<Ride3DWebScreen> createState() => _Ride3DWebScreenState();
}

class _Ride3DWebScreenState extends State<Ride3DWebScreen> {
  late Future<TrainDetail> _future;
  late final WebViewController _controller;
  Timer? _readyTimeout;
  Timer? _refreshTimer;
  bool _pageFinished = false;
  bool _ready = false;
  bool _failed = false;
  TrainDetail? _detail;
  int? _sentJourneyMs;

  /// Journey sound layer (v2.18.0): driven by events from the 3D
  /// scene (crossings, bridges, stations) over the JS bridge.
  final TrainSoundService _sound = TrainSoundService();
  bool _soundPanelOpen = false;
  String? _nextStationBn;
  DateTime? _curveUntil;

  @override
  void initState() {
    super.initState();
    unawaited(_sound.init());
    _future = context.read<ApiService>().getTrainDetail(widget.slug);
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B2E23))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _pageFinished = true;
            _injectData();
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != false) _fail();
          },
        ),
      )
      ..addJavaScriptChannel(
        'RideBridge',
        onMessageReceived: _onBridgeMessage,
      )
      ..loadFlutterAsset('assets/3d/ride.html');
    _readyTimeout = Timer(const Duration(seconds: 25), () {
      if (!_ready) _fail();
    });
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _refreshLive(),
    );
  }

  @override
  void dispose() {
    _readyTimeout?.cancel();
    _refreshTimer?.cancel();
    unawaited(_sound.dispose());
    super.dispose();
  }

  void _fail() {
    if (!mounted || _failed) return;
    setState(() => _failed = true);
  }

  void _retry() {
    setState(() {
      _failed = false;
      _ready = false;
      _pageFinished = false;
      _sentJourneyMs = null;
    });
    _readyTimeout?.cancel();
    _readyTimeout = Timer(const Duration(seconds: 25), () {
      if (!_ready) _fail();
    });
    _controller.loadFlutterAsset('assets/3d/ride.html');
  }

  void _onBridgeMessage(JavaScriptMessage message) {
    try {
      final decoded = jsonDecode(message.message);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['type'] as String?;
      if (type == 'ready') {
        if (mounted) setState(() => _ready = true);
        _refreshLive();
      } else if (type == 'webgl-fail' || type == 'error') {
        _fail();
      } else if (type == 'ride-event') {
        _onRideEvent(decoded);
      } else if (type == 'ride-state') {
        _onRideState(decoded);
      }
    } catch (_) {
      // Ignore malformed bridge messages.
    }
  }

  /// Sound events from the 3D scene (v2.18.0). The scene knows the
  /// estimated position along the real track, so crossings, bridges
  /// and stations fire at their true places on the route.
  void _onRideEvent(Map<String, dynamic> e) {
    if (!_sound.enabled) return;
    final event = e['event'] as String?;
    switch (event) {
      case 'crossingApproach':
        unawaited(_sound.crossingApproach());
      case 'crossingClear':
        unawaited(_sound.crossingPassed());
      case 'stationArrive':
        final name = e['stationBn'] as String?;
        if (name != null && name.isNotEmpty) unawaited(_sound.arrival(name));
      case 'doorClose':
        unawaited(_sound.doorClose());
      case 'stationDepart':
        unawaited(_sound.guardWhistle());
        unawaited(Future<void>.delayed(
            const Duration(milliseconds: 1200), () {
          if (mounted) unawaited(_sound.horn());
        }));
        final next = _nextStationBn;
        if (next != null && next.isNotEmpty) {
          unawaited(Future<void>.delayed(const Duration(seconds: 4), () {
            if (mounted) unawaited(_sound.announceNext(next));
          }));
        }
      case 'curveEnter':
        _curveUntil = DateTime.now().add(const Duration(seconds: 6));
      case 'brakeStart':
        unawaited(_sound.brakeSqueal());
      case 'opposingTrainPass':
        unawaited(_sound.horn());
    }
  }

  /// 250 ms state stream from the scene: speed, bridge, dwelling.
  void _onRideState(Map<String, dynamic> e) {
    _nextStationBn = e['nextStationBn'] as String?;
    if (!_sound.enabled) return;
    _sound.update(
      speedKmh: (e['speedKmh'] as num?)?.toDouble() ?? 0,
      onBridge: e['onBridge'] == true,
      onCurve: _curveUntil != null && DateTime.now().isBefore(_curveUntil!),
      dwelling: e['dwelling'] == true,
    );
  }

  Future<void> _injectData() async {
    if (!_pageFinished) return;
    try {
      final detail = _detail ?? await _future;
      if (!mounted) return;
      _detail = detail;
      if (!ride3dWebEligible(detail)) return;
      final strings = context.read<AppState>().strings;
      final local = context.read<LocalDataService>();
      await local.ensureLoaded();
      if (!mounted) return;
      final now = DateTime.now();
      final payload = buildRide3dWebPayload(
        detail: detail,
        now: now,
        offDayLabel: strings.weekdayLabel(detail.train.offDay),
        geometry: local.trackGeometry,
        layers: local.mapLayers,
      );
      _sentJourneyMs = payload['journeyDateMs'] as int;
      await _controller.runJavaScript(
        'window.setTrainData(${jsonEncode(payload)})',
      );
      await _refreshLive();
    } catch (_) {
      _fail();
    }
  }

  /// Refreshes the live-report delay shift and the page clock.
  /// Offline or missing live data keeps the pure timetable estimate.
  Future<void> _refreshLive() async {
    final detail = _detail;
    if (!mounted || detail == null || !_ready || _failed) return;
    try {
      final now = DateTime.now();
      final journey = selectRide3dWebJourney(detail: detail, now: now);
      if (journey.journeyDate.millisecondsSinceEpoch != _sentJourneyMs) {
        // Journey rolled over (e.g. past midnight): resend full data.
        _sentJourneyMs = null;
        await _injectData();
        return;
      }
      final liveStatus =
          await context.read<ApiService>().getTrainLive(widget.slug);
      if (!mounted) return;
      final progress = JourneyProgress.compute(
        stops: detail.stops,
        journeyDate: journey.journeyDate,
        now: now,
        live: liveStatus.live,
      );
      final delay = progress.delayMinutes;
      await _controller.runJavaScript(
        'window.setDelay(${delay == null ? 'null' : delay});'
        'window.setNow(${now.millisecondsSinceEpoch});',
      );
    } catch (_) {
      // Keep the timetable estimate.
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Scaffold(
      appBar: AppBar(title: Text(strings.get('ride_3d_web'))),
      body: FutureBuilder<TrainDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: localizedApiError(strings, snapshot.error),
              onRetry: () {
                setState(() {
                  _detail = null;
                  _failed = false;
                  _future =
                      context.read<ApiService>().getTrainDetail(widget.slug);
                });
                _injectData();
              },
            );
          }
          final detail = snapshot.data;
          if (detail == null) {
            return const Center(child: CircularProgressIndicator());
          }
          _detail ??= detail;
          if (!ride3dWebEligible(detail)) {
            return _fallback(
              context,
              strings,
              strings.get('ride_3d_web_unavailable', {
                'percent':
                    (ride3dWebCoordCoverage(detail) * 100).round().toString(),
              }),
            );
          }
          if (_failed) {
            return _fallback(
              context,
              strings,
              strings.get('ride_3d_web_failed'),
              showRetry: true,
            );
          }
          return Stack(
            children: [
              WebViewWidget(controller: _controller),
              // Train sound controls (v2.18.0): on/off + volume.
              // Announcements use an AI voice — labelled in the panel.
              if (_ready)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FloatingActionButton.small(
                        heroTag: 'rideSound',
                        onPressed: () => setState(
                            () => _soundPanelOpen = !_soundPanelOpen),
                        child: Icon(_sound.enabled
                            ? Icons.volume_up
                            : Icons.volume_off),
                      ),
                      if (_soundPanelOpen)
                        Card(
                          child: SizedBox(
                            width: 220,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SwitchListTile(
                                    dense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                    title: Text(strings.get('train_sound'),
                                        style: const TextStyle(fontSize: 13)),
                                    value: _sound.enabled,
                                    onChanged: (v) async {
                                      await _sound.setEnabled(v);
                                      if (mounted) setState(() {});
                                    },
                                  ),
                                  if (_sound.enabled) ...[
                                    Row(
                                      children: [
                                        const Icon(Icons.volume_up, size: 18),
                                        Expanded(
                                          child: Slider(
                                            value: _sound.volume,
                                            onChanged: (v) async {
                                              await _sound.setVolume(v);
                                              if (mounted) setState(() {});
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.only(
                                          left: 8, bottom: 6),
                                      child: Text(
                                        strings.get('ai_voice_note'),
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              if (!_ready)
                Positioned.fill(
                  child: ColoredBox(
                    color: const Color(0xFF0B2E23),
                    child: Center(
                      child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          strings.get('ride_3d_web_loading'),
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _fallback(
    BuildContext context,
    AppStrings strings,
    String message, {
    bool showRetry = false,
  }) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.view_in_ar),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.get('ride_3d_web'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(message),
                const SizedBox(height: 16),
                if (showRetry) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh),
                      label: Text(strings.get('retry')),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pushNamed(
                      context,
                      '/ride-3d',
                      arguments: widget.slug,
                    ),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(strings.get('ride_3d_web_open_schematic')),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        Navigator.pushNamed(context, '/live-map'),
                    icon: const Icon(Icons.map),
                    label: Text(strings.get('live_map')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
