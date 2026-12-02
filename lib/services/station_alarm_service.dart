import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/station.dart';
import 'local_notification_service.dart';

/// GPS station alarm (feature B, v2.0.9) — "wake me near my station".
///
/// The user picks a destination station and a radius (2 km or 5 km).
/// While monitoring, the phone's GPS position is watched; the first
/// position inside the radius fires one local notification and stops
/// monitoring.
///
/// Data-integrity rule (project-wide): the alarm works ONLY for
/// stations with verified coordinates ([Station.hasCoordinates]).
/// Stations without coordinates return
/// [StationAlarmStatus.missingCoordinates] and never monitor — no
/// coordinate is ever guessed or interpolated.
///
/// Background behaviour — honest limits:
/// * Android: monitoring uses geolocator's foreground service
///   (a persistent "Station alarm is on" notification). The alarm
///   therefore keeps working with the app in the background and the
///   screen off, as long as the app process is alive. It does NOT
///   survive force-stop, and some phone makers' battery managers can
///   still kill it; if the app is relaunched,
///   [StationAlarmService.resumeIfConfigured] restarts a monitoring
///   session that was active.
/// * iOS: no background location mode is configured, so monitoring
///   effectively runs while the app is in the foreground (or briefly
///   after backgrounding, until iOS suspends the app).
/// * GPS accuracy on a moving train varies; the 2 km / 5 km radius is
///   a straight-line distance to the station coordinates, not rail
///   distance. The UI says so.
enum StationAlarmStatus {
  /// No alarm configured or monitoring stopped by the user.
  idle,

  /// Watching GPS positions.
  monitoring,

  /// The alarm fired (user is inside the radius). Monitoring has
  /// stopped; dismiss with [StationAlarmService.dismissTriggered] or
  /// start again.
  triggered,

  /// Location permission denied (can be requested again).
  permissionDenied,

  /// Location permission permanently denied — the user must allow it
  /// in system settings.
  permissionDeniedForever,

  /// The phone's location service (GPS) is switched off.
  locationServiceOff,

  /// The chosen station has no verified coordinates.
  missingCoordinates,

  /// Monitoring stopped because of an unexpected error.
  error,
}

/// Persisted station-alarm configuration.
class StationAlarmConfig {
  const StationAlarmConfig({
    required this.stationId,
    required this.stationSlug,
    required this.stationNameEn,
    required this.stationNameBn,
    required this.lat,
    required this.lng,
    required this.radiusKm,
    this.trainSlug,
  });

  final int stationId;
  final String stationSlug;
  final String stationNameEn;
  final String stationNameBn;

  /// Verified station coordinates. Non-null by construction: a config
  /// is only created for stations with [Station.hasCoordinates].
  final double lat;
  final double lng;

  /// Alert radius in kilometres — 2 or 5.
  final double radiusKm;

  /// Optional train the alarm belongs to (used for the notification
  /// tap payload).
  final String? trainSlug;

  /// Builds a config from [station], or returns null when the station
  /// has no verified coordinates.
  static StationAlarmConfig? fromStation(
    Station station, {
    double radiusKm = 2,
    String? trainSlug,
  }) {
    if (!station.hasCoordinates) return null;
    return StationAlarmConfig(
      stationId: station.id,
      stationSlug: station.slug,
      stationNameEn: station.nameEn,
      stationNameBn: station.nameBn,
      lat: station.lat!,
      lng: station.lng!,
      radiusKm: normalizeAlarmRadius(radiusKm),
      trainSlug: trainSlug,
    );
  }

  StationAlarmConfig copyWith({double? radiusKm, String? trainSlug}) =>
      StationAlarmConfig(
        stationId: stationId,
        stationSlug: stationSlug,
        stationNameEn: stationNameEn,
        stationNameBn: stationNameBn,
        lat: lat,
        lng: lng,
        radiusKm: radiusKm == null
            ? this.radiusKm
            : normalizeAlarmRadius(radiusKm),
        trainSlug: trainSlug ?? this.trainSlug,
      );

  String nameFor(String language) =>
      language == 'bn' && stationNameBn.isNotEmpty
          ? stationNameBn
          : stationNameEn;

  Map<String, dynamic> toJson() => {
        'station_id': stationId,
        'station_slug': stationSlug,
        'station_name_en': stationNameEn,
        'station_name_bn': stationNameBn,
        'lat': lat,
        'lng': lng,
        'radius_km': radiusKm,
        'train_slug': trainSlug,
      };

  factory StationAlarmConfig.fromJson(Map<String, dynamic> json) =>
      StationAlarmConfig(
        stationId: (json['station_id'] as num?)?.toInt() ?? 0,
        stationSlug: json['station_slug'] as String? ?? '',
        stationNameEn: json['station_name_en'] as String? ?? '',
        stationNameBn: json['station_name_bn'] as String? ?? '',
        lat: (json['lat'] as num?)?.toDouble() ?? 0,
        lng: (json['lng'] as num?)?.toDouble() ?? 0,
        radiusKm: normalizeAlarmRadius(
          (json['radius_km'] as num?)?.toDouble() ?? 2,
        ),
        trainSlug: json['train_slug'] as String?,
      );
}

/// The two supported radii are 2 km and 5 km; anything else snaps to
/// the nearer one.
double normalizeAlarmRadius(double radiusKm) => radiusKm >= 3.5 ? 5 : 2;

/// Pure decision: is [distanceKm] inside the alarm radius?
bool isWithinAlarmRadius({
  required double distanceKm,
  required double radiusKm,
}) =>
    distanceKm <= radiusKm;

/// Straight-line distance in kilometres between two coordinates.
double alarmDistanceKm({
  required double fromLat,
  required double fromLng,
  required double toLat,
  required double toLng,
}) =>
    Geolocator.distanceBetween(fromLat, fromLng, toLat, toLng) / 1000;

/// Formats a distance for display: metres under 1 km, otherwise
/// kilometres with one decimal. Uses the localized unit strings.
String formatStationDistance(double distanceKm, AppStrings strings) {
  if (distanceKm < 1) {
    return '${(distanceKm * 1000).round()} ${strings.get('meters_short')}';
  }
  return '${distanceKm.toStringAsFixed(1)} ${strings.get('km')}';
}

class StationAlarmService extends ChangeNotifier {
  StationAlarmService({
    SharedPreferences? prefs,
    LocalNotificationService? notifications,
    AppStrings Function()? stringsProvider,
  })  : _prefs = prefs,
        _notifications = notifications,
        stringsProvider = stringsProvider;

  SharedPreferences? _prefs;
  final LocalNotificationService? _notifications;

  /// Supplies the current UI strings for notification text. The
  /// coordinator wires this to AppState, e.g.
  /// `alarm.stringsProvider = () => appState.strings;`. Defaults to
  /// English when unset.
  AppStrings Function()? stringsProvider;

  /// Optional callback invoked once when the alarm triggers.
  void Function(StationAlarmConfig config)? onTriggered;

  static const String _configKey = 'station_alarm_config';
  static const String _activeKey = 'station_alarm_active';

  StationAlarmStatus _status = StationAlarmStatus.idle;
  StationAlarmConfig? _config;
  StreamSubscription<Position>? _subscription;
  double? _currentDistanceKm;
  Position? _lastPosition;
  DateTime? _triggeredAt;
  bool _notificationPermissionGranted = false;
  bool _usingForegroundService = false;
  bool _receivedPosition = false;
  bool _disposed = false;

  StationAlarmStatus get status => _status;
  StationAlarmConfig? get config => _config;
  bool get isMonitoring => _status == StationAlarmStatus.monitoring;

  /// Last computed straight-line distance to the destination, or null
  /// before the first GPS fix.
  double? get currentDistanceKm => _currentDistanceKm;
  Position? get lastPosition => _lastPosition;
  DateTime? get triggeredAt => _triggeredAt;

  /// Whether the Android foreground service is keeping monitoring
  /// alive in the background (always false on iOS).
  bool get usesForegroundService => _usingForegroundService;

  /// Whether the system will actually display the alarm
  /// notification. Monitoring still runs when false, but the user
  /// may not see the alert — the UI warns about this.
  bool get notificationPermissionGranted => _notificationPermissionGranted;

  AppStrings get _strings =>
      stringsProvider?.call() ?? const AppStrings('en');

  Future<SharedPreferences> _prefsOrLoad() async =>
      _prefs ??= await SharedPreferences.getInstance();

  /// Loads the persisted configuration. Does not start monitoring —
  /// call [resumeIfConfigured] after load to restart a session that
  /// was active when the app last closed.
  Future<void> load() async {
    final prefs = await _prefsOrLoad();
    final raw = prefs.getString(_configKey);
    if (raw == null || raw.isEmpty) return;
    try {
      _config = StationAlarmConfig.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      _config = null;
    }
  }

  /// Restarts monitoring when a previous session was left active
  /// (app killed or phone restarted while the alarm was on). Returns
  /// the resulting status; [StationAlarmStatus.idle] when there is
  /// nothing to resume.
  Future<StationAlarmStatus> resumeIfConfigured() async {
    final prefs = await _prefsOrLoad();
    if (_config == null || !(prefs.getBool(_activeKey) ?? false)) {
      return _status;
    }
    return _beginMonitoring();
  }

  /// Starts (or restarts) the alarm for [station].
  ///
  /// Returns the resulting status. Fails honestly:
  /// [StationAlarmStatus.missingCoordinates] when the station has no
  /// verified coordinates, [StationAlarmStatus.locationServiceOff]
  /// when GPS is off, and the permission statuses when location
  /// permission is not granted. In every failure case nothing is
  /// monitored and no config is persisted as active.
  Future<StationAlarmStatus> start({
    required Station station,
    double radiusKm = 2,
    String? trainSlug,
  }) async {
    final config = StationAlarmConfig.fromStation(
      station,
      radiusKm: radiusKm,
      trainSlug: trainSlug,
    );
    if (config == null) {
      _setStatus(StationAlarmStatus.missingCoordinates);
      return _status;
    }
    _config = config;
    return _beginMonitoring();
  }

  /// Stops monitoring and marks the persisted session inactive. The
  /// configuration is kept so the user can restart with one tap.
  Future<void> stop() async {
    await _cancelSubscription();
    final prefs = await _prefsOrLoad();
    await prefs.setBool(_activeKey, false);
    _currentDistanceKm = null;
    _setStatus(StationAlarmStatus.idle);
  }

  /// Clears the triggered state after the user has seen it.
  void dismissTriggered() {
    if (_status != StationAlarmStatus.triggered) return;
    _triggeredAt = null;
    _notifications?.cancelStationAlarm();
    _setStatus(StationAlarmStatus.idle);
  }

  /// Stops monitoring and forgets the saved configuration.
  Future<void> clearConfig() async {
    await _cancelSubscription();
    _config = null;
    _currentDistanceKm = null;
    final prefs = await _prefsOrLoad();
    await prefs.remove(_configKey);
    await prefs.setBool(_activeKey, false);
    _setStatus(StationAlarmStatus.idle);
  }

  /// Changes the alert radius (2 or 5 km). Takes effect immediately
  /// when monitoring, including an instant check against the last
  /// known position.
  Future<void> updateRadius(double radiusKm) async {
    final config = _config;
    if (config == null) return;
    _config = config.copyWith(radiusKm: radiusKm);
    await _persist();
    final position = _lastPosition;
    if (isMonitoring && position != null) {
      _evaluatePosition(position);
    } else {
      _notify();
    }
  }

  /// Opens the system app-settings page (for permanently denied
  /// permissions). Returns false when settings cannot be opened.
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  /// Opens the system location settings page.
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  Future<StationAlarmStatus> _beginMonitoring() async {
    final config = _config;
    if (config == null) {
      _setStatus(StationAlarmStatus.idle);
      return _status;
    }

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      await _markInactive();
      _setStatus(StationAlarmStatus.locationServiceOff);
      return _status;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    switch (permission) {
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        break;
      case LocationPermission.deniedForever:
        await _markInactive();
        _setStatus(StationAlarmStatus.permissionDeniedForever);
        return _status;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        await _markInactive();
        _setStatus(StationAlarmStatus.permissionDenied);
        return _status;
    }

    // Best-effort: ask for the notification permission now, while the
    // user action gives it context. Monitoring proceeds either way;
    // the UI warns when the alert may not be visible.
    _notificationPermissionGranted =
        await _notifications?.requestPermission() ?? false;

    await _persist(active: true);
    _currentDistanceKm = null;
    _receivedPosition = false;
    _setStatus(StationAlarmStatus.monitoring);
    _subscribe(useForegroundService: true);
    return _status;
  }

  void _subscribe({required bool useForegroundService}) {
    _cancelSubscriptionSync();
    final strings = _strings;
    final stationName = _config?.nameFor(strings.language) ?? '';

    final LocationSettings settings;
    if (useForegroundService &&
        defaultTargetPlatform == TargetPlatform.android) {
      // Android foreground service: keeps GPS monitoring alive in the
      // background with a visible notification. Requires the
      // FOREGROUND_SERVICE + FOREGROUND_SERVICE_LOCATION permissions
      // declared in AndroidManifest.xml; geolocator declares the
      // service itself (foregroundServiceType="location").
      _usingForegroundService = true;
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 100,
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: strings.get('station_alarm_fg_title'),
          notificationText: strings.get('station_alarm_fg_text', {
            'station': stationName,
          }),
          notificationChannelName: strings.get('notif_channel_station_alarm'),
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    } else {
      _usingForegroundService = false;
      settings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 100,
      );
    }

    _subscription = Geolocator.getPositionStream(locationSettings: settings)
        .listen(
      _onPosition,
      onError: (Object error) => _onStreamError(
        error,
        usedForegroundService: useForegroundService,
      ),
      cancelOnError: false,
    );
  }

  void _onPosition(Position position) {
    _receivedPosition = true;
    _lastPosition = position;
    _evaluatePosition(position);
  }

  void _evaluatePosition(Position position) {
    final config = _config;
    if (config == null || !isMonitoring) return;
    final distanceKm = alarmDistanceKm(
      fromLat: position.latitude,
      fromLng: position.longitude,
      toLat: config.lat,
      toLng: config.lng,
    );
    _currentDistanceKm = distanceKm;
    if (isWithinAlarmRadius(
      distanceKm: distanceKm,
      radiusKm: config.radiusKm,
    )) {
      _trigger(distanceKm);
    } else {
      _notify();
    }
  }

  void _trigger(double distanceKm) {
    final config = _config;
    if (config == null) return;
    _triggeredAt = DateTime.now();
    _cancelSubscriptionSync();
    _usingForegroundService = false;
    _setStatus(StationAlarmStatus.triggered);
    unawaited(_markInactive());

    final strings = _strings;
    final stationName = config.nameFor(strings.language);
    unawaited(
      _notifications?.showStationAlarm(
            title: strings.get('station_alarm_notif_title', {
              'station': stationName,
            }),
            body: strings.get('station_alarm_notif_body', {
              'station': stationName,
              'distance': formatStationDistance(distanceKm, strings),
            }),
            trainSlug: config.trainSlug,
            stationSlug: config.stationSlug,
          ) ??
          Future<void>.value(),
    );
    onTriggered?.call(config);
  }

  void _onStreamError(Object error, {required bool usedForegroundService}) {
    debugPrint('StationAlarmService stream error: $error');
    // If the Android foreground service could not start (for example
    // a phone maker blocks it), retry once with plain settings
    // before giving up — foreground-only monitoring still helps.
    if (usedForegroundService && !_receivedPosition && isMonitoring) {
      _subscribe(useForegroundService: false);
      return;
    }
    _cancelSubscriptionSync();
    _usingForegroundService = false;
    unawaited(_markInactive());
    if (error is LocationServiceDisabledException) {
      _setStatus(StationAlarmStatus.locationServiceOff);
    } else if (error is PermissionDeniedException) {
      _setStatus(StationAlarmStatus.permissionDenied);
    } else {
      _setStatus(StationAlarmStatus.error);
    }
  }

  Future<void> _persist({bool? active}) async {
    final prefs = await _prefsOrLoad();
    final config = _config;
    if (config != null) {
      await prefs.setString(_configKey, jsonEncode(config.toJson()));
    }
    if (active != null) {
      await prefs.setBool(_activeKey, active);
    }
  }

  /// Persists the current config (so a failed start still remembers
  /// the chosen destination) and marks the session inactive.
  Future<void> _markInactive() async {
    await _persist(active: false);
  }

  Future<void> _cancelSubscription() async {
    await _subscription?.cancel();
    _subscription = null;
    _usingForegroundService = false;
  }

  void _cancelSubscriptionSync() {
    _subscription?.cancel();
    _subscription = null;
  }

  void _setStatus(StationAlarmStatus status) {
    _status = status;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelSubscriptionSync();
    super.dispose();
  }
}
