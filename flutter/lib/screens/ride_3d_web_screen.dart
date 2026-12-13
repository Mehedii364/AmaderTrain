import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../l10n/app_strings.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/train.dart';
import '../theme/app_theme.dart';
import '../map/track_geometry.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_report_store.dart';
import '../services/local_data_service.dart';
// Prefixed: GPS route-km projection / route validation.
import '../services/punctuality_service.dart' as punct;
import '../services/ride_3d_web_data.dart';
import '../services/ride_sound_service.dart';
import '../widgets/error_view.dart';
import '../widgets/passenger_gps_badge.dart';
import '../widgets/position_source_badge.dart';
import '../widgets/premium.dart';

/// Real 3D ride (v2.17.0): a true Three.js 3D scene in a WebView.
///
/// The scene (assets/3d/ride.html, bundled offline) builds the track
/// from the train's own station coordinates, runs a BR-style train
/// along it and positions it by timetable interpolation — the same
/// honesty rules as the schematic ride: the position is an estimate
/// labelled "আনুমানিক অবস্থান (সময়সূচি অনুযায়ী)", shifted by a
/// passenger live-report delay only when one exists. The one
/// exception (Phase গ): a FRESH passenger GPS report (≤10 min,
/// unexpired, route-validated) places the train at the reported
/// route-km, labelled "যাত্রী GPS · X মিনিট আগে" in the HUD and the
/// page pill; on expiry both fall back to the estimate. Satellite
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

  // Flutter HUD overlay state (presentation only; the 3D
  // engine and its WebView bridge are unchanged — HUD taps
  // click the page's own existing controls).
  Timer? _hudTimer;
  String _camMode = 'demo';
  bool _satOn = false;
  // Area graphics (v2.18.2): district/bridge banner + ambience
  // sound driven by the 3D scene's bridge messages.
  final RideSoundService _rideSound = RideSoundService();
  bool _soundOn = false;
  String _areaBanner = '';
  bool _playing = false;
  bool _liveMode = true;
  int? _rate;
  double _scrubValue = 0;
  bool _scrubbing = false;
  LivePosition? _livePosition;

  // Fresh passenger GPS (Phase গ): the newest report from the PHP
  // live status or the merged store (RTDB + own share), kept only
  // while fresh AND route-validated ([_gpsRouteKm] non-null).
  // Anything else displays as the timetable estimate.
  LivePosition? _phpLive;
  LivePosition? _gpsFix;
  double? _gpsRouteKm;
  TrackGeometry? _geometry;
  LiveReportStore? _store;
  int? _delayMinutes;
  int _manualDelay = 0; // user correction, per train/day
  JourneyProgress? _hudProgress;
  DateTime _hudNow = DateTime.now();

  @override
  void initState() {
    super.initState();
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
    _loadManualDelay();
    _hudTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _tickHud(),
    );
    // RTDB passenger-GPS merges land in the store; refresh the GPS
    // fix promptly instead of waiting for the 60 s PHP refresh.
    try {
      _store = context.read<LiveReportStore>();
      _store!.addListener(_onStoreChanged);
    } on ProviderNotFoundException {
      _store = null;
    }
  }

  @override
  void dispose() {
    _readyTimeout?.cancel();
    _refreshTimer?.cancel();
    _hudTimer?.cancel();
    _store?.removeListener(_onStoreChanged);
    _rideSound.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (!mounted || !_ready || _failed) return;
    final gpsJs = _applyGps(DateTime.now());
    _js('window.setGps($gpsJs);');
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
      _camMode = 'demo';
      _satOn = false;
      _playing = false;
      _liveMode = true;
      _rate = null;
      _scrubbing = false;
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
        unawaited(_applyHudCss());
        _refreshLive();
        _tickHud();
      } else if (type == 'webgl-fail' || type == 'error') {
        _fail();
      } else if (type == 'area') {
        final onBridge = decoded['onBridge'] == true;
        final bridgeName = decoded['bridgeNameBn'] as String? ?? '';
        final river = decoded['riverBn'] as String? ?? '';
        final district = decoded['districtBn'] as String? ?? '';
        final landmark = decoded['landmark'] as String? ?? '';
        final ambience = decoded['ambience'] as String? ?? 'field';
        _rideSound.setAmbience(ambience);
        if (mounted) {
          setState(() {
            _areaBanner = onBridge && bridgeName.isNotEmpty
                ? '🌉 $bridgeName${river.isNotEmpty ? ' — $river' : ''}'
                : district.isNotEmpty
                    ? '📍 $district জেলা${landmark.isNotEmpty ? ' · $landmark' : ''}'
                    : '';
          });
        }
      } else if (type == 'bridgeState') {
        if (decoded['on'] == true) {
          _rideSound.setAmbience('bridgeecho');
        }
      } else if (type == 'weather') {
        final mode = decoded['mode'] as String? ?? 'clear';
        // Weather-driven ambience: rain on the coach roof while
        // moving, dawn birds in foggy mornings, crickets at night.
        if (mode == 'rain') {
          _rideSound.setAmbience('rainroof');
        } else if (mode == 'fog') {
          _rideSound.setAmbience('dawn');
        } else if (mode == 'night') {
          _rideSound.setAmbience('crickets');
        } else if (mode == 'golden') {
          _rideSound.setAmbience('evening');
        }
      } else if (type == 'passing') {
        _rideSound.passingWhoosh();
      } else if (type == 'crossing') {
        if (decoded['bell'] == true) {
          _rideSound.crossingBell();
        } else {
          _rideSound.horn();
        }
      }
    } catch (_) {
      // Ignore malformed bridge messages.
    }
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
      _geometry = local.trackGeometry;
      final now = DateTime.now();
      final payload = buildRide3dWebPayload(
        detail: detail,
        now: now,
        offDayLabel: strings.weekdayLabel(detail.train.offDay),
        geometry: local.trackGeometry,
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

  /// Recomputes the fresh passenger GPS fix from the last PHP live
  /// status and the merged store report, route-validates it, updates
  /// HUD state and returns the `window.setGps(...)` argument JSON
  /// ('null' when no fresh, on-route fix exists — the page then
  /// shows the timetable estimate). A manual delay correction
  /// overrides GPS: the user moved the train themselves, so no GPS
  /// claim is made.
  String _applyGps(DateTime now) {
    final detail = _detail;
    var fix = _manualDelay != 0
        ? null
        : freshRide3dGps(
            phpLive: _phpLive,
            storeLive: _store?.reportFor(widget.slug, now: now)?.position,
            now: now,
          );
    double? routeKm;
    if (fix != null && detail != null && detail.stops.isNotEmpty) {
      routeKm = punct.routeKmForPosition(
        stops: detail.stops,
        lat: fix.lat,
        lng: fix.lng,
        geometry: _geometry,
      );
      // Off-route (or unplaceable) fix: never claim GPS in 3D.
      if (routeKm == null) fix = null;
    } else {
      fix = null;
    }
    if (mounted) {
      setState(() {
        _gpsFix = fix;
        _gpsRouteKm = routeKm;
      });
    }
    if (fix == null || routeKm == null) return 'null';
    return jsonEncode(buildRide3dGpsPayload(routeKm: routeKm, gps: fix));
  }

  /// True while the HUD may label the position passenger GPS:
  /// a route-validated fix that is still fresh at [_hudNow]
  /// (the 1 s HUD tick flips this off the moment it expires).
  bool get _gpsFreshNow {
    final fix = _gpsFix;
    if (fix == null || _gpsRouteKm == null || _manualDelay != 0) {
      return false;
    }
    return freshRide3dGps(phpLive: fix, now: _hudNow) != null;
  }

  /// Refreshes the live-report delay shift, the fresh passenger GPS
  /// fix and the page clock. Offline or missing live data keeps the
  /// pure timetable estimate.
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
      final delay = _manualDelay != 0 ? _manualDelay : progress.delayMinutes;
      if (mounted) {
        setState(() {
          _livePosition = liveStatus.live;
          _phpLive = liveStatus.live;
          _delayMinutes = delay;
          _hudProgress = progress;
          _hudNow = now;
        });
      }
      final gpsJs = _applyGps(now);
      await _controller.runJavaScript(
        'window.setDelay(${delay == null ? 'null' : delay});'
        'window.setNow(${now.millisecondsSinceEpoch});'
        'window.setGps($gpsJs);',
      );
    } catch (_) {
      // Keep the timetable estimate.
    }
  }

  /// Hides the page's own HTML chrome so the Flutter HUD is
  /// the single control surface. Presentation only: the 3D
  /// scene, station chips, train label and banners stay, and
  /// every HUD tap clicks the page's existing controls.
  Future<void> _applyHudCss() async {
    try {
      await _controller.runJavaScript(
        'var st=document.createElement(\'style\');'
        'st.textContent=\'.topbar,.pill,#clock,.panel,.progress,#areaBanner,#rainBtn,'
        '.controls,.cams,#hint{display:none!important}'
        '.stations{bottom:212px!important}'
        '#offBanner{top:150px!important}\';'
        'document.head.appendChild(st);',
      );
    } catch (_) {
      // HUD still works; the page chrome simply stays visible.
    }
  }

  void _js(String script) {
    unawaited(() async {
      try {
        await _controller.runJavaScript(script);
      } catch (_) {}
    }());
  }

  void _setCamera(String mode) {
    setState(() => _camMode = mode);
    _js("document.querySelector('.cam[data-m=\"$mode\"]')?.click();");
  }

  void _toggleSatellite() {
    setState(() => _satOn = !_satOn);
    _js("document.getElementById('satBtn')?.click();");
  }

  String get _delayKey {
    final n = DateTime.now();
    return 'ride_delay_${widget.slug}_${n.year}-${n.month}-${n.day}';
  }

  Future<void> _loadManualDelay() async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getInt(_delayKey) ?? 0;
    if (mounted && v != 0) {
      setState(() => _manualDelay = v);
      _refreshLive();
    }
  }

  Future<void> _setManualDelay(int minutes) async {
    final prefs = await SharedPreferences.getInstance();
    if (minutes == 0) {
      await prefs.remove(_delayKey);
    } else {
      await prefs.setInt(_delayKey, minutes);
    }
    if (!mounted) return;
    setState(() => _manualDelay = minutes);
    _refreshLive();
    _tickHud();
  }

  Future<void> _showDelayDialog(bool bn) async {
    var value = _manualDelay.toDouble();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(bn ? 'দেরি ঠিক করুন' : 'Correct delay'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(bn
                  ? 'ট্রেন কত মিনিট দেরিতে আছে? আনুমানিক অবস্থান সেই অনুযায়ী পিছিয়ে যাবে।'
                  : 'How many minutes late is the train?'),
              Slider(
                value: value,
                min: -30,
                max: 180,
                divisions: 42,
                label: '${value.round()}',
                onChanged: (v) => setLocal(() => value = v),
              ),
              Text('${value.round()} ${bn ? 'মিনিট' : 'min'}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 0),
              child: Text(bn ? 'মুছে ফেলুন' : 'Clear'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, value.round()),
              child: Text(bn ? 'ঠিক আছে' : 'OK'),
            ),
          ],
        ),
      ),
    );
    if (result != null) await _setManualDelay(result);
  }

  void _togglePlay() {
    // Play/Pause NEVER enters preview (reported bug: schedule
    // ran ahead of real time). In live mode it stays live
    // realtime; in preview (explicit rate chip / scrub only)
    // it toggles pause.
    if (_liveMode) {
      _goLive();
      return;
    }
    setState(() => _playing = !_playing);
    _js("document.getElementById('playBtn')?.click();");
  }

  void _goLive() {
    setState(() {
      _liveMode = true;
      _rate = null;
      _playing = false;
    });
    _js("document.getElementById('liveBtn')?.click();");
  }

  void _setRate(int rate) {
    setState(() {
      _liveMode = false;
      _rate = rate;
      _playing = true;
    });
    _js("document.querySelector('.spdchip[data-r=\"$rate\"]')?.click();");
  }

  void _onScrub(double value) {
    setState(() {
      _scrubValue = value;
      _scrubbing = true;
      _liveMode = false;
      _playing = false;
      _rate = null;
    });
    _js(
      'var s=document.getElementById(\'scrub\');'
      'if(s){s.value=${value.round()};'
      's.dispatchEvent(new Event(\'input\'));}',
    );
  }

  void _onScrubEnd(double value) {
    setState(() => _scrubbing = false);
    _js(
      'var s=document.getElementById(\'scrub\');'
      'if(s){s.dispatchEvent(new Event(\'change\'));}',
    );
  }

  /// One-second HUD refresh: recomputes the timetable progress
  /// (same math as the journey screen) for the speed / ETA /
  /// progress readouts and keeps the scrubber in sync while
  /// live. Display only — the 3D scene keeps its own clock.
  void _tickHud() {
    final detail = _detail;
    if (!mounted || detail == null || !_ready || _failed) return;
    if (!ride3dWebEligible(detail)) return;
    final now = DateTime.now();
    final journey = selectRide3dWebJourney(detail: detail, now: now);
    final progress = JourneyProgress.compute(
      stops: detail.stops,
      journeyDate: journey.journeyDate,
      now: now.subtract(Duration(minutes: _manualDelay)),
      live: _manualDelay != 0 ? null : _livePosition,
    );
    double? scrub;
    if (_liveMode && !_scrubbing && detail.stops.isNotEmpty) {
      final start = stopDateTime(
        detail.stops.first,
        journey.journeyDate,
        useArrival: false,
      )?.subtract(const Duration(minutes: 10));
      final end = stopDateTime(
        detail.stops.last,
        journey.journeyDate,
        useArrival: true,
      )?.add(const Duration(minutes: 10));
      if (start != null && end != null && end.isAfter(start)) {
        final total = end.difference(start).inSeconds;
        final elapsed = now.difference(start).inSeconds;
        scrub = (elapsed / total * 1000).clamp(0, 1000).toDouble();
      }
    }
    setState(() {
      _hudProgress = progress;
      _hudNow = now;
      if (scrub != null) _scrubValue = scrub;
    });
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
            return _loadingView(strings);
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
            return _loadingView(strings);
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
              if (!_ready)
                Positioned.fill(child: _loadingView(strings, overlay: true))
              else
                Positioned.fill(child: _hud(context, detail, strings)),
              if (_ready && _areaBanner.isNotEmpty)
                Positioned(
                  top: 10,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.green900.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.gold400),
                      ),
                      child: Text(
                        _areaBanner,
                        style: const TextStyle(
                          color: AppColors.gold400,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              if (_ready)
                Positioned(
                  top: 10,
                  right: 10,
                  child: IconButton.filled(
                    onPressed: () {
                      setState(() => _soundOn = !_soundOn);
                      _rideSound.setEnabled(_soundOn);
                    },
                    icon: Icon(_soundOn ? Icons.volume_up : Icons.volume_off),
                    tooltip: strings.get(
                        _soundOn ? 'ride_3d_sound_on' : 'ride_3d_sound_off'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _loadingView(AppStrings strings, {bool overlay = false}) {
    return ColoredBox(
      color: AppColors.green900,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    gradient: AppColors.goldGradient,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(
                    Icons.view_in_ar,
                    size: 34,
                    color: AppColors.green900,
                  ),
                ),
                const SizedBox(height: 18),
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: AppColors.gold400,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  strings.get('ride_3d_web_loading'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 16),
                const SizedBox(
                  width: 220,
                  child: ShimmerBox(height: 8, radius: 999),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Glass-style HUD card: translucent deep-green fill with a
  /// hairline light border (no heavy blur — smooth on the
  /// OPPO Reno 13 F).
  BoxDecoration _glass({double radius = 20, bool goldBorder = false}) {
    return BoxDecoration(
      color: AppColors.green900.withValues(alpha: 0.82),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: goldBorder
            ? AppColors.gold400.withValues(alpha: 0.65)
            : Colors.white.withValues(alpha: 0.18),
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.28),
          blurRadius: 12,
          offset: const Offset(0, 5),
        ),
      ],
    );
  }

  Widget _hud(BuildContext context, TrainDetail detail, AppStrings strings) {
    final appState = context.watch<AppState>();
    final lang = appState.language;
    final progress = _hudProgress ??
        JourneyProgress.compute(
          stops: detail.stops,
          journeyDate:
              selectRide3dWebJourney(detail: detail, now: _hudNow).journeyDate,
          now: _hudNow,
          live: _livePosition,
        );
    final journeyDate =
        selectRide3dWebJourney(detail: detail, now: _hudNow).journeyDate;
    final speed = segmentSpeedKmh(
      stops: detail.stops,
      journeyDate: journeyDate,
      progress: progress,
      now: _hudNow,
    );
    final eta = nextStopEta(
      stops: detail.stops,
      journeyDate: journeyDate,
      progress: progress,
    );
    final toNext = distanceToNextKm(
      detail.stops,
      progress.lastPassedIndex,
      progress.nextStopIndex,
    );
    final remaining = remainingDistanceKm(progress);
    final delay = _manualDelay != 0 ? _manualDelay : (_delayMinutes ?? progress.delayMinutes);
    final delayText = delay == null
        ? null
        : delay == 0
            ? strings.get('on_time')
            : delay < 0
                ? strings.get('minutes_early', {'n': '${-delay}'})
                : strings.get('approx_delay_minutes', {'n': '$delay'});

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          children: [
            // Top glass card: train, estimate label, clock and
            // the satellite toggle.
            AnimatedEntrance(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: _glass(),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: AppColors.goldGradient,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.train,
                        size: 24,
                        color: AppColors.green900,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${detail.train.nameFor(lang)} '
                            '(${appState.toBnDigits(detail.train.trainNumber)})',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              // Source + age (Phase গ): fresh
                              // passenger GPS reads "যাত্রীর GPS ·
                              // X মিনিট আগে"; otherwise the
                              // timetable-estimate tier. Never a
                              // GPS claim without fresh data.
                              SourceTierBadge(
                                slug: widget.slug,
                                hasGps: _gpsFreshNow,
                                routeValidated: _gpsRouteKm != null,
                                reportedAt: _gpsFix?.reportedAt,
                                onDark: true,
                              ),
                              if (delayText != null)
                                _hudPill(
                                  icon: Icons.timer_outlined,
                                  label: delayText,
                                  gold: delay != null && delay > 0,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          appState.formatTimeOfDay(_hudNow),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.gold300,
                          ),
                        ),
                        const SizedBox(height: 6),
                        _satelliteToggle(strings),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            // Big stop control while THIS device is sharing
            // (renders nothing otherwise).
            const StopSharingBanner(),
            const SizedBox(height: 8),
            // Speed / next-stop / ETA glass card.
            AnimatedEntrance(
              index: 1,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: _glass(radius: 18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          speed == null
                              ? strings.get('unknown_data')
                              : appState.formatNumber(speed.round()),
                          style: TextStyle(
                            fontSize: speed == null ? 15 : 26,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            height: 1.1,
                          ),
                        ),
                        Text(
                          strings.get('kmh'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.75),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      width: 1,
                      height: 46,
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            progress.nextStop == null
                                ? '—'
                                : '${strings.get('next_stop')}: '
                                    '${progress.nextStop!.station.nameFor(lang)}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              if (eta != null)
                                '${strings.get('expected_time')}: '
                                    '${appState.formatTimeOfDay(eta)}',
                              if (toNext != null)
                                strings.get('km_to_go', {
                                  'n': appState.formatNumber(toNext.round()),
                                })
                              else
                                strings.get('not_verified'),
                              if (remaining != null)
                                '${strings.get('remaining_distance')}: '
                                    '${appState.formatNumber(remaining.round())} '
                                    '${strings.get('km')}',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(),
            // Camera pills (premium round/pill buttons).
            AnimatedEntrance(
              index: 2,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: _adaptivePhysics(context),
                child: Row(
                  children: [
                    _camPill(
                      'demo',
                      Icons.play_circle_outline,
                      lang == 'bn' ? 'ডেমো' : 'Demo',
                    ),
                    _camPill(
                      'behind',
                      Icons.videocam_outlined,
                      strings.get('ride_3d_chase'),
                    ),
                    _camPill(
                      'side',
                      Icons.panorama_horizontal_outlined,
                      strings.get('ride_3d_side'),
                    ),
                    _camPill(
                      'orbit',
                      Icons.threed_rotation,
                      strings.get('ride_3d_orbit'),
                    ),
                    _camPill(
                      'driver',
                      Icons.airline_seat_recline_normal,
                      strings.get('ride_3d_driver'),
                    ),
                    _camPill(
                      'full',
                      Icons.map_outlined,
                      lang == 'bn' ? 'পুরো পথ' : 'Full route',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Playback glass card: progress, scrubber, live and
            // speed-rate chips.
            AnimatedEntrance(
              index: 3,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: _glass(radius: 18),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: progress.progressFraction,
                        minHeight: 6,
                        backgroundColor: Colors.white.withValues(alpha: 0.22),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          AppColors.gold400,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            detail.stops.first.station.nameFor(lang),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.white.withValues(alpha: 0.8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            detail.stops.last.station.nameFor(lang),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.white.withValues(alpha: 0.8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        _playButton(),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: AppColors.gold400,
                              inactiveTrackColor:
                                  Colors.white.withValues(alpha: 0.25),
                              thumbColor: AppColors.gold300,
                              overlayColor:
                                  AppColors.gold400.withValues(alpha: 0.2),
                              trackHeight: 3,
                            ),
                            child: Slider(
                              value: _scrubValue,
                              min: 0,
                              max: 1000,
                              onChanged: _onScrub,
                              onChangeEnd: _onScrubEnd,
                            ),
                          ),
                        ),
                        _livePill(strings),
                      ],
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: _adaptivePhysics(context),
                      child: Row(
                        children: [
                          if (!_liveMode)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _hudPill(
                                icon: Icons.fast_forward,
                                label: lang == 'bn'
                                    ? 'প্রিভিউ ${_rate ?? 1}× — আসল অবস্থান নয়'
                                    : 'Preview ${_rate ?? 1}x — not live',
                                gold: true,
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              avatar: const Icon(Icons.timer_outlined, size: 16),
                              label: Text(_manualDelay != 0
                                  ? (lang == 'bn'
                                      ? 'দেরি $_manualDelay মিনিট'
                                      : 'Delay $_manualDelay min')
                                  : (lang == 'bn'
                                      ? 'দেরি ঠিক করুন'
                                      : 'Correct delay')),
                              onPressed: () => _showDelayDialog(lang == 'bn'),
                            ),
                          ),
                          for (final rate in const [10, 30, 60])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _rateChip(rate, appState),
                            ),
                          // Sharing is reachable from the 3D ride
                          // too, prefilled with this train.
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              avatar: const Icon(Icons.share_location,
                                  size: 16),
                              label: Text(strings.get('im_inside_train')),
                              onPressed: () => Navigator.pushNamed(
                                context,
                                '/share',
                                arguments: widget.slug,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hudPill({
    required IconData icon,
    required String label,
    bool gold = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: gold
            ? AppColors.gold500.withValues(alpha: 0.25)
            : Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: gold ? AppColors.gold400 : Colors.white.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: gold ? AppColors.gold300 : Colors.white,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: gold ? AppColors.gold100 : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _satelliteToggle(AppStrings strings) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: _toggleSatellite,
        child: Ink(
          decoration: BoxDecoration(
            gradient: _satOn ? AppColors.goldGradient : null,
            color: _satOn ? null : Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: _satOn
                  ? AppColors.gold400
                  : Colors.white.withValues(alpha: 0.35),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.satellite_alt,
                  size: 16,
                  color: _satOn ? AppColors.green900 : Colors.white,
                ),
                const SizedBox(width: 5),
                Text(
                  strings.get('ride_3d_satellite'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _satOn ? AppColors.green900 : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _camPill(String mode, IconData icon, String label) {
    final selected = _camMode == mode;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => _setCamera(mode),
          child: Ink(
            decoration: BoxDecoration(
              gradient: selected ? AppColors.goldGradient : null,
              color:
                  selected ? null : AppColors.green900.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected
                    ? AppColors.gold400
                    : Colors.white.withValues(alpha: 0.22),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 17,
                    color: selected ? AppColors.green900 : AppColors.gold300,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected ? AppColors.green900 : Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _playButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: _togglePlay,
        child: Ink(
          width: 46,
          height: 46,
          decoration: const BoxDecoration(
            gradient: AppColors.goldGradient,
            shape: BoxShape.circle,
          ),
          child: Icon(
            _playing && !_liveMode
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            size: 26,
            color: AppColors.green900,
          ),
        ),
      ),
    );
  }

  Widget _livePill(AppStrings strings) {
    final selected = _liveMode;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: _goLive,
        child: Ink(
          decoration: BoxDecoration(
            gradient: selected ? AppColors.goldGradient : null,
            color: selected ? null : Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? AppColors.gold400
                  : Colors.white.withValues(alpha: 0.3),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.my_location,
                  size: 15,
                  color: selected ? AppColors.green900 : Colors.white,
                ),
                const SizedBox(width: 5),
                Text(
                  strings.get('now'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.green900 : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rateChip(int rate, AppState appState) {
    final selected = !_liveMode && _rate == rate;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => _setRate(rate),
        child: Ink(
          decoration: BoxDecoration(
            gradient: selected ? AppColors.goldGradient : null,
            color: selected ? null : Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? AppColors.gold400
                  : Colors.white.withValues(alpha: 0.3),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              '${appState.formatNumber(rate)}×',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.green900 : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _fallback(
    BuildContext context,
    AppStrings strings,
    String message, {
    bool showRetry = false,
  }) {
    return SafeArea(
      child: ListView(
        physics: _adaptivePhysics(context),
        padding: const EdgeInsets.all(16),
        children: [
          AnimatedEntrance(
            child: PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          gradient: AppColors.heroGradient,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.view_in_ar,
                          color: AppColors.gold300,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          strings.get('ride_3d_web'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(message),
                  const SizedBox(height: 16),
                  if (showRetry) ...[
                    PremiumButton(
                      label: strings.get('retry'),
                      icon: Icons.refresh,
                      onPressed: _retry,
                    ),
                    const SizedBox(height: 10),
                  ],
                  PremiumButton(
                    label: strings.get('ride_3d_web_open_schematic'),
                    icon: Icons.play_arrow,
                    onPressed: () => Navigator.pushNamed(
                      context,
                      '/ride-3d',
                      arguments: widget.slug,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.pushNamed(context, '/live-map'),
                      icon: const Icon(Icons.map),
                      label: Text(strings.get('live_map')),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pushNamed(
                        context,
                        '/share',
                        arguments: widget.slug,
                      ),
                      icon: const Icon(Icons.share_location),
                      label: Text(strings.get('im_inside_train')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Platform-adaptive scroll physics: bounce on Apple platforms,
/// clamping elsewhere; brand styling stays identical.
ScrollPhysics _adaptivePhysics(BuildContext context) {
  final platform = Theme.of(context).platform;
  if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
    return const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }
  return const ClampingScrollPhysics(
    parent: AlwaysScrollableScrollPhysics(),
  );
}
