import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
// Hide Firebase's NotificationSettings: this project already has a
// NotificationSettings model (models/notification_settings.dart) and
// the two must never be confused.
import 'package:firebase_messaging/firebase_messaging.dart'
    hide NotificationSettings;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import 'local_notification_service.dart';
import 'smart_alert_service.dart';

/// Firebase push notifications (feature K, v2.0.9) with an in-app
/// polling fallback.
///
/// Honesty rules enforced by this service:
/// * Push is reported active ONLY when Firebase initialized
///   successfully, the user enabled push, and notification permission
///   was granted ([isPushActive]). A build without
///   `google-services.json` reports [PushStatus.notConfigured] and
///   the UI must say push is not set up — never claim otherwise.
/// * The app still runs fully without Firebase: initialization is
///   guarded and every Firebase call is behind [_firebaseReady].
/// * Delay alerts stay labelled passenger-reported in every path
///   (push payloads are expected to carry the label too; the polling
///   fallback uses the `smart_alert_delay` string, which says
///   "passenger reports").
///
/// Per-train topics: each train maps to an FCM topic
/// `train_<slug>` (see [topicForTrain]). The user's chosen trains
/// are persisted locally even before Firebase is configured, and are
/// subscribed as soon as push becomes ready. Sending pushes requires
/// a server/admin sender — see FIREBASE-SETUP-BANGLA.md. The app
/// itself only receives.
///
/// Polling fallback: while push is not active,
/// [shouldUsePollingFallback] is true and the coordinator should keep
/// evaluating SmartAlertService in-app, calling
/// [evaluateWithFallback] (or [deliverSmartAlerts] after its own
/// evaluateTrain call) so fired alerts become real system
/// notifications through LocalNotificationService.
enum PushStatus {
  /// [PushNotificationService.init] has not finished yet.
  initializing,

  /// Firebase is not configured in this build (no
  /// google-services.json / GoogleService-Info.plist). Push cannot
  /// work until the setup in FIREBASE-SETUP-BANGLA.md is done and
  /// the app is rebuilt.
  notConfigured,

  /// Firebase failed for an unexpected reason.
  unavailable,

  /// Firebase is configured but the user denied notification
  /// permission.
  denied,

  /// Firebase is configured and notification permission is granted.
  /// Push is active only when the user also enabled it
  /// ([PushNotificationService.isEnabled]).
  ready,
}

class PushNotificationService extends ChangeNotifier {
  PushNotificationService({
    SharedPreferences? prefs,
    LocalNotificationService? localNotifications,
    AppStrings Function()? stringsProvider,
  })  : _prefs = prefs,
        _localNotifications = localNotifications,
        stringsProvider = stringsProvider;

  SharedPreferences? _prefs;
  final LocalNotificationService? _localNotifications;

  /// Supplies current UI strings for notification text (wired to
  /// AppState by the coordinator). Defaults to English.
  AppStrings Function()? stringsProvider;

  static const String _enabledKey = 'push_enabled';
  static const String _tokenKey = 'fcm_token';
  static const String _trainSlugsKey = 'push_train_slugs';

  PushStatus _status = PushStatus.initializing;
  bool _enabled = true;
  bool _firebaseReady = false;
  String? _token;
  final Set<String> _subscribedSlugs = {};
  String? _initialPayload;
  bool _disposed = false;

  StreamSubscription<RemoteMessage>? _messageSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  StreamSubscription<String>? _tokenSub;

  final StreamController<String?> _openedController =
      StreamController<String?>.broadcast();

  PushStatus get status => _status;

  /// The user's master push switch (persisted). Recorded even when
  /// Firebase is not configured, so the preference applies once push
  /// is set up.
  bool get isEnabled => _enabled;

  /// True only when pushes can actually arrive right now: Firebase
  /// configured + permission granted + user switch on.
  bool get isPushActive =>
      _firebaseReady && _status == PushStatus.ready && _enabled;

  /// True when delay/departure alerts must rely on in-app polling
  /// (SmartAlertService) instead of push.
  bool get shouldUsePollingFallback => !isPushActive;

  /// The FCM registration token for this device, or null until
  /// Firebase provides one. Stored locally only; the app never sends
  /// it anywhere (topic subscriptions do not need it). It exists so
  /// the user can send a test message from the Firebase console.
  String? get token => _token;

  /// Train slugs the user chose to follow (desired subscriptions).
  Set<String> get subscribedTrainSlugs =>
      Set<String>.unmodifiable(_subscribedSlugs);

  bool isSubscribedToTrain(String trainSlug) =>
      _subscribedSlugs.contains(trainSlug);

  /// Payload of the push that launched the app from a terminated
  /// state, if any. The coordinator reads this once after [init] and
  /// navigates. Later taps arrive on [onNotificationOpened] (and are
  /// also forwarded into LocalNotificationService.onNotificationTap).
  String? get initialPayload => _initialPayload;

  Stream<String?> get onNotificationOpened => _openedController.stream;

  AppStrings get _strings =>
      stringsProvider?.call() ?? const AppStrings('en');

  /// FCM topic name for a train: `train_<slug>` with every character
  /// outside `[a-z0-9_-]` replaced by `_`. FCM topics allow
  /// `[a-zA-Z0-9-_.~%]`; slugs are lowercased for stability.
  static String topicForTrain(String trainSlug) {
    final sanitized =
        trainSlug.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '_');
    final topic = 'train_${sanitized.isEmpty ? 'unknown' : sanitized}';
    return topic.length > 100 ? topic.substring(0, 100) : topic;
  }

  Future<SharedPreferences> _prefsOrLoad() async =>
      _prefs ??= await SharedPreferences.getInstance();

  /// Initializes Firebase (guarded), restores preferences, registers
  /// message handlers, and — when push is enabled — requests
  /// notification permission, fetches the FCM token and applies the
  /// stored topic subscriptions.
  ///
  /// Call from main() before runApp so the background handler is
  /// registered early; it never throws. Set
  /// [requestPermissionOnInit] to false to defer the system prompt
  /// until the user enables push in settings.
  Future<PushStatus> init({bool requestPermissionOnInit = true}) async {
    final prefs = await _prefsOrLoad();
    _enabled = prefs.getBool(_enabledKey) ?? true;
    _token = prefs.getString(_tokenKey);
    _subscribedSlugs
      ..clear()
      ..addAll(prefs.getStringList(_trainSlugsKey) ?? const []);

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
    } on FirebaseException catch (error) {
      // Expected on builds without google-services.json.
      debugPrint('Push: Firebase not configured (${error.code}).');
      _firebaseReady = false;
      _setStatus(PushStatus.notConfigured);
      return _status;
    } catch (error) {
      debugPrint('Push: Firebase init failed: $error');
      _firebaseReady = false;
      _setStatus(PushStatus.unavailable);
      return _status;
    }

    _firebaseReady = true;
    try {
      FirebaseMessaging.onBackgroundMessage(
        firebaseMessagingBackgroundHandler,
      );
      // Foreground pushes are shown through LocalNotificationService
      // (Android does not display them automatically), so disable
      // FCM's own foreground presentation to avoid duplicates on iOS.
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
        alert: false,
        badge: false,
        sound: false,
      );

      _messageSub = FirebaseMessaging.onMessage.listen(
        _handleForegroundMessage,
        onError: (Object error) =>
            debugPrint('Push: onMessage error: $error'),
      );
      _openedSub = FirebaseMessaging.onMessageOpenedApp.listen(
        _handleOpenedMessage,
        onError: (Object error) =>
            debugPrint('Push: onMessageOpenedApp error: $error'),
      );
      _tokenSub = FirebaseMessaging.instance.onTokenRefresh.listen(
        (token) => unawaited(_storeToken(token)),
        onError: (Object error) =>
            debugPrint('Push: onTokenRefresh error: $error'),
      );

      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        _initialPayload = _payloadFor(initial);
      }

      if (!_enabled) {
        await FirebaseMessaging.instance.setAutoInitEnabled(false);
        _setStatus(PushStatus.ready);
        return _status;
      }
      if (requestPermissionOnInit) {
        await requestPermission();
      } else {
        await _refreshPermissionStatus(request: false);
      }
    } catch (error) {
      debugPrint('Push: setup failed: $error');
      _setStatus(PushStatus.unavailable);
    }
    return _status;
  }

  /// Requests notification permission and refreshes [status]. When
  /// granted and push is enabled, also fetches the token and applies
  /// topic subscriptions. Safe to call when Firebase is absent
  /// (returns the current status unchanged).
  Future<PushStatus> requestPermission() async {
    if (!_firebaseReady) return _status;
    await _refreshPermissionStatus(request: true);
    return _status;
  }

  Future<void> _refreshPermissionStatus({required bool request}) async {
    try {
      final settings = request
          ? await FirebaseMessaging.instance.requestPermission(
              alert: true,
              badge: true,
              sound: true,
            )
          : await FirebaseMessaging.instance.getNotificationSettings();
      switch (settings.authorizationStatus) {
        case AuthorizationStatus.authorized:
        case AuthorizationStatus.provisional:
          _setStatus(PushStatus.ready);
          if (_enabled) {
            await _refreshToken();
            await _applySubscriptions();
          }
        case AuthorizationStatus.denied:
        case AuthorizationStatus.notDetermined:
          _setStatus(PushStatus.denied);
      }
    } catch (error) {
      debugPrint('Push: permission check failed: $error');
      _setStatus(PushStatus.unavailable);
    }
  }

  /// Turns push on or off. The preference is always persisted; FCM
  /// operations run only when Firebase is configured. Turning on
  /// re-requests permission and re-applies subscriptions; turning
  /// off unsubscribes every topic and disables FCM auto-init.
  Future<void> setEnabled(bool enabled) async {
    _enabled = enabled;
    final prefs = await _prefsOrLoad();
    await prefs.setBool(_enabledKey, enabled);
    _notify();
    if (!_firebaseReady) return;
    try {
      if (enabled) {
        await FirebaseMessaging.instance.setAutoInitEnabled(true);
        await requestPermission();
      } else {
        for (final slug in _subscribedSlugs) {
          await FirebaseMessaging.instance
              .unsubscribeFromTopic(topicForTrain(slug));
        }
        await FirebaseMessaging.instance.setAutoInitEnabled(false);
      }
    } catch (error) {
      debugPrint('Push: setEnabled($enabled) failed: $error');
    }
    _notify();
  }

  /// Follows a train's push topic. The choice is persisted even when
  /// Firebase is not configured yet; the actual FCM subscription is
  /// applied when push becomes active.
  Future<void> subscribeToTrain(String trainSlug) async {
    if (trainSlug.isEmpty) return;
    _subscribedSlugs.add(trainSlug);
    await _persistSlugs();
    _notify();
    if (!isPushActive) return;
    try {
      await FirebaseMessaging.instance
          .subscribeToTopic(topicForTrain(trainSlug));
    } catch (error) {
      debugPrint('Push: subscribe $trainSlug failed: $error');
    }
  }

  /// Stops following a train's push topic.
  Future<void> unsubscribeFromTrain(String trainSlug) async {
    _subscribedSlugs.remove(trainSlug);
    await _persistSlugs();
    _notify();
    if (!_firebaseReady) return;
    try {
      await FirebaseMessaging.instance
          .unsubscribeFromTopic(topicForTrain(trainSlug));
    } catch (error) {
      debugPrint('Push: unsubscribe $trainSlug failed: $error');
    }
  }

  /// Opens the system app-settings page (to re-enable notifications
  /// after a denial). Returns false when settings cannot be opened.
  Future<bool> openNotificationSettings() => Geolocator.openAppSettings();

  // ------------------------------------------------------------------
  // Polling fallback (works with or without Firebase)
  // ------------------------------------------------------------------

  /// Evaluates one train with SmartAlertService and immediately
  /// delivers any fired alerts as system notifications. This is the
  /// coordinator's drop-in replacement for calling
  /// SmartAlertService.evaluateTrain directly: SmartAlertService
  /// still dedupes (one alert per train per day), so alerts are
  /// never notified twice, and the in-app banner keeps working.
  Future<List<SmartAlert>> evaluateWithFallback({
    required SmartAlertService smartAlerts,
    required String trainSlug,
    required String trainLabel,
    required DateTime now,
    DateTime? nextDepartureFromUserStation,
    String? userStationLabel,
    String? departureTimeLabel,
    int? delayMinutes,
  }) async {
    final fired = await smartAlerts.evaluateTrain(
      trainSlug: trainSlug,
      trainLabel: trainLabel,
      now: now,
      nextDepartureFromUserStation: nextDepartureFromUserStation,
      userStationLabel: userStationLabel,
      departureTimeLabel: departureTimeLabel,
      delayMinutes: delayMinutes,
    );
    await deliverSmartAlerts(fired);
    return fired;
  }

  /// Shows system notifications for already-fired [SmartAlert]s.
  /// Delay bodies use the `smart_alert_delay` string, which labels
  /// the delay as passenger-reported. No-op when no local
  /// notification service was provided.
  Future<void> deliverSmartAlerts(List<SmartAlert> alerts) async {
    final local = _localNotifications;
    if (local == null || alerts.isEmpty) return;
    final strings = _strings;
    for (final alert in alerts) {
      switch (alert.kind) {
        case SmartAlertKind.delay:
          await local.showTrainAlert(
            title: strings.get('push_delay_title'),
            body: strings.get('smart_alert_delay', {
              'train': alert.trainLabel,
              'minutes': '${alert.delayMinutes ?? 0}',
            }),
            trainSlug: alert.trainSlug,
          );
        case SmartAlertKind.departureSoon:
          await local.showTrainAlert(
            title: strings.get('push_departure_title'),
            body: strings.get('push_departure_body', {
              'train': alert.trainLabel,
              'station': alert.stationLabel ?? '',
              'time': alert.departureTimeLabel ?? '',
            }),
            trainSlug: alert.trainSlug,
          );
      }
    }
  }

  // ------------------------------------------------------------------
  // Ongoing journey status notification (v2.18.0)
  // ------------------------------------------------------------------

  /// Fixed id for the ongoing journey-status notification, so
  /// updates replace it instead of stacking.
  static const int journeyNotificationId = 5001;

  /// Low-importance channel for the ongoing journey status (kept
  /// separate from delay alerts so the user can mute it alone).
  static const String journeyChannelId = 'journey_status';

  FlutterLocalNotificationsPlugin? _journeyPlugin;
  bool _journeyChannelReady = false;
  String? _journeyBodyShown;

  /// Shows (or updates) the ongoing notification-bar status for a
  /// journey the user is following or sharing: next station + ETA.
  ///
  /// The notification is ongoing (not swipe-dismissible) and
  /// silent; [cancelJourneyStatus] removes it when the journey
  /// ends or the screen closes. Without notification permission
  /// this is a silent no-op — permission is never requested from a
  /// refresh tick. Identical text is not re-posted.
  ///
  /// Uses its own plugin handle on the already-initialized
  /// platform (LocalNotificationService.init ran at startup); it
  /// deliberately does NOT call initialize again, which would
  /// replace the tap callbacks LocalNotificationService registered.
  Future<void> showJourneyStatus({
    required String title,
    required String body,
    required String trainSlug,
  }) async {
    if (body == _journeyBodyShown) return;
    final local = _localNotifications;
    if (local == null) return;
    try {
      if (!await local.areNotificationsEnabled()) return;
      final plugin = _journeyPlugin ??= FlutterLocalNotificationsPlugin();
      if (!_journeyChannelReady) {
        final android = plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        await android?.createNotificationChannel(
          AndroidNotificationChannel(
            journeyChannelId,
            _strings.get('notif_channel_journey'),
            description: _strings.get('notif_channel_journey_desc'),
            importance: Importance.low,
          ),
        );
        _journeyChannelReady = true;
      }
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          journeyChannelId,
          _strings.get('notif_channel_journey'),
          channelDescription: _strings.get('notif_channel_journey_desc'),
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          autoCancel: false,
          onlyAlertOnce: true,
          visibility: NotificationVisibility.public,
          icon: '@mipmap/ic_launcher',
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: false,
          presentBadge: false,
          presentSound: false,
        ),
      );
      await plugin.show(
        journeyNotificationId,
        title,
        body,
        details,
        payload: LocalNotificationService.trainPayload(trainSlug),
      );
      _journeyBodyShown = body;
    } catch (error) {
      debugPrint('Push: showJourneyStatus failed: $error');
    }
  }

  /// Removes the ongoing journey-status notification.
  Future<void> cancelJourneyStatus() async {
    _journeyBodyShown = null;
    try {
      await _journeyPlugin?.cancel(journeyNotificationId);
    } catch (error) {
      debugPrint('Push: cancelJourneyStatus failed: $error');
    }
  }

  // ------------------------------------------------------------------
  // Internals
  // ------------------------------------------------------------------

  Future<void> _refreshToken() async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _storeToken(token);
      }
    } catch (error) {
      debugPrint('Push: getToken failed: $error');
    }
  }

  Future<void> _storeToken(String token) async {
    _token = token;
    final prefs = await _prefsOrLoad();
    await prefs.setString(_tokenKey, token);
    _notify();
  }

  Future<void> _applySubscriptions() async {
    if (!isPushActive) return;
    // Everyone gets general announcements (v2.3.0).
    try {
      await FirebaseMessaging.instance.subscribeToTopic('all_users');
    } catch (error) {
      debugPrint('Push: all_users subscription failed: $error');
    }
    for (final slug in _subscribedSlugs) {
      try {
        await FirebaseMessaging.instance
            .subscribeToTopic(topicForTrain(slug));
      } catch (error) {
        debugPrint('Push: apply subscription $slug failed: $error');
      }
    }
  }

  Future<void> _persistSlugs() async {
    final prefs = await _prefsOrLoad();
    await prefs.setStringList(
      _trainSlugsKey,
      _subscribedSlugs.toList()..sort(),
    );
  }

  void _handleForegroundMessage(RemoteMessage message) {
    final local = _localNotifications;
    if (local == null) return;
    final strings = _strings;
    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        strings.get('app_name');
    final body = message.notification?.body ??
        message.data['body']?.toString() ??
        '';
    final slug = _trainSlugFor(message);
    if (slug != null) {
      unawaited(local.showTrainAlert(
        title: title,
        body: body,
        trainSlug: slug,
      ));
    } else {
      // Announcement-style push without a train: show it on the
      // alerts channel with the `announcement` payload (tap opens
      // the app, never a non-existent train).
      unawaited(local.showAnnouncement(title: title, body: body));
    }
  }

  void _handleOpenedMessage(RemoteMessage message) {
    final payload = _payloadFor(message);
    if (!_openedController.isClosed) {
      _openedController.add(payload);
    }
    // Forward into the local-notification tap stream so the
    // coordinator needs a single navigation listener.
    _localNotifications?.emitTap(payload);
  }

  String? _trainSlugFor(RemoteMessage message) {
    final raw = message.data['train_slug'] ?? message.data['slug'];
    final slug = raw?.toString();
    return (slug == null || slug.isEmpty) ? null : slug;
  }

  String? _payloadFor(RemoteMessage message) {
    final slug = _trainSlugFor(message);
    return slug == null ? null : LocalNotificationService.trainPayload(slug);
  }

  void _setStatus(PushStatus status) {
    _status = status;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _messageSub?.cancel();
    _openedSub?.cancel();
    _tokenSub?.cancel();
    _openedController.close();
    super.dispose();
  }
}

/// FCM background handler. Must be a top-level function.
///
/// Notification messages received while the app is backgrounded or
/// terminated are displayed by the system automatically (into the
/// `delay_alerts` channel configured in AndroidManifest.xml), so
/// this handler only ensures Firebase is initialized in the
/// background isolate. Data-only messages are intentionally not
/// converted into local notifications here: the background isolate
/// has no UI strings or user settings, and delay data must keep its
/// passenger-reported label — data messages surface through the
/// in-app polling fallback next time the app runs.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {
    // Firebase not configured in this build — nothing to do.
  }
}
