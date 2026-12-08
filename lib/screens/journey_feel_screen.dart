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
import '../services/journey_feel_data.dart';
import '../services/local_data_service.dart';
import '../services/ride_3d_web_data.dart';
import '../theme/app_theme.dart';
import '../widgets/error_view.dart';
import '../widgets/premium.dart';

/// Journey Feel (যাত্রার অনুভূতি, v2.18.3 combined): the passenger-seat
/// experience of a train journey — window views, coach interior,
/// door view, rail-joint vibration, synthesized train sounds and
/// Bangla announcements (AI voice), stopping at EVERY scheduled
/// station of the selected train (Timetable 54).
///
/// The scene (assets/3d/journey_feel.html, bundled offline) is fed
/// the train's own stop list through JF.setStops(...). Position is
/// a timetable interpolation labelled আনুমানিক — never GPS; a
/// passenger live-report delay only shifts the displayed clock and
/// ETA. On the weekly off-day the screen opens with আজ চলবে না
/// plus the next running day and the scene plays as a timetable
/// preview (সময়সূচি প্রিভিউ).
///
/// Any WebView failure lands on an explanation card with buttons
/// to the 3D ride and the live map — the app never breaks.
class JourneyFeelScreen extends StatefulWidget {
  const JourneyFeelScreen({super.key, required this.slug});

  final String slug;

  @override
  State<JourneyFeelScreen> createState() => _JourneyFeelScreenState();
}

class _JourneyFeelScreenState extends State<JourneyFeelScreen> {
  late Future<TrainDetail> _future;
  late final WebViewController _controller;
  Timer? _readyTimeout;
  Timer? _refreshTimer;
  bool _pageFinished = false;
  bool _ready = false;
  bool _failed = false;
  TrainDetail? _detail;

  // Flutter HUD state. The scene engine is the source of truth
  // for the moving position; the bridge posts its state about
  // twice a second and the HUD mirrors it.
  String _view = 'seat';
  String _window = 'open';
  // Area graphics (v2.18.3): weather + verified district/bridge
  // state mirrored from the scene engine. One sound control
  // (below) governs every sound, weather included.
  String _weather = 'auto';
  String? _districtBn;
  String? _districtEn;
  String? _bridgeBn;
  bool _soundOn = true;
  double _volume = 0.7;
  bool _paused = false;
  int _timeScale = 1;
  int _engineSpeed = 0;
  String _enginePhase = 'dwell';
  int _engineStopIdx = 0;
  int _engineSegIdx = 0;
  int _engineNextIdx = 1;
  int? _delayMinutes;
  JourneyFeelJourney? _journey;
  DateTime _hudNow = DateTime.now();
  final ScrollController _timelineController = ScrollController();

  @override
  void initState() {
    super.initState();
    _future = context.read<ApiService>().getTrainDetail(widget.slug);
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF07130D))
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
        'JourneyFeelBridge',
        onMessageReceived: _onBridgeMessage,
      )
      ..loadFlutterAsset('assets/3d/journey_feel.html');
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
    _timelineController.dispose();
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
      _paused = false;
      _timeScale = 1;
      _view = 'seat';
      _window = 'open';
      _weather = 'auto';
      _districtBn = null;
      _districtEn = null;
      _bridgeBn = null;
    });
    _readyTimeout?.cancel();
    _readyTimeout = Timer(const Duration(seconds: 25), () {
      if (!_ready) _fail();
    });
    _controller.loadFlutterAsset('assets/3d/journey_feel.html');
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
      } else if (type == 'error') {
        _fail();
      } else if (type == 'state') {
        final speed = (decoded['speed'] as num?)?.round() ?? 0;
        final phase = decoded['phase'] as String? ?? 'dwell';
        final stopIdx = (decoded['stopIdx'] as num?)?.toInt() ?? 0;
        final segIdx = (decoded['segIdx'] as num?)?.toInt() ?? 0;
        final nextIdx = (decoded['nextIdx'] as num?)?.toInt() ?? 1;
        final districtBn = decoded['district_bn'] as String?;
        final districtEn = decoded['district_en'] as String?;
        final bridgeBn = decoded['bridge_bn'] as String?;
        final changed =
            speed != _engineSpeed ||
            phase != _enginePhase ||
            stopIdx != _engineStopIdx ||
            segIdx != _engineSegIdx ||
            nextIdx != _engineNextIdx ||
            districtBn != _districtBn ||
            districtEn != _districtEn ||
            bridgeBn != _bridgeBn;
        if (mounted && changed) {
          setState(() {
            _engineSpeed = speed;
            _enginePhase = phase;
            _engineStopIdx = stopIdx;
            _engineSegIdx = segIdx;
            _engineNextIdx = nextIdx;
            _districtBn = districtBn;
            _districtEn = districtEn;
            _bridgeBn = bridgeBn;
            _hudNow = DateTime.now();
          });
          _scrollTimelineToCurrent();
        }
      }
    } catch (_) {
      // Ignore malformed bridge messages.
    }
  }

  void _scrollTimelineToCurrent() {
    if (!_timelineController.hasClients) return;
    if (!_timelineController.position.hasContentDimensions) return;
    final current = _enginePhase == 'dwell' ? _engineStopIdx : _engineSegIdx;
    final target = (current * 132.0 - 60).clamp(
      0.0,
      _timelineController.position.maxScrollExtent,
    );
    _timelineController.animateTo(
      target,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOut,
    );
  }

  Future<void> _injectData() async {
    if (!_pageFinished) return;
    try {
      final detail = _detail ?? await _future;
      if (!mounted) return;
      _detail = detail;
      if (!journeyFeelEligible(detail)) return;
      final strings = context.read<AppState>().strings;
      final local = context.read<LocalDataService>();
      await local.ensureLoaded();
      if (!mounted) return;
      final now = DateTime.now();
      final payload = buildJourneyFeelPayload(
        detail: detail,
        now: now,
        offDayLabel: strings.weekdayLabel(detail.train.offDay),
        layers: local.mapLayers,
      );
      if (mounted) {
        setState(() {
          _journey = selectJourneyFeelJourney(detail: detail, now: now);
          _hudNow = now;
        });
      }
      await _controller.runJavaScript(
        'JF.setStops(${jsonEncode(payload['stops'])},'
        '${jsonEncode(payload['train'])},'
        '${jsonEncode(payload['bridges'])});'
        'JF.setWeather("$_weather");'
        'JF.startApp({startIndex:${payload['startIndex']},'
        'delayMinutes:0});'
        // Re-apply the Flutter control state so a retry/re-inject
        // never desyncs the engine from the HUD (window default
        // stays খোলা; sound follows the user's toggle/volume).
        'JF.setView("$_view");'
        'JF.setWin("$_window");'
        'JF.setSound($_soundOn,${_volume.toStringAsFixed(2)});',
      );
      await _refreshLive();
    } catch (_) {
      _fail();
    }
  }

  /// Refreshes the live-report delay shift. Offline or missing
  /// live data keeps the pure timetable estimate.
  Future<void> _refreshLive() async {
    final detail = _detail;
    if (!mounted || detail == null || !_ready || _failed) return;
    try {
      final now = DateTime.now();
      final journey = selectJourneyFeelJourney(detail: detail, now: now);
      final liveStatus = await context.read<ApiService>().getTrainLive(
        widget.slug,
      );
      if (!mounted) return;
      final progress = JourneyProgress.compute(
        stops: detail.stops,
        journeyDate: journey.journeyDate,
        now: now,
        live: liveStatus.live,
      );
      final delay = progress.delayMinutes;
      setState(() {
        _delayMinutes = delay;
        _journey = journey;
        _hudNow = now;
      });
      await _controller.runJavaScript('JF.setDelay(${delay ?? 0});');
    } catch (_) {
      // Keep the timetable estimate.
    }
  }

  /// Hides the page's own HTML chrome so the Flutter HUD is the
  /// single control surface. The scene, announcements and
  /// captions stay visible.
  Future<void> _applyHudCss() async {
    try {
      await _controller.runJavaScript(
        'var st=document.createElement(\'style\');'
        'st.textContent=\'#panel,#hudTop,#hudBottom,#fps{display:none!important}'
        '#announce{top:150px!important}'
        '#districtBoard{top:282px!important}'
        '#caption{bottom:210px!important}\';'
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

  void _setView(String view) {
    setState(() => _view = view);
    _js('JF.setView("$view");');
  }

  void _setWindow(String window) {
    setState(() => _window = window);
    _js('JF.setWin("$window");');
  }

  void _setWeather(String weather) {
    setState(() => _weather = weather);
    _js('JF.setWeather("$weather");');
  }

  void _setSound(bool on) {
    setState(() => _soundOn = on);
    _js('JF.setSound($on,${_volume.toStringAsFixed(2)});');
  }

  void _setVolume(double value) {
    setState(() => _volume = value);
    _js('JF.setSound($_soundOn,${value.toStringAsFixed(2)});');
  }

  void _togglePause() {
    setState(() => _paused = !_paused);
    _js('JF.setPaused($_paused);');
  }

  void _setTimeScale(int scale) {
    setState(() => _timeScale = scale);
    _js('JF.setTimeScale($scale);');
  }

  void _jumpTo(int index) {
    setState(() => _paused = false);
    _js('JF.jumpTo($index);');
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Scaffold(
      appBar: AppBar(title: Text(strings.get('journey_feel'))),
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
                  _future = context.read<ApiService>().getTrainDetail(
                    widget.slug,
                  );
                });
                _injectData();
              },
            );
          }
          final detail = snapshot.data;
          if (detail == null) return _loadingView(strings);
          _detail ??= detail;
          if (!journeyFeelEligible(detail)) {
            return _fallback(context, strings, strings.get('jf_unavailable'));
          }
          if (_failed) {
            return _fallback(
              context,
              strings,
              strings.get('jf_failed'),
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
                    Icons.airline_seat_recline_normal,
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
                  strings.get('jf_loading'),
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

  BoxDecoration _glass({double radius = 20}) {
    return BoxDecoration(
      color: AppColors.green900.withValues(alpha: 0.84),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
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
    final journey =
        _journey ?? selectJourneyFeelJourney(detail: detail, now: _hudNow);
    final stops = detail.stops;
    final nextIdx = _engineNextIdx.clamp(0, stops.length - 1);
    final nextStop = stops[nextIdx];
    final delay = _delayMinutes;
    final delayText = delay == null
        ? null
        : delay == 0
        ? strings.get('on_time')
        : delay < 0
        ? strings.get('minutes_early', {'n': '${-delay}'})
        : strings.get('approx_delay_minutes', {'n': '$delay'});
    final etaRange = _etaRangeText(appState, journey, nextStop);
    final currentStoppage = _enginePhase == 'dwell'
        ? journeyFeelStoppageMinutes(
            stops[_engineStopIdx.clamp(0, stops.length - 1)],
          )
        : null;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          children: [
            AnimatedEntrance(
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: _glass(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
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
                              Text(
                                '${stops.first.station.nameFor(lang)} → '
                                '${stops.last.station.nameFor(lang)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _hudPill(
                          icon: Icons.schedule_rounded,
                          label: strings.get('jf_estimate'),
                        ),
                        if (journey.isPreview)
                          _hudPill(
                            icon: Icons.play_circle_outline,
                            label: strings.get('jf_preview'),
                            gold: true,
                          ),
                        if (delayText != null)
                          _hudPill(
                            icon: Icons.timer_outlined,
                            label: delayText,
                            gold: delay != null && delay > 0,
                          ),
                        _hudPill(
                          icon: Icons.record_voice_over_outlined,
                          label: strings.get('jf_ai_voice'),
                        ),
                        if ((_districtBn ?? _districtEn) != null)
                          _hudPill(
                            icon: Icons.place_outlined,
                            label: strings.get('jf_district', {
                              'district': lang == 'bn'
                                  ? (_districtBn ?? _districtEn!)
                                  : (_districtEn ?? _districtBn!),
                            }),
                          ),
                        if (_bridgeBn != null)
                          _hudPill(
                            icon: Icons.waves,
                            label: strings.get('jf_crossing_bridge', {
                              'bridge': _bridgeBn!,
                            }),
                            gold: true,
                          ),
                      ],
                    ),
                    if (journey.offDayToday) ...[
                      const SizedBox(height: 8),
                      Text(
                        strings.get('jf_off_day_today', {
                          'day': strings.weekdayLabel(
                            _weekdayName(journey.nextRunningDate),
                          ),
                        }),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.gold300,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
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
                          appState.formatNumber(_engineSpeed),
                          style: const TextStyle(
                            fontSize: 26,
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
                            _enginePhase == 'dwell'
                                ? '${strings.get('jf_arriving')}: '
                                      '${stops[_engineStopIdx.clamp(0, stops.length - 1)].station.nameFor(lang)}'
                                : '${strings.get('jf_next_station')}: '
                                      '${nextStop.station.nameFor(lang)}',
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
                              if (etaRange != null)
                                '${strings.get('expected_time')}: $etaRange',
                              if (currentStoppage != null)
                                '${strings.get('jf_stoppage')} '
                                    '${appState.formatNumber(currentStoppage)} '
                                    '${strings.get('minutes')}',
                              if (_enginePhase == 'run')
                                strings.get('jf_departing', {
                                  'station':
                                      stops[_engineSegIdx.clamp(
                                            0,
                                            stops.length - 1,
                                          )]
                                          .station
                                          .nameFor(lang),
                                }),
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
            AnimatedEntrance(
              index: 2,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: _glass(radius: 18),
                child: SizedBox(
                  height: 92,
                  child: ListView.builder(
                    controller: _timelineController,
                    scrollDirection: Axis.horizontal,
                    physics: _adaptivePhysics(context),
                    itemCount: stops.length,
                    itemBuilder: (context, i) =>
                        _timelineStop(context, detail, journey, i, strings),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            AnimatedEntrance(
              index: 3,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: _glass(radius: 18),
                child: Column(
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: _adaptivePhysics(context),
                      child: Row(
                        children: [
                          _choicePill(
                            selected: _view == 'seat',
                            icon: Icons.airline_seat_recline_normal,
                            label: strings.get('jf_view_seat'),
                            onTap: () => _setView('seat'),
                          ),
                          _choicePill(
                            selected: _view == 'door',
                            icon: Icons.door_sliding_outlined,
                            label: strings.get('jf_view_door'),
                            onTap: () => _setView('door'),
                          ),
                          _choicePill(
                            selected: _view == 'inside',
                            icon: Icons.train_outlined,
                            label: strings.get('jf_view_inside'),
                            onTap: () => _setView('inside'),
                          ),
                          _choicePill(
                            selected: _view == 'chase',
                            icon: Icons.videocam_outlined,
                            label: strings.get('jf_view_outside'),
                            onTap: () => _setView('chase'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: _adaptivePhysics(context),
                      child: Row(
                        children: [
                          _choicePill(
                            selected: _window == 'open',
                            icon: Icons.window_outlined,
                            label: strings.get('jf_window_open'),
                            onTap: () => _setWindow('open'),
                          ),
                          _choicePill(
                            selected: _window == 'closed',
                            icon: Icons.blinds_closed_outlined,
                            label: strings.get('jf_window_closed'),
                            onTap: () => _setWindow('closed'),
                          ),
                          // Sealed AC glass only when the train's
                          // fare data has an AC class.
                          if (journeyFeelHasAcClass(detail))
                            _choicePill(
                              selected: _window == 'ac',
                              icon: Icons.ac_unit,
                              label: strings.get('jf_window_ac'),
                              onTap: () => _setWindow('ac'),
                            ),
                          const SizedBox(width: 4),
                          for (final scale in const [1, 2, 4])
                            _choicePill(
                              selected: _timeScale == scale,
                              label: '${appState.formatNumber(scale)}×',
                              onTap: () => _setTimeScale(scale),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: _adaptivePhysics(context),
                      child: Row(
                        children: [
                          _choicePill(
                            selected: _weather == 'auto',
                            icon: Icons.wb_sunny_outlined,
                            label: strings.get('jf_weather_auto'),
                            onTap: () => _setWeather('auto'),
                          ),
                          _choicePill(
                            selected: _weather == 'fog',
                            icon: Icons.foggy,
                            label: strings.get('jf_weather_fog'),
                            onTap: () => _setWeather('fog'),
                          ),
                          _choicePill(
                            selected: _weather == 'rain',
                            icon: Icons.umbrella_outlined,
                            label: strings.get('jf_weather_rain'),
                            onTap: () => _setWeather('rain'),
                          ),
                          _choicePill(
                            selected: _weather == 'evening',
                            icon: Icons.wb_twilight,
                            label: strings.get('jf_weather_evening'),
                            onTap: () => _setWeather('evening'),
                          ),
                          _choicePill(
                            selected: _weather == 'night',
                            icon: Icons.nightlight_outlined,
                            label: strings.get('jf_weather_night'),
                            onTap: () => _setWeather('night'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        IconButton.filled(
                          onPressed: _togglePause,
                          icon: Icon(
                            _paused
                                ? Icons.play_arrow_rounded
                                : Icons.pause_rounded,
                          ),
                          tooltip: strings.get(
                            _paused ? 'jf_play' : 'jf_pause',
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: () => _setSound(!_soundOn),
                          icon: Icon(
                            _soundOn ? Icons.volume_up : Icons.volume_off,
                          ),
                          tooltip: strings.get('jf_sound'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: AppColors.gold400,
                              inactiveTrackColor: Colors.white.withValues(
                                alpha: 0.25,
                              ),
                              thumbColor: AppColors.gold300,
                              overlayColor: AppColors.gold400.withValues(
                                alpha: 0.2,
                              ),
                              trackHeight: 3,
                            ),
                            child: Slider(
                              value: _volume,
                              min: 0,
                              max: 1,
                              onChanged: _soundOn ? _setVolume : null,
                            ),
                          ),
                        ),
                        Text(
                          strings.get('jf_volume'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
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

  String _weekdayName(DateTime date) {
    const names = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return names[date.weekday - 1];
  }

  /// ETA range text for [stop]: scheduled arrival ±2 minutes,
  /// shifted by the live-report delay when one exists. Null when
  /// the stop has no verified arrival time.
  String? _etaRangeText(
    AppState appState,
    JourneyFeelJourney journey,
    TrainStop stop,
  ) {
    final scheduled = stopDateTime(stop, journey.journeyDate, useArrival: true);
    if (scheduled == null) return null;
    final shift = Duration(minutes: _delayMinutes ?? 0);
    final from = scheduled.add(shift).subtract(const Duration(minutes: 2));
    final to = scheduled.add(shift).add(const Duration(minutes: 2));
    return '${appState.formatTimeOfDay(from)}–${appState.formatTimeOfDay(to)}';
  }

  Widget _timelineStop(
    BuildContext context,
    TrainDetail detail,
    JourneyFeelJourney journey,
    int index,
    AppStrings strings,
  ) {
    final appState = context.read<AppState>();
    final lang = appState.language;
    final stop = detail.stops[index];
    final isCurrent = _enginePhase == 'dwell'
        ? index == _engineStopIdx
        : index == _engineSegIdx;
    final isNext = _enginePhase == 'run' && index == _engineNextIdx;
    final isPassed =
        index < _engineSegIdx ||
        (_enginePhase == 'dwell' && index < _engineStopIdx);
    final arr = stopDateTime(stop, journey.journeyDate, useArrival: true);
    final dep = stopDateTime(stop, journey.journeyDate, useArrival: false);
    final stoppage = journeyFeelStoppageMinutes(stop);
    final timeText = [
      if (arr != null) appState.formatTimeOfDay(arr),
      if (dep != null) appState.formatTimeOfDay(dep),
    ].join('–');
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _jumpTo(index),
          child: Ink(
            width: 124,
            padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
            decoration: BoxDecoration(
              gradient: isCurrent ? AppColors.goldGradient : null,
              color: isCurrent
                  ? null
                  : Colors.white.withValues(alpha: isNext ? 0.2 : 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isCurrent || isNext
                    ? AppColors.gold400
                    : Colors.white.withValues(alpha: 0.2),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      isCurrent
                          ? Icons.train
                          : isPassed
                          ? Icons.check_circle_outline
                          : Icons.circle_outlined,
                      size: 13,
                      color: isCurrent ? AppColors.green900 : AppColors.gold300,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        stop.station.nameFor(lang),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: isCurrent ? AppColors.green900 : Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  timeText.isEmpty ? strings.get('not_verified') : timeText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: isCurrent
                        ? AppColors.green900
                        : Colors.white.withValues(alpha: 0.8),
                  ),
                ),
                Text(
                  stoppage != null
                      ? '${strings.get('jf_stoppage')} '
                            '${appState.formatNumber(stoppage)} '
                            '${strings.get('minutes')}'
                      : index == 0 || index == detail.stops.length - 1
                      ? ''
                      : strings.get('jf_not_stopping'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: isCurrent
                        ? AppColors.green900
                        : Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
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
          Icon(icon, size: 13, color: gold ? AppColors.gold300 : Colors.white),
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

  Widget _choicePill({
    required bool selected,
    required String label,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 16,
                      color: selected ? AppColors.green900 : AppColors.gold300,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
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
      ),
    );
  }

  Widget _fallback(
    BuildContext context,
    AppStrings strings,
    String message, {
    bool showRetry = false,
  }) {
    final detail = _detail;
    final webEligible = detail != null && ride3dWebEligible(detail);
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
                          Icons.airline_seat_recline_normal,
                          color: AppColors.gold300,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          strings.get('journey_feel'),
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
                    label: strings.get('jf_open_3d'),
                    icon: Icons.view_in_ar,
                    onPressed: () => Navigator.pushNamed(
                      context,
                      webEligible ? '/ride-3d-web' : '/ride-3d',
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
    return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
  }
  return const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
