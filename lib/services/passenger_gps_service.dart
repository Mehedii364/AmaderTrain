import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart' show Position;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../models/journey.dart';
import '../models/train.dart';
import 'anonymous_id.dart';
import 'api_service.dart';
import 'live_report_store.dart';
import 'live_validation.dart';
import 'local_data_service.dart';
import 'location_service.dart';
import 'passenger_gps_logic.dart';
import 'train_repository.dart';

/// Why a sharing session ended.
enum PassengerGpsStopReason { manual, destination }

/// Result of [PassengerGpsService.startSession]: either ok, an
/// l10n [errorKey] for the UI, or an [ApiException] to localize.
typedef PassengerGpsStartResult = ({
  bool ok,
  String? errorKey,
  ApiException? apiError,
});

/// Passenger GPS session ("আমি ট্রেনে আছি", Phase গ, v2.18.0).
///
/// One consenting passenger shares their train's live position so
/// everyone else sees a real GPS dot instead of a timetable
/// estimate. The rules are strict and enforced here:
///
/// * A session starts only from an explicit consent sheet + tap
///   (the UI shows the sheet; this service never starts itself).
/// * While sharing, a fresh GPS fix is published every
///   [AppConfig.passengerGpsInterval] — foreground only, no
///   background location tracking.
/// * Sharing stops instantly from the stop button (share screen
///   and live map), and stops itself when the train reaches its
///   destination (see [shouldAutoStopAtDestination]).
/// * Every report expires after 10 minutes on both paths; no
///   location history is stored (see LiveReportStore).
/// * Dual publish path: the existing PHP API AND Firebase RTDB
///   (`live_trains/{slug}`). RTDB is best-effort with a timeout —
///   if RTDB is not enabled yet, or auth/write fails, the PHP path
///   alone carries the share and the app never breaks.
/// * RTDB reads merge into [LiveReportStore] newest-wins, beside
///   the PHP fetch. FCM code (PushNotificationService) is not
///   touched by this service.
class PassengerGpsService extends ChangeNotifier {
  PassengerGpsService({
    required TrainRepository api,
    required LocationService location,
    required LiveReportStore store,
    required LocalDataService local,
    SharedPreferences? prefs,
  })  : _api = api,
        _location = location,
        _store = store,
        _local = local,
        _prefs = prefs;

  final TrainRepository _api;
  final LocationService _location;
  final LiveReportStore _store;
  final LocalDataService _local;
  final SharedPreferences? _prefs;

  TrainSummary? _train;
  List<TrainStop> _stops = const [];
  DateTime? _journeyDate;
  DateTime? _scheduledArrival;
  Timer? _timer;
  bool _publishing = false;
  DateTime? _lastPublishedAt;
  double? _lastAccuracyM;
  double? _lastSpeedKmh;
  PassengerGpsStopReason? _lastStopReason;

  FirebaseDatabase? _db;
  bool _rtdbReady = false;
  bool _rtdbInitTried = false;
  bool _rtdbSyncStarted = false;
  bool _disposed = false;
  StreamSubscription<DatabaseEvent>? _rtdbSub;

  bool get isSharing => _train != null;
  TrainSummary? get train => _train;
  DateTime? get lastPublishedAt => _lastPublishedAt;
  double? get lastAccuracyM => _lastAccuracyM;
  double? get lastSpeedKmh => _lastSpeedKmh;
  PassengerGpsStopReason? get lastStopReason => _lastStopReason;

  /// True when the RTDB path is usable. False until RTDB is
  /// enabled in the Firebase Console (see
  /// bdmap-2026-12-08/firebase-rtdb-setup.md) — PHP-only mode.
  bool get rtdbAvailable => _rtdbReady;

  // ---- RTDB read sync -----------------------------------------------------

  /// Starts listening to RTDB `live_trains` and merging entries
  /// into the live store. Safe to call once at startup; every
  /// failure leaves the app in PHP-only mode.
  Future<void> startRtdbSync() async {
    if (_rtdbSyncStarted) return;
    _rtdbSyncStarted = true;
    await _ensureRtdb();
    if (!_rtdbReady || _db == null) return;
    unawaited(_ensureAuth());
    try {
      _rtdbSub = _db!.ref('live_trains').onValue.listen(
        _onRtdbEvent,
        onError: (Object error) {
          debugPrint('PassengerGPS: RTDB listen failed: $error');
          _rtdbReady = false;
          unawaited(_rtdbSub?.cancel());
          _rtdbSub = null;
        },
      );
    } catch (error) {
      debugPrint('PassengerGPS: RTDB listen failed: $error');
      _rtdbReady = false;
    }
  }

  void _onRtdbEvent(DatabaseEvent event) {
    final value = event.snapshot.value;
    if (value is! Map) return;
    final now = DateTime.now();
    final entries = <ParsedGpsEntry>[];
    value.forEach((key, raw) {
      final entry = parseRtdbEntry(key.toString(), raw, now);
      if (entry != null) entries.add(entry);
    });
    if (entries.isNotEmpty) {
      _store.mergeGpsEntries(entries, now: now);
    }
  }

  Future<void> _ensureRtdb() async {
    // Init failure here is a configuration problem (RTDB not
    // enabled / no google-services.json), not a transient one:
    // try once per app run instead of spamming every publish.
    if (_rtdbReady || _rtdbInitTried) return;
    _rtdbInitTried = true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _db = AppConfig.firebaseDatabaseUrl.isNotEmpty
          ? FirebaseDatabase.instanceFor(
              app: Firebase.app(),
              databaseURL: AppConfig.firebaseDatabaseUrl,
            )
          : FirebaseDatabase.instance;
      _rtdbReady = true;
    } catch (error) {
      // No google-services.json / RTDB not enabled yet: PHP-only.
      debugPrint('PassengerGPS: RTDB unavailable: $error');
      _rtdbReady = false;
    }
  }

  Future<bool> _ensureAuth() async {
    try {
      if (FirebaseAuth.instance.currentUser != null) return true;
      await FirebaseAuth.instance
          .signInAnonymously()
          .timeout(const Duration(seconds: 10));
      return FirebaseAuth.instance.currentUser != null;
    } catch (error) {
      debugPrint('PassengerGPS: anonymous auth failed: $error');
      return false;
    }
  }

  /// RTDB keys cannot contain `. $ # [ ] /`. Train slugs are
  /// URL-safe in the bundled data; anything else simply skips the
  /// RTDB path (the PHP path still carries the share).
  String? _rtdbKey(String slug) {
    if (slug.isEmpty || slug.contains(RegExp(r'[.$#\[\]/]'))) return null;
    return slug;
  }

  Future<bool> _rtdbWrite({
    required String slug,
    required double lat,
    required double lng,
    double? speedKmh,
    required DateTime reportedAt,
  }) async {
    final key = _rtdbKey(slug);
    if (key == null) return false;
    await _ensureRtdb();
    if (!_rtdbReady || _db == null) return false;
    if (!await _ensureAuth()) return false;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      final hash = deviceHashFor(await AnonymousId.get(prefs));
      await _db!
          .ref('live_trains/$key')
          .set(rtdbPayload(
            lat: lat,
            lng: lng,
            speedKmh: speedKmh,
            reportedAt: reportedAt,
            deviceHash: hash,
          ))
          .timeout(AppConfig.rtdbWriteTimeout);
      return true;
    } catch (error) {
      debugPrint('PassengerGPS: RTDB write failed: $error');
      return false;
    }
  }

  /// Best-effort RTDB cleanup on stop: tombstone the node
  /// (expiresAt = now) so every client drops the dot at once.
  /// The rules deny hard deletes; a tombstone is the delete.
  Future<void> _rtdbTombstone(String slug) async {
    final key = _rtdbKey(slug);
    if (key == null || !_rtdbReady || _db == null) return;
    try {
      final ref = _db!.ref('live_trains/$key');
      await ref.onDisconnect().cancel();
      await ref
          .update({'expiresAt': DateTime.now().millisecondsSinceEpoch})
          .timeout(AppConfig.rtdbWriteTimeout);
    } catch (error) {
      debugPrint('PassengerGPS: RTDB tombstone failed: $error');
    }
  }

  Future<void> _rtdbArmOnDisconnect(String slug) async {
    final key = _rtdbKey(slug);
    if (key == null) return;
    await _ensureRtdb();
    if (!_rtdbReady || _db == null) return;
    if (!await _ensureAuth()) return;
    try {
      await _db!
          .ref('live_trains/$key')
          .onDisconnect()
          .update({'expiresAt': ServerValue.timestamp})
          .timeout(AppConfig.rtdbWriteTimeout);
    } catch (error) {
      debugPrint('PassengerGPS: RTDB onDisconnect failed: $error');
    }
  }

  // ---- Session ------------------------------------------------------------

  /// Starts a sharing session for [train]. The caller (share
  /// screen) must have shown the consent sheet and received an
  /// explicit agree tap first — this method still requests the
  /// location permission itself, only now, never silently.
  Future<PassengerGpsStartResult> startSession(TrainSummary train) async {
    if (isSharing) {
      if (_train!.slug == train.slug) {
        return (ok: true, errorKey: null, apiError: null);
      }
      return (ok: false, errorKey: 'sharing_other_train', apiError: null);
    }
    final granted = await _location.requestPermission();
    if (!granted) {
      return (ok: false, errorKey: 'location_permission_needed', apiError: null);
    }
    await _resolveJourney(train);
    final position = await _location.currentPosition();
    if (position == null) {
      return (ok: false, errorKey: 'location_unavailable', apiError: null);
    }
    final result = await _publish(train, position, first: true);
    if (!result.ok) {
      return result;
    }
    _train = train;
    _lastStopReason = null;
    _timer = Timer.periodic(AppConfig.passengerGpsInterval, (_) {
      unawaited(_tick());
    });
    unawaited(_rtdbArmOnDisconnect(train.slug));
    _notify();
    return result;
  }

  /// Stops the session immediately: no more publishes, the local
  /// dot is removed, and the RTDB node is tombstoned. The last
  /// PHP report (if any) expires on its own within 10 minutes —
  /// the consent sheet says exactly that.
  Future<void> stopSession({
    PassengerGpsStopReason reason = PassengerGpsStopReason.manual,
  }) async {
    final slug = _train?.slug;
    _timer?.cancel();
    _timer = null;
    _train = null;
    _lastStopReason = reason;
    if (slug != null) {
      _store.clearMyReport(slug);
      await _rtdbTombstone(slug);
    }
    _notify();
  }

  Future<void> _resolveJourney(TrainSummary train) async {
    _stops = const [];
    _journeyDate = null;
    _scheduledArrival = null;
    try {
      final running = await _local.trainsRunningNow();
      for (final rt in running) {
        if (rt.detail.train.slug == train.slug) {
          _stops = rt.detail.stops;
          _journeyDate = rt.journeyDate;
          break;
        }
      }
      if (_stops.isEmpty) {
        final detail = await _local.getTrainDetail(train.slug);
        _stops = detail.stops;
        final now = DateTime.now();
        _journeyDate = DateTime(now.year, now.month, now.day);
      }
      if (_stops.isNotEmpty && _journeyDate != null) {
        _scheduledArrival = stopDateTime(_stops.last, _journeyDate!);
      }
    } catch (_) {
      // Unknown stops: the session still shares; only the
      // destination auto-stop is unavailable for this train.
    }
  }

  Future<void> _tick() async {
    if (!isSharing || _publishing) return;
    final position = await _location.currentPosition();
    if (position == null || !isSharing) return;
    final speedKmh = position.speed >= 0 ? position.speed * 3.6 : null;
    // Destination auto-stop: timetable finished AND train stopped
    // (a delayed, still-moving train keeps sharing).
    if (_stops.isNotEmpty && _journeyDate != null) {
      final progress = JourneyProgress.compute(
        stops: _stops,
        journeyDate: _journeyDate!,
        now: DateTime.now(),
      );
      if (shouldAutoStopAtDestination(
        progress: progress,
        speedKmh: speedKmh,
        now: DateTime.now(),
        scheduledArrival: _scheduledArrival,
      )) {
        await stopSession(reason: PassengerGpsStopReason.destination);
        return;
      }
    }
    final train = _train;
    if (train == null) return;
    await _publish(train, position, first: false);
  }

  Future<PassengerGpsStartResult> _publish(
    TrainSummary train,
    Position position, {
    required bool first,
  }) async {
    if (_publishing) {
      return (ok: false, errorKey: 'share_failed', apiError: null);
    }
    _publishing = true;
    try {
      final now = DateTime.now();
      final lat = position.latitude;
      final lng = position.longitude;
      final speedKmh = position.speed >= 0 ? position.speed * 3.6 : null;
      // Never publish an implausible fix on either path.
      final error = LiveValidation.validateReport(
        lat: lat,
        lng: lng,
        speedKmh: speedKmh,
        reportedAt: now,
        now: now,
        trainExists: _local.trainBySlug(train.slug) != null,
        trainRunsToday: _runsToday(train, now),
      );
      if (error != null) {
        return (
          ok: false,
          errorKey: null,
          apiError: ApiException(code: error, message: 'share_failed'),
        );
      }
      ApiException? phpError;
      try {
        // Repository path: stores the report locally (mine) and
        // syncs to the PHP API best-effort.
        await _api.shareLocation(
          slug: train.slug,
          lat: lat,
          lng: lng,
          speedKmh: speedKmh,
          recordShareEvent: first,
        );
      } on ApiException catch (e) {
        phpError = e;
      }
      final rtdbOk = await _rtdbWrite(
        slug: train.slug,
        lat: lat,
        lng: lng,
        speedKmh: speedKmh,
        reportedAt: now,
      );
      if (phpError != null && !rtdbOk) {
        return (ok: false, errorKey: null, apiError: phpError);
      }
      _lastPublishedAt = now;
      _lastAccuracyM = position.accuracy;
      _lastSpeedKmh = speedKmh;
      _notify();
      // Stopped while this publish was in flight: remove the dot
      // this publish just wrote, on both paths. (During the first
      // publish _train is still null until startSession commits,
      // so only guard session refreshes.)
      if (!first && _train?.slug != train.slug) {
        _store.clearMyReport(train.slug);
        await _rtdbTombstone(train.slug);
      }
      return (ok: true, errorKey: null, apiError: null);
    } finally {
      _publishing = false;
    }
  }

  bool _runsToday(TrainSummary train, DateTime now) {
    final offDay = train.offDay;
    if (offDay == null || offDay.isEmpty) return true;
    const weekdays = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return offDay.toLowerCase() != weekdays[now.weekday - 1].toLowerCase();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(_rtdbSub?.cancel());
    super.dispose();
  }
}
