import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart'
    show
        AndroidSettings,
        ForegroundNotificationConfig,
        Geolocator,
        LocationAccuracy,
        LocationSettings,
        Position;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../l10n/app_strings.dart';
import '../models/journey.dart';
import '../models/train.dart';
import 'anonymous_id.dart';
import 'api_service.dart';
import 'connectivity_service.dart';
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
///   Train detection ("আমি কোন ট্রেনে আছি") only suggests —
///   the passenger confirms, then consents, then sharing starts.
/// * Every fix is route-validated before publish (distance to
///   the route, speed, teleport and direction checks in
///   passenger_gps_logic.dart). A fix that does not match the
///   route is never published; the passenger sees why.
/// * While sharing, a fresh GPS fix is published every
///   [AppConfig.passengerGpsInterval]. On Android a geolocator
///   foreground service (visible notification) keeps the
///   session alive in the background; if the foreground service
///   cannot start, the session falls back to foreground-only
///   polling instead of breaking.
/// * Offline, the session keeps running: the passenger's own
///   route position, next station and destination arrival are
///   computed on-device, and publishing resumes when the
///   connection returns (a stale queued fix is never
///   republished with a false timestamp).
/// * Sharing stops instantly from the stop button (share screen
///   and live map), and stops itself when the train reaches its
///   destination (timetable rule + route-end rule).
/// * Every report expires after 10 minutes on both paths; no
///   location history is stored (see LiveReportStore).
/// * Dual publish path: the existing PHP API AND Firebase RTDB
///   (`live_trains/{slug}/{deviceHash}`, one node per sharer).
///   RTDB is best-effort with a timeout — if RTDB is not enabled
///   yet, or auth/write fails, the PHP path alone carries the
///   share and the app never breaks. "Position right?" votes
///   travel the same dual path (`position_votes/{slug}/{hash}`).
/// * RTDB reads merge into [LiveReportStore] per sharer, beside
///   the PHP fetch. FCM code (PushNotificationService) is not
///   touched by this service.
class PassengerGpsService extends ChangeNotifier {
  PassengerGpsService({
    required TrainRepository api,
    required LocationService location,
    required LiveReportStore store,
    required LocalDataService local,
    SharedPreferences? prefs,
    ConnectivityService? connectivity,
  })  : _api = api,
        _location = location,
        _store = store,
        _local = local,
        _prefs = prefs,
        _connectivity = connectivity {
    _connectivity?.addListener(_onConnectivityChanged);
  }

  final TrainRepository _api;
  final LocationService _location;
  final LiveReportStore _store;
  final LocalDataService _local;
  final SharedPreferences? _prefs;
  final ConnectivityService? _connectivity;

  TrainSummary? _train;
  List<TrainStop> _stops = const [];
  DateTime? _journeyDate;
  DateTime? _scheduledArrival;
  RoutePath? _route;
  Timer? _timer;
  bool _publishing = false;
  DateTime? _lastPublishedAt;
  double? _lastAccuracyM;
  double? _lastSpeedKmh;
  PassengerGpsStopReason? _lastStopReason;

  // Route-validation state of the current session.
  GpsFix? _lastAcceptedFix;
  RouteProjection? _lastProjection;
  bool _routeChecked = false;
  GpsRejectReason? _lastRejectReason;
  double? _ownRouteKm;
  int? _ownNextStopIndex;
  double? _ownKmToNextStop;

  // Offline state: latest fix held for server sync.
  GpsFix? _queuedFix;
  bool _isOffline = false;

  String? _deviceHash;
  AppStrings _strings = const AppStrings('bn');

  // Background position stream (foreground service on Android).
  StreamSubscription<Position>? _streamSub;
  Position? _streamFix;
  DateTime? _streamFixAt;
  bool _usingForegroundService = false;

  FirebaseDatabase? _db;
  bool _rtdbReady = false;
  bool _rtdbInitTried = false;
  bool _rtdbSyncStarted = false;
  bool _disposed = false;
  StreamSubscription<DatabaseEvent>? _rtdbSub;
  StreamSubscription<DatabaseEvent>? _rtdbVotesSub;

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

  /// Why the latest fix was not published (null when the last
  /// fix published cleanly). [GpsRejectReason.routeUnknown]
  /// means the fix published but the route could not be
  /// checked for this train.
  GpsRejectReason? get lastRejectReason => _lastRejectReason;

  /// True when the session's latest accepted fix matched the
  /// train's route.
  bool get routeChecked => _routeChecked;

  /// The passenger's own route-km (on-device, works offline).
  double? get ownRouteKm => _ownRouteKm;

  /// The next station ahead of the passenger, from their own
  /// GPS + route geometry (works offline).
  TrainStop? get ownNextStop {
    final index = _ownNextStopIndex;
    if (index == null || index < 0 || index >= _stops.length) return null;
    return _stops[index];
  }

  double? get ownKmToNextStop => _ownKmToNextStop;

  /// True while the session cannot reach the server. The
  /// session keeps tracking the passenger's own position and
  /// publishing resumes on reconnect.
  bool get isOffline => _isOffline;

  /// True when a fix is queued for server sync.
  bool get hasQueuedFix => _queuedFix != null;

  DateTime? get queuedFixAt => _queuedFix?.at;

  /// This device's RTDB device hash once resolved (never the
  /// raw anonymous id).
  String? get deviceHash => _deviceHash;

  /// Delay implied by the passenger's own GPS route-km, or
  /// null when it cannot be computed ("জানা যায়নি").
  int? get delayMinutes {
    final km = _ownRouteKm;
    final date = _journeyDate;
    if (km == null || date == null || _stops.isEmpty) return null;
    return delayMinutesFromGps(
      stops: _stops,
      journeyDate: date,
      gpsRouteKm: km,
      now: DateTime.now(),
    );
  }

  /// ETA uncertainty (± minutes) for this session's position.
  int get etaUncertainty => etaUncertaintyMinutes(
        gpsValidated: _train != null &&
            _store.tierFor(_train!.slug) == ReliabilityTier.gpsVerified,
        hasGps: _lastAcceptedFix != null,
      );

  // ---- RTDB read sync -----------------------------------------------------

  /// Starts listening to RTDB `live_trains` + `position_votes`
  /// and merging entries into the live store. Safe to call once
  /// at startup; every failure leaves the app in PHP-only mode.
  Future<void> startRtdbSync() async {
    if (_rtdbSyncStarted) return;
    _rtdbSyncStarted = true;
    await _ensureRtdb();
    if (!_rtdbReady || _db == null) return;
    unawaited(_ensureAuth());
    unawaited(_ensureDeviceHash());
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
      _rtdbVotesSub = _db!.ref('position_votes').onValue.listen(
        _onRtdbVotesEvent,
        onError: (Object error) {
          debugPrint('PassengerGPS: RTDB votes listen failed: $error');
          unawaited(_rtdbVotesSub?.cancel());
          _rtdbVotesSub = null;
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
      entries.addAll(parseRtdbSharers(key.toString(), raw, now));
    });
    if (entries.isNotEmpty) {
      _store.mergeGpsEntries(entries, now: now);
    }
  }

  void _onRtdbVotesEvent(DatabaseEvent event) {
    final value = event.snapshot.value;
    if (value is! Map) return;
    final now = DateTime.now();
    value.forEach((slugKey, rawVotes) {
      if (rawVotes is! Map) return;
      final slug = slugKey.toString();
      final votes = <PositionVote>[];
      rawVotes.forEach((hashKey, raw) {
        final vote = parseVoteEntry(slug, hashKey.toString(), raw, now);
        if (vote != null) votes.add(vote);
      });
      if (votes.isNotEmpty) _store.mergeVotes(slug, votes);
    });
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

  /// This device's sharer/voter key, resolved once. Also
  /// registers it with the store so "my vote" and the local
  /// dot merge with this device's RTDB entries.
  ///
  /// Security (2026-12-08 audit): the RTDB node key IS the
  /// Firebase anonymous-auth uid, and the RTDB rules require
  /// `$deviceHash === auth.uid`. A hash of a client-chosen id
  /// (the previous scheme) could be copied from the public read
  /// and replayed by anyone to overwrite another sharer's node;
  /// an auth uid cannot be forged. The FNV hash remains only as
  /// the pre-Firebase fallback for the PHP-only path, where the
  /// server treats the device id as a rate-limit key, not proof
  /// of ownership.
  Future<String> _ensureDeviceHash() async {
    final existing = _deviceHash;
    if (existing != null) return existing;
    String? uid;
    try {
      // Resolve auth first so the uid (not the fallback hash) is
      // what gets cached when RTDB is available.
      await _ensureAuth();
      uid = FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      uid = null; // Firebase not initialised yet — PHP-only path.
    }
    if (uid != null && uid.isNotEmpty) {
      _deviceHash = uid;
      _store.setMyVoterHash(uid);
      return uid;
    }
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final hash = deviceHashFor(await AnonymousId.get(prefs));
    _deviceHash = hash;
    _store.setMyVoterHash(hash);
    return hash;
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
    required GpsFix fix,
  }) async {
    final key = _rtdbKey(slug);
    if (key == null) return false;
    await _ensureRtdb();
    if (!_rtdbReady || _db == null) return false;
    if (!await _ensureAuth()) return false;
    try {
      final hash = await _ensureDeviceHash();
      await _db!
          .ref('live_trains/$key/$hash')
          .set(rtdbPayload(
            lat: fix.lat,
            lng: fix.lng,
            speedKmh: fix.speedKmh,
          accuracyM: fix.accuracyM,
            reportedAt: fix.at,
            deviceHash: hash,
          ))
          .timeout(AppConfig.rtdbWriteTimeout);
      return true;
    } catch (error) {
      debugPrint('PassengerGPS: RTDB write failed: $error');
      return false;
    }
  }

  /// Best-effort RTDB cleanup on stop: tombstone this device's
  /// sharer node (expiresAt = now) so every client drops it at
  /// once. The rules deny hard deletes; a tombstone is the delete.
  Future<void> _rtdbTombstone(String slug) async {
    final key = _rtdbKey(slug);
    final hash = _deviceHash;
    if (key == null || hash == null || !_rtdbReady || _db == null) return;
    try {
      final ref = _db!.ref('live_trains/$key/$hash');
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
      final hash = await _ensureDeviceHash();
      await _db!
          .ref('live_trains/$key/$hash')
          .onDisconnect()
          .update({'expiresAt': ServerValue.timestamp})
          .timeout(AppConfig.rtdbWriteTimeout);
    } catch (error) {
      debugPrint('PassengerGPS: RTDB onDisconnect failed: $error');
    }
  }

  // ---- "Position right?" votes ---------------------------------------------

  /// Casts this device's vote on [slug]'s displayed position.
  /// The vote is recorded locally at once and sent on both
  /// paths (RTDB + PHP), best-effort — a failed send never
  /// loses the local vote, and the tally converges on the next
  /// sync.
  Future<void> castPositionVote(String slug, {required bool confirm}) async {
    final hash = await _ensureDeviceHash();
    final now = DateTime.now();
    _store.recordVote(PositionVote(
      trainSlug: slug,
      voterHash: hash,
      confirm: confirm,
      at: now,
      expiresAt: now.add(LiveValidation.reportTtl),
    ));
    unawaited(_rtdbWriteVote(slug, confirm: confirm, at: now, hash: hash));
    unawaited(_api.votePosition(slug: slug, confirm: confirm));
  }

  Future<void> _rtdbWriteVote(
    String slug, {
    required bool confirm,
    required DateTime at,
    required String hash,
  }) async {
    final key = _rtdbKey(slug);
    if (key == null) return;
    await _ensureRtdb();
    if (!_rtdbReady || _db == null) return;
    if (!await _ensureAuth()) return;
    try {
      await _db!
          .ref('position_votes/$key/$hash')
          .set(voteRtdbPayload(confirm: confirm, at: at, voterHash: hash))
          .timeout(AppConfig.rtdbWriteTimeout);
    } catch (error) {
      debugPrint('PassengerGPS: RTDB vote write failed: $error');
    }
  }

  // ---- "আমি কোন ট্রেনে আছি" detection ---------------------------------------

  /// Estimates which running train this phone is on, from one
  /// GPS fix + the bundled timetable. The result is a
  /// suggestion only: the passenger confirms the train and
  /// then goes through the normal consent sheet — detection
  /// never starts sharing by itself. Returns an empty list
  /// when no running train matches (or location is denied).
  Future<List<TrainCandidate>> detectMyTrain() async {
    final granted = await _location.requestPermission();
    if (!granted) return const [];
    final position = await _location.currentPosition();
    if (position == null) return const [];
    final fix = _fixFromPosition(position);
    final running = await _local.trainsRunningNow();
    final inputs = <TrainDetectionInput>[
      for (final rt in running)
        TrainDetectionInput(
          train: rt.detail.train,
          stops: rt.detail.stops,
          journeyDate: rt.journeyDate,
          route: _store.routeFor(rt.detail.train.slug),
        ),
    ];
    return detectTrainCandidates(
      fix: fix,
      running: inputs,
      now: DateTime.now(),
    );
  }

  // ---- Session ------------------------------------------------------------

  /// Starts a sharing session for [train]. The caller (share
  /// screen) must have shown the consent sheet and received an
  /// explicit agree tap first — this method still requests the
  /// location permission itself, only now, never silently.
  /// [strings] localizes the background foreground-service
  /// notification.
  Future<PassengerGpsStartResult> startSession(
    TrainSummary train, {
    AppStrings? strings,
  }) async {
    if (strings != null) _strings = strings;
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
    _route = _store.routeFor(train.slug);
    _lastAcceptedFix = null;
    _lastProjection = null;
    _routeChecked = false;
    _lastRejectReason = null;
    _ownRouteKm = null;
    _ownNextStopIndex = null;
    _ownKmToNextStop = null;
    _queuedFix = null;
    _isOffline = false;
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
    unawaited(_startPositionStream());
    unawaited(_rtdbArmOnDisconnect(train.slug));
    _notify();
    return result;
  }

  /// Stops the session immediately: no more publishes, the local
  /// dot is removed, the background stream ends and the RTDB
  /// sharer node is tombstoned. The last PHP report (if any)
  /// expires on its own within 10 minutes — the consent sheet
  /// says exactly that.
  Future<void> stopSession({
    PassengerGpsStopReason reason = PassengerGpsStopReason.manual,
  }) async {
    final slug = _train?.slug;
    _timer?.cancel();
    _timer = null;
    await _streamSub?.cancel();
    _streamSub = null;
    _streamFix = null;
    _streamFixAt = null;
    _usingForegroundService = false;
    _train = null;
    _lastStopReason = reason;
    _queuedFix = null;
    _isOffline = false;
    _lastRejectReason = null;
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

  // ---- Background position stream ------------------------------------------

  /// Starts the position stream that keeps GPS (and, on
  /// Android, the process) alive while the app is in the
  /// background. Any failure degrades to foreground polling —
  /// the session itself never breaks on stream problems.
  Future<void> _startPositionStream() async {
    if (_streamSub != null) return;
    await _requestNotificationPermission();
    _subscribeStream(useForegroundService: true);
  }

  void _subscribeStream({required bool useForegroundService}) {
    unawaited(_streamSub?.cancel());
    final train = _train;
    final LocationSettings settings;
    if (useForegroundService &&
        defaultTargetPlatform == TargetPlatform.android &&
        train != null) {
      _usingForegroundService = true;
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: _strings.get('gps_fg_title'),
          notificationText: _strings.get('gps_fg_text', {
            'train': train.nameFor(_strings.language),
          }),
          notificationChannelName: _strings.get('notif_channel_gps_share'),
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    } else {
      _usingForegroundService = false;
      settings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
      );
    }
    try {
      _streamSub = Geolocator.getPositionStream(locationSettings: settings)
          .listen(
        (position) {
          _streamFix = position;
          _streamFixAt = DateTime.now();
        },
        onError: (Object error) {
          debugPrint('PassengerGPS: position stream error: $error');
          if (_usingForegroundService) {
            // Foreground service could not run (permission or
            // OEM restriction): retry as a plain stream.
            _subscribeStream(useForegroundService: false);
          } else {
            // Plain stream failed too: the timer + one-shot
            // fix fallback in _tick carries the session.
            unawaited(_streamSub?.cancel());
            _streamSub = null;
          }
        },
        cancelOnError: false,
      );
    } catch (error) {
      debugPrint('PassengerGPS: position stream failed: $error');
      _streamSub = null;
    }
  }

  /// Best-effort POST_NOTIFICATIONS request so the foreground
  /// service notification is visible on Android 13+. Denial
  /// never blocks sharing.
  Future<void> _requestNotificationPermission() async {
    try {
      final android = FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    } catch (_) {
      // Notification permission is cosmetic for the FGS; the
      // session continues without it.
    }
  }

  // ---- Offline queue --------------------------------------------------------

  void _onConnectivityChanged() {
    final connectivity = _connectivity;
    if (connectivity == null) return;
    if (connectivity.isOnline) {
      if (_isOffline && isSharing) {
        unawaited(_flushQueue());
      }
    } else if (isSharing && !_isOffline) {
      _isOffline = true;
      _notify();
    }
  }

  /// Publishes what the offline queue holds, now that the
  /// connection is back: the queued fix itself when it is
  /// still fresh, otherwise a fresh fix (never a stale fix
  /// with a false timestamp).
  Future<void> _flushQueue() async {
    final train = _train;
    if (train == null) return;
    final action = queuedFixAction(
      queuedAt: _queuedFix?.at,
      now: DateTime.now(),
      sessionActive: isSharing,
    );
    switch (action) {
      case QueuedFixAction.drop:
        _queuedFix = null;
        _isOffline = false;
        _notify();
      case QueuedFixAction.publishQueued:
        final queued = _queuedFix!;
        await _publishFix(train, queued, first: false);
      case QueuedFixAction.publishFresh:
        final position = await _location.currentPosition();
        if (position != null && isSharing) {
          await _publish(train, position, first: false);
        } else {
          _queuedFix = null;
          _isOffline = false;
          _notify();
        }
    }
  }

  // ---- Publish pipeline -----------------------------------------------------

  GpsFix _fixFromPosition(Position position) {
    final now = DateTime.now();
    final stamp = position.timestamp;
    return GpsFix(
      lat: position.latitude,
      lng: position.longitude,
      speedKmh: position.speed >= 0 ? position.speed * 3.6 : null,
      headingDeg: position.headingAccuracy > 45 ? null : position.heading,
      accuracyM: position.accuracy,
      at: stamp.isAfter(now) ? now : stamp,
    );
  }

  Future<void> _tick() async {
    if (!isSharing || _publishing) return;
    // Prefer the background stream's latest fix; fall back to a
    // one-shot fix when the stream is silent or failed.
    Position? position;
    final streamFix = _streamFix;
    final streamAt = _streamFixAt;
    if (streamFix != null &&
        streamAt != null &&
        DateTime.now().difference(streamAt) < const Duration(seconds: 90)) {
      position = streamFix;
    } else {
      position = await _location.currentPosition();
    }
    if (position == null || !isSharing) return;
    final speedKmh = position.speed >= 0 ? position.speed * 3.6 : null;
    // Destination auto-stop (timetable): timetable finished AND
    // train stopped — a delayed, still-moving train keeps
    // sharing.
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
    // Destination auto-stop (route): the passenger's own GPS
    // reached the route end and stopped — works offline too.
    if (isSharing && _ownAtDestination()) {
      await stopSession(reason: PassengerGpsStopReason.destination);
    }
  }

  bool _ownAtDestination() {
    final route = _route;
    final fix = _lastAcceptedFix;
    if (route == null || fix == null) return false;
    final own = ownRoutePosition(route: route, stops: _stops, fix: fix);
    return own?.atDestination ?? false;
  }

  Future<PassengerGpsStartResult> _publish(
    TrainSummary train,
    Position position, {
    required bool first,
  }) =>
      _publishFix(train, _fixFromPosition(position), first: first);

  Future<PassengerGpsStartResult> _publishFix(
    TrainSummary train,
    GpsFix fix, {
    required bool first,
  }) async {
    if (_publishing) {
      return (ok: false, errorKey: 'share_failed', apiError: null);
    }
    _publishing = true;
    try {
      // Route validation first: a fix that does not match the
      // train's route is never published, on either path.
      final validation = validateGpsFix(
        fix: fix,
        route: _route,
        previous: _lastAcceptedFix,
        previousProjection: _lastProjection,
      );
      if (!validation.accepted) {
        _lastRejectReason = validation.reason;
        _notify();
        if (validation.reason == GpsRejectReason.implausibleSpeed) {
          return (
            ok: false,
            errorKey: null,
            apiError:
                const ApiException(code: 'IMPLAUSIBLE_SPEED', message: 'share_failed'),
          );
        }
        return (
          ok: false,
          errorKey: validation.reason == GpsRejectReason.offRoute
              ? 'gps_route_mismatch'
              : 'gps_position_jump',
          apiError: null,
        );
      }
      // Never publish an implausible fix on either path.
      final error = LiveValidation.validateReport(
        lat: fix.lat,
        lng: fix.lng,
        speedKmh: fix.speedKmh,
        reportedAt: fix.at,
        now: DateTime.now(),
        trainExists: _local.trainBySlug(train.slug) != null,
        trainRunsToday: _runsToday(train, DateTime.now()),
      );
      if (error != null) {
        return (
          ok: false,
          errorKey: null,
          apiError: ApiException(code: error, message: 'share_failed'),
        );
      }
      _lastAcceptedFix = fix;
      _lastProjection = validation.projection;
      _routeChecked = validation.routeChecked;
      _lastRejectReason = validation.reason; // routeUnknown or null
      _updateOwnPosition(fix);
      final hash = await _ensureDeviceHash();
      ApiException? phpError;
      try {
        // Repository path: stores the report locally (mine) and
        // syncs to the PHP API best-effort.
        await _api.shareLocation(
          slug: train.slug,
          lat: fix.lat,
          lng: fix.lng,
          speedKmh: fix.speedKmh,
          accuracyM: fix.accuracyM,
          recordShareEvent: first,
          sharerHash: hash,
          reportedAt: fix.at,
        );
      } on ApiException catch (e) {
        phpError = e;
      }
      final rtdbOk = await _rtdbWrite(slug: train.slug, fix: fix);
      final offlineKnown =
          _connectivity != null && !_connectivity!.isOnline;
      if (phpError != null && !rtdbOk) {
        // Both paths failed: hold the fix for reconnect. The
        // local dot still updates from the repository's local
        // store when the PHP path stored it; a first-publish
        // failure still fails the session start.
        _queuedFix = fix;
        _isOffline = true;
        _notify();
        return (ok: false, errorKey: null, apiError: phpError);
      }
      if (offlineKnown && !rtdbOk) {
        // Local dot updated, server sync pending.
        _queuedFix = fix;
        _isOffline = true;
      } else {
        _queuedFix = null;
        _isOffline = false;
      }
      _lastPublishedAt = fix.at;
      _lastAccuracyM = fix.accuracyM;
      _lastSpeedKmh = fix.speedKmh;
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

  void _updateOwnPosition(GpsFix fix) {
    final route = _route;
    if (route == null) return;
    final own = ownRoutePosition(route: route, stops: _stops, fix: fix);
    if (own == null) return;
    _ownRouteKm = own.routeKm;
    _ownNextStopIndex = own.nextStopIndex;
    _ownKmToNextStop = own.kmToNextStop;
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
    _connectivity?.removeListener(_onConnectivityChanged);
    _timer?.cancel();
    unawaited(_streamSub?.cancel());
    unawaited(_rtdbSub?.cancel());
    unawaited(_rtdbVotesSub?.cancel());
    super.dispose();
  }
}
