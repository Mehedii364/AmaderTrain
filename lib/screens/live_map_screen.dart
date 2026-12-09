import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../widgets/error_view.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../map/estimated_position.dart';
import '../map/map_layers.dart';
import '../map/track_geometry.dart';
import '../map/map_type.dart';
import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/station.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_report_store.dart';
import '../services/local_data_service.dart';
import '../services/location_service.dart';
import '../services/passenger_gps_service.dart';
// Prefixed: punctuality + GPS position math (route-km, dwell,
// segment distances); delay/ETA contract math lives in journey.dart.

import '../services/punctuality_service.dart' as punct;
import '../services/push_notification_service.dart';
import '../widgets/live_widgets.dart';
import '../widgets/passenger_gps_badge.dart';
import '../widgets/position_source_badge.dart';

/// Live map of trains with real map tiles.
///
/// Four tile styles (standard / satellite / hybrid / terrain, all free
/// and keyless) switchable from the map; the choice is saved in
/// SharedPreferences. Markers show the train NAME and number, and
/// animate smoothly between position updates so trains visibly move
/// along their route polyline.
///
/// Three marker tiers, never confused (v2.18.0 graphics):
/// - PASSENGER GPS (green ring, soft pulse): a recent GPS report
///   from a passenger on the train. Labelled "যাত্রীর GPS" with
///   the report's age ("২ মিনিট আগে"); the marker falls back to
///   the estimate the moment the report expires (10 minutes).
/// - SINGLE / OLDER REPORT (amber-yellow ring): a live report
///   more than 10 minutes old.
/// - ESTIMATED (violet double ring): timetable-estimated
///   position, computed only between stops with VERIFIED
///   coordinates. Labelled "আনুমানিক". Shown only for trains
///   that are running now and have no live report.
///
/// Tiles need internet. When they fail to load, the map falls back to
/// an offline view (markers on a plain background) with a notice.
///
/// Refresh modes (v2.18.0): Fast (15 s), Standard (60 s), Eco
/// (5 min — Data Saver: fewer refreshes, less mobile data) and
/// Manual (refresh button only). The choice is persisted. Marker
/// animation between refreshes is local computation and costs no
/// data in any mode.
enum MapRefreshMode { fast, standard, eco, manual }

extension MapRefreshModeX on MapRefreshMode {
  /// Network refresh interval, or null for Manual.
  Duration? get interval => switch (this) {
        MapRefreshMode.fast => const Duration(seconds: 15),
        MapRefreshMode.standard => const Duration(seconds: 60),
        MapRefreshMode.eco => const Duration(minutes: 5),
        MapRefreshMode.manual => null,
      };

  String get storageKey => name;

  String get labelKey => switch (this) {
        MapRefreshMode.fast => 'refresh_mode_fast',
        MapRefreshMode.standard => 'refresh_mode_standard',
        MapRefreshMode.eco => 'refresh_mode_eco',
        MapRefreshMode.manual => 'refresh_mode_manual',
      };

  static MapRefreshMode fromStorage(String? raw) => switch (raw) {
        'fast' => MapRefreshMode.fast,
        'eco' => MapRefreshMode.eco,
        'manual' => MapRefreshMode.manual,
        _ => MapRefreshMode.standard,
      };
}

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

  /// Full-Bangladesh map layers (v2.18.0): whole rail network,
  /// bridges, level crossings, highways, junction flags. Null when
  /// the bundled asset is unavailable — toggles then stay hidden.
  MapLayers? _layers;
  List<Station> _allStations = [];
  bool _showRail = true;
  bool _showStations = true;
  bool _showBridges = true;
  bool _showCrossings = false;
  bool _showJunctions = true;
  bool _showRoads = false;
  bool _layersOpen = false;

  /// Marker legend (v2.18.0 graphics): expanded by default,
  /// collapsible to a compact colour-dot strip so the map stays
  /// readable on small screens and at large text sizes.
  bool _legendExpanded = true;

  Map<String, List<TrainStop>> _liveStops = {};
  bool _loading = true;
  bool _loadInFlight = false;
  LiveReportStore? _store;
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

  /// Travel bearing per train in degrees (0 = north, 90 = east),
  /// from the train's actual movement along the rail line. The
  /// marker arrow rotates to this bearing; the train illustration
  /// flips east/west by its eastward component.
  final Map<String, double> _bearings = {};

  /// Network refresh mode (v2.18.0), persisted in SharedPreferences.
  MapRefreshMode _refreshMode = MapRefreshMode.standard;
  static const String _refreshModeKey = 'live_map_refresh_mode';
  static const String _voiceAnnounceKey = 'voice_announce_enabled';

  /// "My position vs train" (v2.18.0): the user's own GPS marker,
  /// shown only after an explicit toggle + permission grant.
  bool _showMyLocation = false;
  bool _locating = false;
  LatLng? _myPosition;
  double? _myAccuracyM;

  /// Voice station announcements (AI voice, default off).
  bool _voiceOn = false;
  final FlutterTts _tts = FlutterTts();
  bool _ttsReady = false;
  String? _lastAnnouncedKey;

  /// GPS-verified delay observations for punctuality stats.
  final punct.PunctualityService _punctuality = punct.PunctualityService();

  /// Sharing session (for the ongoing journey notification).
  PassengerGpsService? _gpsSession;
  bool _autoStopBannerDismissed = false;
  String? _lastJourneyNotifBody;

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
    // RTDB passenger-GPS merges land in the store between the
    // 60-second API refreshes; reload so a fresh GPS dot (or an
    // expiry fallback) shows without waiting for the timer.
    try {
      _store = context.read<LiveReportStore>();
    } on ProviderNotFoundException {
      _store = null;
    }
    _store?.addListener(_onStoreChanged);
    try {
      _gpsSession = context.read<PassengerGpsService>();
    } on ProviderNotFoundException {
      _gpsSession = null;
    }
    _gpsSession?.addListener(_onGpsSessionChanged);
    unawaited(_punctuality.load());
    unawaited(_loadPreferences());
    _load();
    _restartRefreshTimer();
    // One-second movement tick: live markers glide between reports
    // and estimated markers follow the timetable clock, so trains
    // move continuously with their location. Local computation
    // only — no network, so it runs in every refresh mode.
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  /// Loads persisted refresh mode + voice-announcement preference.
  Future<void> _loadPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _refreshMode =
            MapRefreshModeX.fromStorage(prefs.getString(_refreshModeKey));
        _voiceOn = prefs.getBool(_voiceAnnounceKey) ?? false;
      });
      _restartRefreshTimer();
    } catch (_) {
      // Preferences unavailable: defaults (Standard, voice off) stand.
    }
  }

  /// (Re)starts the network refresh timer for the current mode.
  /// Manual mode has no timer — only the refresh button loads.
  void _restartRefreshTimer() {
    _refreshTimer?.cancel();
    final interval = _refreshMode.interval;
    if (interval == null) return;
    _refreshTimer = Timer.periodic(interval, (_) => _load());
  }

  Future<void> _setRefreshMode(MapRefreshMode mode) async {
    setState(() => _refreshMode = mode);
    _restartRefreshTimer();
    // A mode change takes effect immediately with fresh data
    // (Manual included: the tap itself is the manual refresh).
    _load();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_refreshModeKey, mode.storageKey);
    } catch (_) {}
  }

  Future<void> _setVoiceOn(bool on) async {
    setState(() => _voiceOn = on);
    if (!on) {
      _lastAnnouncedKey = null;
      try {
        await _tts.stop();
      } catch (_) {}
    } else {
      // Announce the currently selected train's next station once.
      _lastAnnouncedKey = null;
      _maybeAnnounceNextStation();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_voiceAnnounceKey, on);
    } catch (_) {}
  }

  void _onStoreChanged() {
    if (mounted) _load();
  }

  void _onGpsSessionChanged() {
    if (!mounted) return;
    setState(() {});
    if (_gpsSession?.isSharing ?? false) {
      _autoStopBannerDismissed = false;
      _updateJourneyNotification();
    } else {
      _cancelJourneyNotification();
    }
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    _gpsSession?.removeListener(_onGpsSessionChanged);
    _refreshTimer?.cancel();
    _tickTimer?.cancel();
    unawaited(_stopTts());
    _cancelJourneyNotification();
    _mapController.dispose();
    super.dispose();
  }

  /// Advances every marker to where its train is right now.
  void _tick() {
    if (!mounted) return;
    final now = DateTime.now();
    // A GPS report that expires between refreshes must not leave a
    // stale dot: drop it now and reload so the train falls back
    // to its timetable estimate.
    if (_reports.any((r) => !r.isActiveAt(now))) {
      _reports = _reports.where((r) => r.isActiveAt(now)).toList();
      if (_selectedLive != null && !_selectedLive!.isActiveAt(now)) {
        _selectedLive = null;
      }
      _load();
    }
    final next = <String, LatLng>{};
    const distance = Distance();

    // Live reports: glide from the previous report position to the
    // latest one across the refresh interval. Manual mode snaps
    // straight to the report (no interval to glide across).
    final elapsed = now.difference(_liveAnimStart).inMilliseconds;
    final span =
        (_refreshMode.interval ?? AppConfig.liveRefreshInterval).inMilliseconds;
    final rawT = _refreshMode == MapRefreshMode.manual
        ? 1.0
        : span <= 0
            ? 1.0
            : (elapsed / span).clamp(0.0, 1.0);
    // Smoothstep easing (v2.18.0 graphics): the glide eases in
    // and out at report boundaries so markers never visibly
    // jump or stop dead. Display-only — report positions and
    // refresh timing are untouched.
    final t = rawT * rawT * (3 - 2 * rawT);
    for (final entry in _liveTo.entries) {
      final from = _liveFrom[entry.key] ?? entry.value;
      final to = entry.value;
      next[entry.key] = LatLng(
        from.latitude + (to.latitude - from.latitude) * t,
        from.longitude + (to.longitude - from.longitude) * t,
      );
      // True bearing from the report-to-report movement; tiny
      // jitter keeps the previous bearing.
      if (distance.as(LengthUnit.Meter, from, to) > 30) {
        _bearings[entry.key] = punct.bearingDegrees(from, to);
      } else {
        _bearings[entry.key] ??= _bearingTowardDestination(entry.key, to);
      }
    }

    // Estimated trains: the estimate is a continuous function of
    // the timetable clock, so recomputing it each second makes the
    // train travel along its route in real time. The bearing comes
    // from where the estimate will be 45 seconds from now — the
    // real direction along the rail line, curves included.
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
      final ahead = estimateTrainPosition(
        stops: est.stops,
        journeyDate: est.journeyDate,
        now: now.add(const Duration(seconds: 45)),
        geometry: _geometry,
      );
      if (ahead != null && distance.as(LengthUnit.Meter, position, ahead) > 5) {
        _bearings[slug] = punct.bearingDegrees(position, ahead);
      }
      next[slug] = position;
    }

    setState(() => _displayPositions = next);
    _maybeAnnounceNextStation();
  }

  /// Fallback bearing for a live train that has not moved between
  /// reports yet: toward its destination station (last stop with
  /// verified coordinates). 90° (east) when nothing is known.
  double _bearingTowardDestination(String slug, LatLng from) {
    final stops = _liveStops[slug];
    if (stops != null) {
      for (var i = stops.length - 1; i >= 0; i--) {
        final station = stops[i].station;
        if (station.hasCoordinates) {
          final target = LatLng(station.lat!, station.lng!);
          if (const Distance().as(LengthUnit.Meter, from, target) > 30) {
            return punct.bearingDegrees(from, target);
          }
          break;
        }
      }
    }
    return 90;
  }

  void _load() {
    if (_loadInFlight || !mounted) return;
    _loadInFlight = true;
    unawaited(_loadInner().whenComplete(() => _loadInFlight = false));
  }

  Future<void> _loadInner() async {
    final api = context.read<ApiService>();
    final local = context.read<LocalDataService>();
    final strings = context.read<AppState>().strings;
    List<LiveReport> reports = _reports;
    String? error;
    try {
      reports = await api.getAllLive();
    } on ApiException catch (e) {
      // Live data is unavailable, but estimated positions from the
      // bundled timetable still work — keep those.
      error = localizedApiError(strings, e);
    }
    List<RunningTrain> running = [];
    try {
      running = await local.trainsRunningNow();
      _geometry = local.trackGeometry;
      _layers = local.mapLayers;
      if (_allStations.isEmpty) {
        _allStations = await local.searchStations();
      }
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
        report.train.slug: LatLng(report.position.lat, report.position.lng),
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
    unawaited(_recordPunctuality(reports, liveStops));
    if (_showMyLocation) unawaited(_refreshMyPosition());
    _updateJourneyNotification();
  }

  /// Records GPS-verified delay observations (v2.18.0) for every
  /// live train whose GPS position validates against its route.
  /// One observation per train per day — the store dedupes.
  Future<void> _recordPunctuality(
    List<LiveReport> reports,
    Map<String, List<TrainStop>> liveStops,
  ) async {
    final now = DateTime.now();
    for (final report in reports) {
      final stops = liveStops[report.train.slug];
      if (stops == null || stops.isEmpty) continue;
      final selected = _progressFor(stops, report.position);
      if (selected == null) continue;
      final routeKm = punct.routeKmForPosition(
        stops: stops,
        lat: report.position.lat,
        lng: report.position.lng,
        geometry: _geometry,
      );
      final delay = delayMinutesFromGps(
        stops: stops,
        journeyDate: selected.journeyDate,
        gpsRouteKm: routeKm,
        now: now,
      );
      if (delay == null) continue;
      await _punctuality.record(
        trainSlug: report.train.slug,
        delayMinutes: delay,
        at: now,
      );
    }
  }

  /// Journey progress for a live train: overnight journeys may
  /// have started yesterday, so both dates are tried and the
  /// en-route one wins.
  ({JourneyProgress progress, DateTime journeyDate})? _progressFor(
    List<TrainStop> stops,
    LivePosition live,
  ) {
    if (stops.isEmpty) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    ({JourneyProgress progress, DateTime journeyDate})? todayResult;
    for (final base in <DateTime>[
      today.subtract(const Duration(days: 1)),
      today,
    ]) {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: base,
        now: now,
        live: live,
      );
      if (!progress.isNotStarted && !progress.isFinished) {
        return (progress: progress, journeyDate: base);
      }
      if (base == today) {
        todayResult = (progress: progress, journeyDate: base);
      }
    }
    return todayResult;
  }

  /// Effective delay + ETA evidence for the selected train:
  /// GPS route-km delay wins, then the live speed-based delay;
  /// null delay means "জানা যায়নি" — never invented.
  ({
    int? delay,
    bool gpsValidated,
    bool hasGps,
    double? gpsRouteKm,
    int uncertainty,
  }) _delayEvidence(
      List<TrainStop> stops, JourneyProgress progress, DateTime journeyDate) {
    final live = _selectedLive;
    final hasGps = live != null;
    double? routeKm;
    int? gpsDelay;
    if (live != null) {
      routeKm = punct.routeKmForPosition(
        stops: stops,
        lat: live.position.lat,
        lng: live.position.lng,
        geometry: _geometry,
      );
      gpsDelay = delayMinutesFromGps(
        stops: stops,
        journeyDate: journeyDate,
        gpsRouteKm: routeKm,
        now: DateTime.now(),
      );
    }
    final validated = routeKm != null;
    return (
      delay: gpsDelay ?? progress.delayMinutes,
      gpsValidated: validated,
      hasGps: hasGps,
      gpsRouteKm: routeKm,
      // Route-validated GPS earns a single ETA time; anything
      // else shows the contract uncertainty as a range.
      uncertainty: validated
          ? 0
          : etaUncertaintyMinutes(
              gpsValidated: validated,
              hasGps: hasGps,
            ),
    );
  }

  /// ETA text for [eta] with its evidence label: a single time
  /// when GPS-validated, a "from–to" range otherwise.
  String _etaText(
    AppStrings strings,
    DateTime eta,
    int uncertainty,
    bool gpsValidated,
  ) {
    final appState = context.read<AppState>();
    final range = punct.etaRange(eta, uncertainty);
    final basis = strings.get(
      gpsValidated ? 'eta_live_basis' : 'eta_timetable_basis',
    );
    if (!range.isRange) {
      return '${appState.formatTimeOfDay(eta)} · $basis';
    }
    final between = strings.get('eta_between', {
      'from': appState.formatTimeOfDay(range.from),
      'to': appState.formatTimeOfDay(range.to),
    });
    return '$between · $basis';
  }

  /// Delay line text: approximate when GPS-derived, "জানা যায়নি"
  /// when no live data can compute it.
  String _delayText(AppStrings strings, int? delay) {
    if (delay == null) {
      return '${strings.get('delay')}: ${strings.get('unknown_data')}';
    }
    final fmtNum = context.read<AppState>().formatNumber;
    if (delay == 0) {
      return '${strings.get('delay')}: ${strings.get('on_time')}';
    }
    if (delay > 0) {
      return strings.get('approx_delay_minutes', {'n': fmtNum(delay)});
    }
    return '${strings.get('delay')}: '
        '${strings.get('minutes_early', {'n': fmtNum(-delay)})}';
  }

  // ---- My position vs train (v2.18.0) ---------------------------------

  Future<void> _toggleMyLocation() async {
    if (_showMyLocation) {
      setState(() => _showMyLocation = false);
      return;
    }
    LocationService? location;
    try {
      location = context.read<LocationService>();
    } on ProviderNotFoundException {
      location = null;
    }
    if (location == null) {
      _showSnack('location_unavailable');
      return;
    }
    setState(() => _locating = true);
    final granted = await location.requestPermission();
    if (!mounted) return;
    if (!granted) {
      // Permission denied: the map keeps working, no marker.
      setState(() => _locating = false);
      _showSnack('location_permission_denied');
      return;
    }
    final position = await location.currentPosition();
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (position != null) {
        _myPosition = LatLng(position.latitude, position.longitude);
        _myAccuracyM = position.accuracy;
        _showMyLocation = true;
      }
    });
    if (position == null) {
      _showSnack('location_unavailable');
    } else {
      _mapController.move(
        _myPosition!,
        math.max(_mapZoom, 10),
      );
    }
  }

  Future<void> _refreshMyPosition() async {
    LocationService? location;
    try {
      location = context.read<LocationService>();
    } on ProviderNotFoundException {
      return;
    }
    final position = await location.currentPosition();
    if (!mounted || position == null || !_showMyLocation) return;
    setState(() {
      _myPosition = LatLng(position.latitude, position.longitude);
      _myAccuracyM = position.accuracy;
    });
  }

  void _showSnack(String key) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.read<AppState>().strings.get(key))),
    );
  }

  // ---- Voice announcements + journey notification ----------------------

  Future<void> _stopTts() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  Future<void> _ensureTts() async {
    if (_ttsReady) return;
    try {
      await _tts.setLanguage('bn-BD');
      await _tts.setSpeechRate(0.45);
      await _tts.setPitch(0.9);
      _ttsReady = true;
    } catch (_) {
      _ttsReady = false;
    }
  }

  /// Speaks the selected train's next station once per station
  /// change (AI voice, Bangla). No-op while the toggle is off.
  void _maybeAnnounceNextStation() {
    if (!_voiceOn || !mounted) return;
    final live = _selectedLive;
    final est = _selectedEstimated;
    if (live == null && est == null) return;
    final stops =
        est?.stops ?? _liveStops[live!.train.slug] ?? const <TrainStop>[];
    final selected = _selectedProgress(stops);
    if (selected == null) return;
    final progress = selected.progress;
    final nextIndex = progress.nextStopIndex;
    final nextStop = progress.nextStop;
    if (nextIndex == null || nextStop == null) return;
    final slug = (live?.train ?? est!.train).slug;
    final key = '$slug:$nextIndex';
    if (key == _lastAnnouncedKey) return;
    _lastAnnouncedKey = key;
    final name = nextStop.station.nameBn.isNotEmpty
        ? nextStop.station.nameBn
        : nextStop.station.nameEn;
    final km = distanceToNextKm(
      stops,
      progress.lastPassedIndex,
      nextIndex,
    );
    final fmtNum = context.read<AppState>().formatNumber;
    final text = km == null
        ? 'পরের স্টেশন $name।'
        : 'পরের স্টেশন $name। আনুমানিক ${fmtNum(km.round())} কিলোমিটার দূরে।';
    unawaited(() async {
      await _ensureTts();
      if (!_ttsReady || !mounted || !_voiceOn) return;
      try {
        await _tts.speak(text);
      } catch (_) {}
    }());
  }

  /// Ongoing notification-bar status while this device is sharing
  /// a journey (next station + ETA). Silent no-op without
  /// notification permission (handled in the push service).
  void _updateJourneyNotification() {
    final session = _gpsSession;
    final train = session?.train;
    if (session == null || !session.isSharing || train == null) return;
    final strings = context.read<AppState>().strings;
    final lang = context.read<AppState>().language;
    final stops = _liveStops[train.slug] ?? const <TrainStop>[];
    final report = _store?.reportFor(train.slug);
    String body;
    if (stops.isEmpty || report == null) {
      body = strings.get('sharing_session_active');
    } else {
      final selected = _progressFor(stops, report.position);
      final nextStop = selected?.progress.nextStop;
      if (selected == null || nextStop == null) {
        body = strings.get('sharing_session_active');
      } else {
        final eta = nextStopEta(
          stops: stops,
          journeyDate: selected.journeyDate,
          progress: selected.progress,
        );
        final routeKm = punct.routeKmForPosition(
          stops: stops,
          lat: report.position.lat,
          lng: report.position.lng,
          geometry: _geometry,
        );
        final etaText = eta == null
            ? strings.get('unknown_data')
            : _etaText(
                strings,
                eta,
                routeKm != null
                    ? 0
                    : etaUncertaintyMinutes(
                        gpsValidated: false,
                        hasGps: true,
                      ),
                routeKm != null,
              );
        body = strings.get('journey_notif_body', {
          'station': nextStop.station.nameFor(lang),
          'eta': etaText,
        });
      }
    }
    if (body == _lastJourneyNotifBody) return;
    _lastJourneyNotifBody = body;
    PushNotificationService? push;
    try {
      push = context.read<PushNotificationService>();
    } on ProviderNotFoundException {
      return;
    }
    unawaited(push.showJourneyStatus(
      title: strings.get('journey_notif_title', {
        'train': '${train.nameFor(lang)} (${train.trainNumber})',
      }),
      body: body,
      trainSlug: train.slug,
    ));
  }

  void _cancelJourneyNotification() {
    _lastJourneyNotifBody = null;
    try {
      unawaited(
        context.read<PushNotificationService>().cancelJourneyStatus(),
      );
    } on ProviderNotFoundException {
      // No push service in this tree (tests): nothing to cancel.
    }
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
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0.2126,
    0.7152,
    0.0722,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];

  /// Position-source colour tiers (v2.18.0 graphics): the ring
  /// colour always means the same thing on every tile style —
  /// green = verified passenger GPS, amber-yellow = a single /
  /// older report, violet = timetable estimate.
  static const Color _tierLive = Color(0xFF0E9F6E);
  static const Color _tierSingle = Color(0xFFF2B705);
  static const Color _tierEstimated = Color(0xFF7C3AED);

  /// Zoom-scaled rail core width: slim at country zoom so the
  /// network stays readable, bold when zoomed in on a route.
  double get _railCoreWidth {
    final t = ((_mapZoom - 6) / 6).clamp(0.0, 1.0);
    return 2.4 + 1.8 * t;
  }

  Marker _trainMarker({
    required LatLng point,
    required String label,
    required Color color,
    required bool estimated,
    required double bearingDeg,
    required VoidCallback onTap,
    bool stale = false,
    bool animatePulse = true,
  }) {
    // Premium marker (v2.18.0 graphics): a round badge holding
    // the train illustration, ringed by its position-source
    // tier colour, a direction arrow orbiting the badge at the
    // train's true bearing, and a gradient name pill above.
    // Verified GPS trains carry a soft pulse; estimates get a
    // double violet ring so they can never read as live.
    // Motion stays light (one short scale-in, one rotating
    // arrow) so Android and iOS both stay smooth; the pulse is
    // switched off when many trains share the map.
    final scale = (_mapZoom / 10).clamp(0.8, 1.3);
    final textScale =
        MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.8);
    final tier = estimated
        ? _tierEstimated
        : stale
            ? _tierSingle
            : _tierLive;
    final onTier = stale && !estimated ? AppColors.green900 : Colors.white;
    final tierGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: estimated
          ? const [Color(0xFFA78BFA), Color(0xFF7C3AED)]
          : stale
              ? const [Color(0xFFFDE68A), Color(0xFFF59E0B)]
              : const [Color(0xFF34D399), Color(0xFF059669)],
    );
    final verifiedGps = !estimated && !stale;
    final bearingRad = bearingDeg * math.pi / 180;
    final facingEast = math.sin(bearingRad) >= 0;
    final badgeSize = 46.0 * scale;
    final trainImage = Image.asset(
      facingEast
          ? 'assets/images/train_marker.png'
          : 'assets/images/train_marker_left.png',
      width: badgeSize * 0.74,
      height: badgeSize * 0.34,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) => Icon(
        Icons.train,
        color: tier,
        size: badgeSize * 0.52,
      ),
    );

    Widget directionArrow(double angle) {
      return Transform.rotate(
        angle: angle,
        child: Transform.translate(
          offset: Offset(0, -(badgeSize / 2 + 6)),
          child: Container(
            width: 17 * scale,
            height: 17 * scale,
            decoration: BoxDecoration(
              gradient: tierGradient,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.6),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Icon(
              Icons.arrow_drop_up,
              size: 14 * scale,
              color: onTier,
            ),
          ),
        ),
      );
    }

    return Marker(
      point: point,
      width: 216 * scale,
      // Extra height at large text sizes so the name pill never
      // clips; the pill itself ellipsises instead of overflowing.
      height: 126 * scale + (textScale - 1) * 22,
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onTap: onTap,
        child: RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0.92, end: 1),
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            builder: (context, grow, child) =>
                Transform.scale(scale: grow, child: child),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              // Anchor the badge to the marker's bottom edge so
              // the pointer tip sits on the train's position.
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Container(
                  constraints: BoxConstraints(maxWidth: 204 * scale),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: tierGradient,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.white, width: 1.8),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 5,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: bearingRad),
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        builder: (context, angle, _) => Transform.rotate(
                          angle: angle,
                          child: Icon(
                            Icons.navigation,
                            color: onTier,
                            size: 13 * scale,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: onTier,
                            fontSize: 12 * scale,
                            fontWeight: FontWeight.w800,
                            height: 1.15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Gap holds the orbiting direction arrow so it
                // never covers the name pill above it.
                SizedBox(height: 14 * scale),
                Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    // Positioned (not in flow) so the wide pulse
                    // ring never inflates the marker's layout.
                    if (verifiedGps)
                      Positioned(
                        left: -badgeSize * 0.3,
                        top: -badgeSize * 0.3,
                        width: badgeSize * 1.6,
                        height: badgeSize * 1.6,
                        child: _PulseRing(
                          color: tier,
                          size: badgeSize * 1.6,
                          animate: animatePulse,
                        ),
                      ),
                    if (estimated)
                      Container(
                        width: badgeSize + 9,
                        height: badgeSize + 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tier.withValues(alpha: 0.4),
                            width: 1.6,
                          ),
                        ),
                      ),
                    Container(
                      width: badgeSize,
                      height: badgeSize,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        gradient: tierGradient,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 5,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Container(
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: estimated
                            ? ColorFiltered(
                                colorFilter:
                                    const ColorFilter.matrix(_greyMatrix),
                                child: trainImage,
                              )
                            : trainImage,
                      ),
                    ),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: bearingRad),
                      duration: const Duration(milliseconds: 500),
                      curve: Curves.easeOutCubic,
                      builder: (context, angle, _) => directionArrow(angle),
                    ),
                  ],
                ),
                Icon(
                  Icons.arrow_drop_down,
                  size: 15 * scale,
                  color: tier,
                ),
              ],
            ),
          ),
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
      // Layered premium rail line (v2.18.0 graphics): a soft
      // emerald glow under a gold casing and a deep-green core,
      // all widening gently with zoom so the route stays the
      // brightest thing on every tile style.
      final core = _railCoreWidth;
      final glowT = ((_mapZoom - 6) / 6).clamp(0.0, 1.0);
      lines.add(Polyline(
        points: pts,
        color: const Color(0xFF34D399).withValues(alpha: 0.16 + 0.08 * glowT),
        strokeWidth: core * 3.4,
      ));
      lines.add(Polyline(
        points: pts,
        color: AppColors.gold500.withValues(alpha: 0.9),
        strokeWidth: core + 2.2,
      ));
      lines.add(Polyline(
        points: pts,
        color: AppColors.green700,
        strokeWidth: core,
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
          color: AppColors.gold400,
          strokeWidth: core + 1.4,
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
            color: Colors.grey.withValues(alpha: 0.45),
            strokeWidth: core,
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

  /// Whole-network rail lines (v2.18.0): every operational line in
  /// Bangladesh, drawn under the running-train routes so the full
  /// network is visible even where no train runs right now.
  /// Kept deliberately quiet (v2.18.0 graphics) so the bright
  /// running routes always win the eye.
  List<Polyline> _networkPolylines() {
    final layers = _layers;
    if (layers == null || !_showRail) return const [];
    final t = ((_mapZoom - 6) / 6).clamp(0.0, 1.0);
    return [
      for (final line in layers.railLines)
        Polyline(
          points: line.points,
          color: line.usage == 'main'
              ? const Color(0xFF2F5D46).withValues(alpha: 0.55)
              : const Color(0xFF6B8F71).withValues(alpha: 0.45),
          strokeWidth: line.usage == 'main' ? 1.4 + 0.6 * t : 1.1 + 0.4 * t,
        ),
    ];
  }

  /// National highways for context (v2.18.0): warm-grey and
  /// thin (v2.18.0 graphics) so roads orient the eye without
  /// competing with the rail lines above them.
  List<Polyline> _roadPolylines() {
    final layers = _layers;
    if (layers == null || !_showRoads) return const [];
    final t = ((_mapZoom - 6) / 6).clamp(0.0, 1.0);
    return [
      for (final road in layers.roads)
        Polyline(
          points: road.points,
          color: const Color(0xFFB8A88F).withValues(alpha: 0.38),
          strokeWidth:
              road.roadClass == 'motorway' ? 1.3 + 0.5 * t : 0.9 + 0.3 * t,
        ),
    ];
  }

  /// Bridge markers (v2.18.0): sky-blue deck badges for river
  /// bridges (v2.18.0 graphics) — major bridges get a gold
  /// outer ring; tap opens details.
  List<Marker> _bridgeMarkers(AppStrings strings, String lang) {
    final layers = _layers;
    if (layers == null || !_showBridges) return const [];
    return [
      for (final b in layers.bridges)
        if (b.major || _mapZoom >= 9)
          Marker(
            point: b.point,
            width: b.major ? 34 : 24,
            height: b.major ? 26 : 20,
            child: GestureDetector(
              onTap: () => _showBridgeSheet(b, strings, lang),
              child: Container(
                padding: EdgeInsets.all(b.major ? 2 : 0),
                decoration: BoxDecoration(
                  color: b.major ? AppColors.gold400 : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: b.major
                      ? const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
                    ),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: Colors.white, width: 1.6),
                  ),
                  child: Icon(
                    Icons.waves,
                    size: b.major ? 15 : 11,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
    ];
  }

  void _showBridgeSheet(BridgeFeature b, AppStrings strings, String lang) {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              b.nameFor(lang),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            if ((lang == 'bn' ? b.riverBn : b.riverEn) != null)
              Text(
                  '${strings.get('river')}: ${lang == 'bn' ? b.riverBn : b.riverEn}'),
            if (b.lengthM != null)
              Text(
                  '${strings.get('length')}: ${b.lengthM!.toStringAsFixed(0)} m'),
            if (b.openedYear != null)
              Text('${strings.get('opened_year')}: ${b.openedYear}'),
            if (b.confidence.contains('যাচাই বাকি'))
              Text(strings.get('unverified'),
                  style: const TextStyle(color: Colors.orange)),
          ],
        ),
      ),
    );
  }

  /// Level-crossing markers (v2.18.0), shown when zoomed in so
  /// the country view stays readable: small amber warning
  /// badges (v2.18.0 graphics), distinct from the blue bridges.
  List<Marker> _crossingMarkers() {
    final layers = _layers;
    if (layers == null || !_showCrossings || _mapZoom < 11) return const [];
    return [
      for (final c in layers.crossings)
        Marker(
          point: c.point,
          width: 19,
          height: 19,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFD97706), width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 3,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: const Icon(
              Icons.warning_amber_rounded,
              size: 11,
              color: Color(0xFFB45309),
            ),
          ),
        ),
    ];
  }

  /// Junction stations (v2.18.0): gold diamond markers with
  /// names (v2.18.0 graphics) — the network's interchange
  /// points, from the verified dataset. Names appear only
  /// from zoom 9 so the country view stays uncluttered.
  List<Marker> _junctionMarkers(String lang) {
    final layers = _layers;
    if (layers == null || !_showJunctions || _mapZoom < 7.5) return const [];
    final showLabel = _mapZoom >= 9;
    final out = <Marker>[];
    for (final s in _allStations) {
      if (!s.hasCoordinates) continue;
      final meta = layers.stationMeta[s.id];
      if (meta == null || !meta.junction) continue;
      final diamond = Transform.rotate(
        angle: math.pi / 4,
        child: Container(
          width: 13,
          height: 13,
          decoration: BoxDecoration(
            gradient: AppColors.goldGradient,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: Colors.white, width: 1.8),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Center(
            child: Container(
              width: 4,
              height: 4,
              decoration: const BoxDecoration(
                color: AppColors.green900,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      );
      out.add(Marker(
        point: LatLng(s.lat!, s.lng!),
        width: showLabel ? 124 : 22,
        // Room for the label at large system text sizes.
        height: showLabel ? 48 : 22,
        alignment: Alignment.bottomCenter,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openStationBoard(s.slug),
          child: showLabel
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      constraints: const BoxConstraints(maxWidth: 118),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.green900.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.gold400, width: 1),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black26,
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Text(
                        s.nameFor(lang),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.gold100,
                          height: 1.15,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    diamond,
                  ],
                )
              : Center(child: diamond),
        ),
      ));
    }
    return out;
  }

  /// Station view (v2.18.0): tapping any station marker opens
  /// that station's board (today's trains).
  void _openStationBoard(String slug) {
    Navigator.pushNamed(context, '/station-board', arguments: slug);
  }

  /// Station dots + names along the drawn lines (v2.7.0):
  /// small white dots with a green core (v2.18.0 graphics);
  /// names appear only from zoom 10.5 so busy areas stay
  /// readable at country and district zooms.
  List<Marker> _stationDotMarkers(String lang) {
    final out = <Marker>[];
    final seen = <String>{};
    final showLabel = _mapZoom >= 10.5;
    void addStops(List<TrainStop> stops) {
      for (final s in stops) {
        if (!s.station.hasCoordinates) continue;
        if (!seen.add(s.station.slug)) continue;
        final point = LatLng(s.station.lat!, s.station.lng!);
        final dot = Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.green700, width: 2),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 2,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Center(
            child: Container(
              width: 3,
              height: 3,
              decoration: const BoxDecoration(
                color: AppColors.green700,
                shape: BoxShape.circle,
              ),
            ),
          ),
        );
        out.add(Marker(
          point: point,
          width: showLabel ? 114 : 15,
          // Room for the label at large system text sizes.
          height: showLabel ? 40 : 15,
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openStationBoard(s.station.slug),
            child: showLabel
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        constraints: const BoxConstraints(maxWidth: 108),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.95),
                          borderRadius: BorderRadius.circular(8),
                          border:
                              Border.all(color: AppColors.green300, width: 1),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black26,
                              blurRadius: 3,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Text(
                          s.station.nameFor(lang),
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.green900,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      dot,
                    ],
                  )
                : Center(child: dot),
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

  /// Premium pill chip (v2.18.0 graphics) for layer toggles
  /// and refresh modes: gold gradient when selected, quiet
  /// surface otherwise. The label ellipsises inside a capped
  /// width so large system text sizes wrap the row instead of
  /// overflowing it.
  Widget _premiumChip({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool onMap = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected
        ? AppColors.green900
        : onMap
            ? Colors.white
            : scheme.onSurface;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Ink(
          decoration: BoxDecoration(
            gradient: selected ? AppColors.goldGradient : null,
            color: selected
                ? null
                : onMap
                    ? AppColors.green900.withValues(alpha: 0.82)
                    : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? AppColors.gold600
                  : onMap
                      ? Colors.white.withValues(alpha: 0.35)
                      : scheme.outlineVariant,
              width: 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 230),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: fg,
                        height: 1.15,
                      ),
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

  /// Uniform premium round map button (v2.18.0 graphics):
  /// 46dp circle, hairline border, one soft shadow — the same
  /// shape for layers, my-location and refresh on both
  /// Android and iOS.
  Widget _mapRoundButton({
    required IconData icon,
    required VoidCallback? onPressed,
    String? tooltip,
    bool active = false,
    bool busy = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final button = Material(
      color: Colors.transparent,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onPressed();
              },
        child: Ink(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: active ? AppColors.goldGradient : null,
            color: active ? null : scheme.surface.withValues(alpha: 0.96),
            shape: BoxShape.circle,
            border: Border.all(
              color: active ? AppColors.gold600 : scheme.outlineVariant,
              width: 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: busy
              ? const Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : Icon(
                  icon,
                  size: 22,
                  color: active ? AppColors.green900 : scheme.primary,
                ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }

  /// Layer toggle chips (v2.18.0 graphics): the same premium
  /// pills drive the overlay scroll row and the layers panel,
  /// so both surfaces always agree.
  List<Widget> _layerChips(AppStrings strings, {bool onMap = false}) {
    return [
      _premiumChip(
        icon: Icons.train,
        label: strings.get('layer_rail_lines'),
        selected: _showRail,
        onMap: onMap,
        onTap: () => setState(() => _showRail = !_showRail),
      ),
      _premiumChip(
        icon: Icons.location_on,
        label: strings.get('layer_stations'),
        selected: _showStations,
        onMap: onMap,
        onTap: () => setState(() => _showStations = !_showStations),
      ),
      _premiumChip(
        icon: Icons.waves,
        label: strings.get('layer_bridges'),
        selected: _showBridges,
        onMap: onMap,
        onTap: () => setState(() => _showBridges = !_showBridges),
      ),
      _premiumChip(
        icon: Icons.warning_amber_rounded,
        label: strings.get('layer_crossings'),
        selected: _showCrossings,
        onMap: onMap,
        onTap: () => setState(() => _showCrossings = !_showCrossings),
      ),
      _premiumChip(
        icon: Icons.hub,
        label: strings.get('layer_junctions'),
        selected: _showJunctions,
        onMap: onMap,
        onTap: () => setState(() => _showJunctions = !_showJunctions),
      ),
      _premiumChip(
        icon: Icons.alt_route,
        label: strings.get('layer_roads'),
        selected: _showRoads,
        onMap: onMap,
        onTap: () => setState(() => _showRoads = !_showRoads),
      ),
    ];
  }

  /// One legend row (v2.18.0 graphics): a swatch that mirrors
  /// the real marker (dot, line, diamond or warning badge)
  /// beside its meaning. Text wraps to two lines at large
  /// system text sizes instead of overflowing the card.
  Widget _legendRow(
    Color color,
    String label, {
    bool line = false,
    bool diamond = false,
    IconData? icon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    Widget swatch;
    if (line) {
      swatch = Container(
        width: 20,
        height: 5,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: AppColors.gold500, width: 1),
        ),
      );
    } else if (diamond) {
      swatch = Transform.rotate(
        angle: math.pi / 4,
        child: Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            gradient: AppColors.goldGradient,
            borderRadius: BorderRadius.circular(2.5),
            border: Border.all(color: Colors.white, width: 1.2),
          ),
        ),
      );
    } else {
      swatch = Container(
        width: 15,
        height: 15,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
          boxShadow: const [
            BoxShadow(
                color: Colors.black26, blurRadius: 2, offset: Offset(0, 1)),
          ],
        ),
        child: icon == null ? null : Icon(icon, size: 9, color: Colors.white),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 22, child: Center(child: swatch)),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
                height: 1.2,
              ),
            ),
          ),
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
    // Pulse rings are the only repeating animation on the map;
    // past a dozen trains they pause (static ring instead) so
    // mid-range phones keep a smooth frame rate.
    final animatePulse = _reports.length + _estimated.length <= 14;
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
              '${report.train.trainNumber} ${report.train.nameFor(lang)} • ${strings.get('passenger_gps')}',
          color: stale ? _tierSingle : _tierLive,
          estimated: false,
          stale: stale,
          animatePulse: animatePulse,
          bearingDeg: _bearings[report.train.slug] ?? 90,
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
          color: _tierEstimated,
          estimated: true,
          animatePulse: animatePulse,
          bearingDeg: _bearings[est.train.slug] ?? 90,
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

  /// Cluster marker (v2.6.0) for low zooms: a premium
  /// gradient count badge (v2.18.0 graphics) — green-gold
  /// ring, train glyph and a bold count — that zooms in when
  /// tapped. The badge grows slightly with the count.
  Marker _clusterMarker(LatLng point, int count, List<LatLng> members) {
    final size = 54.0 + (count.clamp(2, 24) - 2) * 0.7;
    return Marker(
      point: point,
      width: size + 10,
      height: size + 10,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          _mapController.fitCamera(
            CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(members),
              padding: const EdgeInsets.all(60),
            ),
          );
        },
        child: RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0.85, end: 1),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            builder: (context, grow, child) =>
                Transform.scale(scale: grow, child: child),
            child: Container(
              width: size,
              height: size,
              padding: const EdgeInsets.all(2.5),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 6,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Container(
                decoration: const BoxDecoration(
                  gradient: AppColors.heroGradient,
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(
                    BorderSide(color: AppColors.gold400, width: 1.8),
                  ),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.train,
                        size: 13,
                        color: AppColors.gold300,
                      ),
                      Text(
                        '$count',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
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
    final hasSelection = _selectedLive != null || _selectedEstimated != null;
    // This device's own active share (amber "you are here" marker).
    final myReport = _store?.myActiveReport;
    // Safe-area + dynamic-type inputs for the map overlays
    // (v2.18.0 graphics): bottom overlays clear the iOS home
    // indicator / Android gesture bar, and the segmented
    // control drops its icons before labels can overflow.
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final scheme = Theme.of(context).colorScheme;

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
              // Full-Bangladesh layers (v2.18.0): highways under
              // everything, then the whole rail network, then the
              // running trains' bold routes on top.
              if (_layers != null && _showRoads)
                PolylineLayer(polylines: _roadPolylines()),
              if (_layers != null && _showRail)
                PolylineLayer(polylines: _networkPolylines()),
              // Rail lines (v2.7.0): every running train's route
              // drawn bold — white casing + deep-green core so
              // the line is unmistakable on any tile style;
              // bridge segments in gold; travelled part dimmed.
              PolylineLayer(polylines: _railPolylines()),
              if (_routePoints.length > 1)
                PolylineLayer(
                  polylines: [
                    // Selected route (v2.18.0 graphics): soft
                    // glow + white casing + coloured core, sized
                    // with the same zoom curve as the rail lines.
                    Polyline(
                      points: _routePoints,
                      color: appState.trainColor.withValues(alpha: 0.22),
                      strokeWidth: _railCoreWidth * 2.8,
                    ),
                    Polyline(
                      points: _routePoints,
                      color: Colors.white.withValues(alpha: 0.85),
                      strokeWidth: _railCoreWidth + 2,
                    ),
                    Polyline(
                      points: _routePoints,
                      color: appState.trainColor,
                      strokeWidth: _railCoreWidth,
                    ),
                  ],
                ),
              if (_layers != null && _showBridges)
                MarkerLayer(markers: _bridgeMarkers(strings, lang)),
              if (_layers != null && _showCrossings)
                MarkerLayer(markers: _crossingMarkers()),
              if (_mapZoom >= 8.5 && _showStations)
                MarkerLayer(markers: _stationDotMarkers(lang)),
              if (_layers != null && _showJunctions)
                MarkerLayer(markers: _junctionMarkers(lang)),
              // My position accuracy circle (v2.18.0), under the
              // markers; radius is the GPS accuracy in metres.
              if (_showMyLocation && _myPosition != null)
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: _myPosition!,
                      radius: _myAccuracyM ?? 30,
                      useRadiusInMeter: true,
                      color: const Color(0xFF1565C0).withValues(alpha: 0.15),
                      borderColor: const Color(0xFF1565C0),
                      borderStrokeWidth: 1.5,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  ..._clusteredTrainMarkers(strings, lang),
                  // My own position (v2.18.0): blue pin, distinct
                  // from the amber sharing marker below.
                  if (_showMyLocation && _myPosition != null)
                    Marker(
                      point: _myPosition!,
                      width: 120,
                      height: 64,
                      alignment: Alignment.bottomCenter,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF42A5F5), Color(0xFF1565C0)],
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Text(
                              strings.get('my_location'),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                height: 1.15,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF42A5F5), Color(0xFF1565C0)],
                              ),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.my_location,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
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
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              gradient: AppColors.goldGradient,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Text(
                              strings.get('you_are_here'),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.green900,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                height: 1.15,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              gradient: AppColors.goldGradient,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.person_pin_circle,
                              color: AppColors.green900,
                              size: 20,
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
          // GPS auto-stopped banner (v2.18.6): sharing stopped
          // itself at the destination — say so on the map until
          // the passenger dismisses it or starts sharing again.
          if ((_gpsSession?.autoStoppedAtDestination ?? false) &&
              !_autoStopBannerDismissed)
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF2E7D32)),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.check_circle,
                        size: 20, color: Color(0xFF2E7D32)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.get('gps_auto_stopped_banner'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: strings.get('close'),
                      onPressed: () =>
                          setState(() => _autoStopBannerDismissed = true),
                    ),
                  ],
                ),
              ),
            ),
          // Marker legend (v2.6.0, premium card v2.18.0
          // graphics): what each colour means, collapsible to a
          // compact dot strip. Sits above the home-indicator /
          // gesture-bar safe area, and steps aside while a
          // train detail card owns the bottom of the screen.
          if (!hasSelection)
            Positioned(
              left: 12,
              bottom: 12 + bottomInset,
              child: Container(
                constraints: BoxConstraints(
                  maxWidth: 292,
                  maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                ),
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.gold500.withValues(alpha: 0.55),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () =>
                        setState(() => _legendExpanded = !_legendExpanded),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      child: _legendExpanded
                          ? SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.palette_outlined,
                                        size: 15,
                                        color: AppColors.gold600,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          lang == 'bn'
                                              ? 'রঙের অর্থ'
                                              : 'Colour key',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.expand_less,
                                        size: 17,
                                        color: AppColors.gold600,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  _legendRow(
                                      _tierLive, strings.get('legend_live')),
                                  _legendRow(
                                      _tierSingle, strings.get('legend_stale')),
                                  _legendRow(_tierEstimated,
                                      strings.get('legend_estimated')),
                                  _legendRow(AppColors.green700,
                                      strings.get('legend_rail_line'),
                                      line: true),
                                  _legendRow(const Color(0xFF0284C7),
                                      strings.get('legend_bridge'),
                                      icon: Icons.waves),
                                  if (_layers != null && _showJunctions)
                                    _legendRow(AppColors.gold500,
                                        strings.get('legend_junction'),
                                        diamond: true),
                                  if (_layers != null && _showCrossings)
                                    _legendRow(const Color(0xFFD97706),
                                        strings.get('legend_crossing'),
                                        icon: Icons.warning_amber_rounded),
                                ],
                              ),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final c in const [
                                  _tierLive,
                                  _tierSingle,
                                  _tierEstimated,
                                ]) ...[
                                  Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: c,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: Colors.white, width: 1.5),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                const Icon(
                                  Icons.expand_more,
                                  size: 17,
                                  color: AppColors.gold600,
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),
          // Map-type switcher (v2.18.0 graphics): premium pill
          // segmented control. Icons drop out at large text
          // sizes so labels keep room and never overflow.
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.96),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: AppColors.gold500.withValues(alpha: 0.5),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: MapType.values.map((type) {
                  final selected = type == mapType;
                  final icon = switch (type) {
                    MapType.dark => Icons.dark_mode,
                    MapType.standard => Icons.map,
                    MapType.satellite => Icons.satellite_alt,
                    MapType.hybrid => Icons.layers,
                    MapType.terrain => Icons.terrain,
                  };
                  return Expanded(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          context.read<AppState>().setMapType(type);
                        },
                        borderRadius: BorderRadius.circular(999),
                        child: Ink(
                          padding: const EdgeInsets.symmetric(
                              vertical: 8, horizontal: 4),
                          decoration: BoxDecoration(
                            gradient: selected ? AppColors.heroGradient : null,
                            borderRadius: BorderRadius.circular(999),
                            border: selected
                                ? Border.all(color: AppColors.gold400, width: 1)
                                : null,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (textScale < 1.35) ...[
                                Icon(
                                  icon,
                                  size: 14,
                                  color: selected
                                      ? AppColors.gold300
                                      : scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                              ],
                              Flexible(
                                child: Text(
                                  strings.get(type.labelKey),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    height: 1.15,
                                    color: selected
                                        ? Colors.white
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          // Layer toggle chips (v2.18.0 graphics): one smooth
          // horizontal scroll row under the map-type control,
          // gold when a layer is on.
          if (_layers != null)
            Positioned(
              top: 62,
              left: 12,
              right: 12,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: [
                    for (final chip in _layerChips(strings, onMap: true)) ...[
                      chip,
                      const SizedBox(width: 7),
                    ],
                  ],
                ),
              ),
            ),
          // Map controls (v2.18.0): layers, my location, refresh
          // modes and voice announcements. The panel renders
          // even without the layers asset so refresh/voice
          // controls are always reachable.
          Positioned(
            // Slide up when the layer-chips row is absent.
            top: _layers != null ? 106 : 64,
            right: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _mapRoundButton(
                  icon: Icons.layers,
                  tooltip: strings.get('map_layers'),
                  active: _layersOpen,
                  onPressed: () => setState(() => _layersOpen = !_layersOpen),
                ),
                const SizedBox(height: 9),
                _mapRoundButton(
                  icon: _showMyLocation
                      ? Icons.my_location
                      : Icons.location_searching,
                  tooltip: strings.get('my_location'),
                  active: _showMyLocation,
                  busy: _locating,
                  onPressed: _locating ? null : _toggleMyLocation,
                ),
                if (_refreshMode == MapRefreshMode.manual) ...[
                  const SizedBox(height: 9),
                  _mapRoundButton(
                    icon: Icons.refresh,
                    tooltip: strings.get('refresh'),
                    onPressed: _load,
                  ),
                ],
                if (_layersOpen)
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    width: 276,
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.98),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AppColors.gold500.withValues(alpha: 0.5),
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 14,
                          offset: Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
                      ),
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                    left: 4, top: 2, bottom: 6),
                                child: Text(
                                  strings.get('refresh_mode_title'),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final mode in MapRefreshMode.values)
                                    _premiumChip(
                                      icon: switch (mode) {
                                        MapRefreshMode.fast => Icons.bolt,
                                        MapRefreshMode.standard =>
                                          Icons.timer_outlined,
                                        MapRefreshMode.eco =>
                                          Icons.eco_outlined,
                                        MapRefreshMode.manual =>
                                          Icons.touch_app_outlined,
                                      },
                                      label: strings.get(mode.labelKey),
                                      selected: mode == _refreshMode,
                                      onTap: () => _setRefreshMode(mode),
                                    ),
                                ],
                              ),
                              if (_refreshMode == MapRefreshMode.eco)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(4, 8, 4, 2),
                                  child: Text(
                                    strings.get('eco_data_note'),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              if (_refreshMode == MapRefreshMode.manual)
                                Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(4, 8, 4, 2),
                                  child: Text(
                                    strings.get('manual_refresh_hint'),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              SwitchListTile(
                                dense: true,
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                secondary: const Icon(Icons.volume_up_outlined,
                                    color: AppColors.gold600),
                                title: Text(
                                  strings.get('voice_announce'),
                                  style: const TextStyle(fontSize: 13),
                                ),
                                subtitle: Text(
                                  '${strings.get('ai_voice_label')} · '
                                  '${strings.get('voice_announce_note')}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                value: _voiceOn,
                                onChanged: _setVoiceOn,
                              ),
                              if (_layers != null) ...[
                                const Divider(height: 10),
                                Padding(
                                  padding: const EdgeInsets.only(
                                      left: 4, top: 2, bottom: 6),
                                  child: Text(
                                    strings.get('map_layers'),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: _layerChips(strings),
                                ),
                                const SizedBox(height: 4),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Live-count glass chip (v2.13.1): live passenger
          // reports vs timetable estimates, always labelled
          // separately. Width-capped so long labels ellipsise
          // at large text sizes instead of pushing off-screen.
          Positioned(
            top: _layers != null ? 106 : 64,
            left: 12,
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width - 96,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.gold400),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_reports.any((r) => r.isActiveAt(DateTime.now())))
                    const LivePulseDot(size: 8)
                  else
                    const Icon(Icons.schedule,
                        size: 16, color: AppColors.gold300),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '${context.read<AppState>().formatNumber(_reports.where((r) => r.isActiveAt(DateTime.now())).length)} ${strings.get('live_reports_now')} · ${context.read<AppState>().formatNumber(_estimated.length)} ${strings.get('legend_estimated')}',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Offline notice + retry, when tiles fail to load.
          // Below the chips/live-count rows and clear of the
          // round control buttons on the right.
          if (_tilesFailed)
            Positioned(
              top: 150,
              left: 12,
              right: 76,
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
          else if (_error != null && _reports.isEmpty && _estimated.isEmpty)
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
              // Clear of the legend card and the bottom safe area.
              bottom: (_legendExpanded ? 204 : 64) + bottomInset,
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
                        onPressed: () => Navigator.pushNamed(context, '/share'),
                        icon: const Icon(Icons.share_location),
                        label: Text(strings.get('share_location')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // Sharing session banner with the big stop button,
          // shown only while this device is sharing (Phase গ).
          const Positioned(
            top: 206,
            left: 12,
            right: 76,
            child: StopSharingBanner(),
          ),
          // Disclaimer footer, when markers are shown but nothing is
          // selected: live positions are user-reported, not official.
          if (!hasSelection && (_reports.isNotEmpty || _estimated.isNotEmpty))
            Positioned(
              left: 12,
              right: 12,
              bottom: 8 + bottomInset,
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.52,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Text(
                    strings.userReportedBadge,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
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
      'north',
      'north-east',
      'east',
      'south-east',
      'south',
      'south-west',
      'west',
      'north-west',
    ];
    const dirsBn = [
      'উত্তরে',
      'উত্তর-পূর্বে',
      'পূর্বে',
      'দক্ষিণ-পূর্বে',
      'দক্ষিণে',
      'দক্ষিণ-পশ্চিমে',
      'পশ্চিমে',
      'উত্তর-পশ্চিমে',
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
      // Below the chips + live-count rows, clear of the round
      // control buttons on the right (v2.18.0 graphics).
      top: 150,
      left: 16,
      right: 76,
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

  /// Journey progress for the selected train (v2.18.0).
  ///
  /// Estimated trains carry their journey date. Live trains may
  /// have started yesterday (overnight), so both dates are tried
  /// and the en-route one wins; the live report feeds the
  /// delay/ETA estimate only.
  ({JourneyProgress progress, DateTime journeyDate})? _selectedProgress(
    List<TrainStop> stops,
  ) {
    if (stops.isEmpty) return null;
    final now = DateTime.now();
    final est = _selectedEstimated;
    if (est != null) {
      return (
        progress: JourneyProgress.compute(
          stops: stops,
          journeyDate: est.journeyDate,
          now: now,
        ),
        journeyDate: est.journeyDate,
      );
    }
    final live = _selectedLive;
    if (live == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    ({JourneyProgress progress, DateTime journeyDate})? todayResult;
    for (final base in <DateTime>[
      today.subtract(const Duration(days: 1)),
      today,
    ]) {
      final progress = JourneyProgress.compute(
        stops: stops,
        journeyDate: base,
        now: now,
        live: live.position,
      );
      if (!progress.isNotStarted && !progress.isFinished) {
        return (progress: progress, journeyDate: base);
      }
      if (base == today) {
        todayResult = (progress: progress, journeyDate: base);
      }
    }
    return todayResult;
  }

  /// Journey-progress block of the selected-train card (v2.18.0):
  /// progress bar with its basis labelled (distance or stations),
  /// current speed (passenger GPS when live, timetable segment
  /// estimate otherwise), and the next-stop ETA (live-corrected
  /// when a GPS report allows, timetable time otherwise).
  /// Anything unknown reads "জানা যায়নি" — never invented.
  Widget _journeyProgressBlock(
    AppStrings strings,
    String lang,
    List<TrainStop> stops,
  ) {
    final selected = _selectedProgress(stops);
    if (selected == null) return const SizedBox.shrink();
    final progress = selected.progress;
    final journeyDate = selected.journeyDate;
    final now = DateTime.now();
    final fmtNum = context.read<AppState>().formatNumber;

    final basis = progressBasis(progress);
    final basisText = basis == ProgressBasis.distance
        ? strings.get('progress_basis_distance', {
            'covered': fmtNum((progress.distanceCoveredKm ?? 0).round()),
            'total': fmtNum((progress.totalDistanceKm ?? 0).round()),
          })
        : strings.get('progress_basis_stops', {
            'done': fmtNum(stopsCompleted(progress).done),
            'total': fmtNum(stopsCompleted(progress).total),
          });

    final live = _selectedLive;
    final gpsSpeed = live?.position.speedKmh;
    final String speedText;
    if (gpsSpeed != null) {
      speedText =
          '${strings.get('speed_passenger_gps')}: ${fmtNum(gpsSpeed.round())} ${strings.get('kmh')}';
    } else {
      final segment = segmentSpeedKmh(
        stops: stops,
        journeyDate: journeyDate,
        progress: progress,
        now: now,
      );
      if (segment == null) {
        speedText =
            '${strings.get('current_speed')}: ${strings.get('unknown_data')}';
      } else if (segment == 0) {
        speedText =
            '${strings.get('speed_timetable_estimate')}: ${fmtNum(0)} ${strings.get('kmh')} · ${strings.get('speed_at_station')}';
      } else {
        speedText =
            '${strings.get('speed_timetable_estimate')}: ${fmtNum(segment.round())} ${strings.get('kmh')}';
      }
    }

    final nextStop = progress.nextStop;
    final evidence = _delayEvidence(stops, progress, journeyDate);
    String? etaText;
    if (nextStop != null) {
      final eta = nextStopEta(
        stops: stops,
        journeyDate: journeyDate,
        progress: progress,
      );
      final label = strings.get('eta_next_stop', {
        'station': nextStop.station.nameFor(lang),
      });
      etaText = eta == null
          ? '$label: ${strings.get('unknown_data')}'
          : '$label: ${_etaText(strings, eta, evidence.uncertainty, evidence.gpsValidated)}';
    }

    final delay = evidence.delay;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                strings.get('journey_progress'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFE3B341),
                ),
              ),
            ),
            Text(
              '${fmtNum(progressPercent(progress))}%',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: progress.progressFraction,
          minHeight: 8,
          borderRadius: BorderRadius.circular(6),
          backgroundColor: Colors.white24,
          color: const Color(0xFFE3B341),
        ),
        const SizedBox(height: 4),
        Text(
          basisText,
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
        const SizedBox(height: 6),
        Text(speedText),
        if (etaText != null) Text(etaText),
        Text(_delayText(strings, delay)),
      ],
    );
  }

  /// "My position vs train" lines for the selected card: distance
  /// from the user to the train, and when the train reaches the
  /// station nearest the user (timetable-based, labelled
  /// আনুমানিক; GPS delay applied when known).
  Widget _myPositionBlock(
    AppStrings strings,
    String lang,
    List<TrainStop> stops,
    LatLng trainPos,
  ) {
    final me = _myPosition;
    if (!_showMyLocation || me == null) return const SizedBox.shrink();
    final fmtNum = context.read<AppState>().formatNumber;
    final distanceKm = haversineKm(
      me.latitude,
      me.longitude,
      trainPos.latitude,
      trainPos.longitude,
    );
    final selected = _selectedProgress(stops);
    final nearest = _nearestStop(stops, me, lang);
    String? reachText;
    if (nearest != null && selected != null) {
      final stopIndex = stops.indexOf(nearest.stop);
      final passed = selected.progress.lastPassedIndex != null &&
          stopIndex <= selected.progress.lastPassedIndex!;
      if (passed) {
        reachText = strings.get('station_already_passed');
      } else {
        final scheduled = stopDateTime(
          nearest.stop,
          selected.journeyDate,
          useArrival: true,
        );
        if (scheduled != null) {
          final evidence = _delayEvidence(
            stops,
            selected.progress,
            selected.journeyDate,
          );
          final eta = scheduled.add(
            Duration(minutes: evidence.delay ?? 0),
          );
          reachText = '${strings.get('train_reaches_station', {
                'station': nearest.stop.station.nameFor(lang)
              })}: '
              '${_etaText(strings, eta, evidence.uncertainty, evidence.gpsValidated)}';
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Text(
          '${strings.get('distance_from_me')}: '
          '${fmtNum(distanceKm.round())} ${strings.get('km')}',
        ),
        if (reachText != null) Text(reachText),
      ],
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
    final nearest = pos != null ? _nearestStop(stops, pos, lang) : null;
    final fmtNum = context.read<AppState>().formatNumber;

    return Positioned(
      left: 12,
      right: 12,
      // Above the home-indicator / gesture-bar safe area.
      bottom: 12 + MediaQuery.paddingOf(context).bottom,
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
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.58,
          ),
          child: SingleChildScrollView(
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
                    // Source tier + age + sharer count (v2.18.0): every
                    // position says where it came from. Estimates show
                    // the timetable basis instead of an age.
                    Builder(
                      builder: (context) {
                        final selected = _selectedProgress(stops);
                        final evidence = selected == null
                            ? null
                            : _delayEvidence(
                                stops,
                                selected.progress,
                                selected.journeyDate,
                              );
                        return SourceTierBadge(
                          slug: train.slug,
                          hasGps: live != null,
                          routeValidated: evidence?.gpsValidated ?? false,
                          reportedAt: live?.position.reportedAt,
                          onDark: true,
                        );
                      },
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
                    _journeyProgressBlock(strings, lang, stops),
                    if (pos != null)
                      _myPositionBlock(strings, lang, stops, pos),
                    if (live != null) ...[
                      if (reported != null)
                        Text('${strings.get('reported_at')}: $reported'),
                    ] else if (est != null) ...[
                      Text(
                        strings.get('estimated_marker_note'),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12),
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
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFFC9A227)),
                        ),
                        onPressed: () => Navigator.pushNamed(
                          context,
                          '/journey',
                          arguments: train.slug,
                        ),
                        icon: const Icon(Icons.timeline),
                        label: Text(strings.get('journey_progress')),
                      ),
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
                          onPressed:
                              _fullRouteMode ? _exitFullRoute : _showFullRoute,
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
        ),
      ),
    );
  }
}

/// Pulsing ring behind a verified-GPS train marker (v2.6.0,
/// softened v2.18.0 graphics): two faint expanding rings so
/// live trains stand out at a glance on any tile style. The
/// animation is a single repeating controller driving plain
/// bordered circles — no blur or backdrop effects — so it
/// stays smooth on Android and iOS alike, and it freezes to
/// a static ring when [animate] is off (crowded maps).
class _PulseRing extends StatefulWidget {
  const _PulseRing({
    required this.color,
    required this.size,
    this.animate = true,
  });

  final Color color;
  final double size;
  final bool animate;

  @override
  State<_PulseRing> createState() => _PulseRingState();
}

class _PulseRingState extends State<_PulseRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _controller.repeat();
  }

  @override
  void didUpdateWidget(_PulseRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.animate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _ring(double phase, double maxAlpha) {
    final s = widget.size * (0.55 + 0.45 * phase);
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: widget.color.withValues(alpha: 0.05 * (1 - phase)),
        border: Border.all(
          color: widget.color.withValues(alpha: maxAlpha * (1 - phase)),
          width: 2.5,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) {
      return Container(
        width: widget.size * 0.8,
        height: widget.size * 0.8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color.withValues(alpha: 0.06),
          border: Border.all(
            color: widget.color.withValues(alpha: 0.45),
            width: 2,
          ),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              _ring((t + 0.5) % 1.0, 0.35),
              _ring(t, 0.6),
            ],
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
  });

  final TrainSummary train;
  final LatLng position;
  final List<TrainStop> stops;
  final DateTime journeyDate;
  final TrainStop? nextStop;
}
