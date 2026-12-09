import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../l10n/app_strings.dart';

/// Local (on-device) notifications for Amader Train v2.0.9.
///
/// Used by:
/// * the GPS station alarm (feature B) — "you are near your station";
/// * smart delay / departure alerts (feature K fallback) — shown as
///   real system notifications instead of only an in-app banner;
/// * foreground Firebase push messages (feature K) — FCM does not
///   display foreground messages on Android, so they are re-shown
///   through this service.
///
/// Two Android notification channels are created:
/// * [stationAlarmChannelId] — high-importance alarm notifications;
/// * [delayAlertsChannelId] — train delay / departure alerts. This is
///   also the Firebase default notification channel (see
///   AndroidManifest.xml meta-data), so background pushes land in the
///   same channel the user sees in system settings.
///
/// Payload convention: `train:<slug>` opens that train; anything else
/// (for example `station_alarm:<station-slug>`) is passed through for
/// the coordinator's navigation handler to interpret. Taps are exposed
/// on [onNotificationTap] and through the optional [onTap] callback.
///
/// All methods are safe to call before [init] succeeds: they become
/// no-ops (with a debug log) instead of throwing, so a notification
/// plugin failure can never crash the app.
class LocalNotificationService {
  LocalNotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const String stationAlarmChannelId = 'station_alarms';
  static const String delayAlertsChannelId = 'delay_alerts';

  /// Fixed notification id for the station alarm, so a re-trigger
  /// replaces the previous alarm notification instead of stacking.
  static const int stationAlarmNotificationId = 1001;

  bool _ready = false;
  bool _initializing = false;

  /// Last strings seen by [init]/[ensureChannels]; used for channel
  /// names when a notification is shown.
  AppStrings _strings = const AppStrings('en');

  final StreamController<String?> _tapController =
      StreamController<String?>.broadcast();

  /// Payload of every notification tap while the app is running.
  /// Cold-start taps (app launched by a tap) are available from
  /// [getLaunchPayload] instead.
  Stream<String?> get onNotificationTap => _tapController.stream;

  /// Optional direct tap callback, invoked in addition to
  /// [onNotificationTap]. The coordinator may set either or both.
  void Function(String? payload)? onTap;

  bool get isReady => _ready;

  /// Builds the payload that opens a train detail screen.
  static String trainPayload(String trainSlug) => 'train:$trainSlug';

  /// Extracts the train slug from a payload built by [trainPayload],
  /// or returns null for any other payload.
  static String? trainSlugFromPayload(String? payload) {
    if (payload == null || !payload.startsWith('train:')) return null;
    final slug = payload.substring('train:'.length);
    return slug.isEmpty ? null : slug;
  }

  /// Initializes the plugin and creates the notification channels.
  ///
  /// [strings] localizes the channel names shown in Android system
  /// settings. Call [ensureChannels] again after a language change to
  /// refresh the names (Android updates name/description for an
  /// existing channel id; importance is fixed at first creation).
  ///
  /// Does NOT request the Android 13+ notification permission — call
  /// [requestPermission] from a user action (starting the station
  /// alarm, enabling push) so the system prompt has context.
  Future<bool> init({AppStrings? strings}) async {
    if (_ready) return true;
    if (_initializing) return _ready;
    _initializing = true;
    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const settings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      );
      final ok = await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: _handleResponse,
        onDidReceiveBackgroundNotificationResponse:
            _onBackgroundNotificationResponse,
      );
      _ready = ok ?? false;
      if (_ready) {
        await ensureChannels(strings ?? _strings);
      }
    } catch (error) {
      _ready = false;
      debugPrint('LocalNotificationService.init failed: $error');
    } finally {
      _initializing = false;
    }
    return _ready;
  }

  /// Creates (or refreshes the names of) the two Android channels.
  /// No-op on non-Android platforms.
  Future<void> ensureChannels(AppStrings strings) async {
    _strings = strings;
    if (!_ready) return;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;
    try {
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          stationAlarmChannelId,
          strings.get('notif_channel_station_alarm'),
          description: strings.get('notif_channel_station_alarm_desc'),
          importance: Importance.max,
        ),
      );
      await android.createNotificationChannel(
        AndroidNotificationChannel(
          delayAlertsChannelId,
          strings.get('notif_channel_delay_alerts'),
          description: strings.get('notif_channel_delay_alerts_desc'),
          importance: Importance.high,
        ),
      );
    } catch (error) {
      debugPrint('LocalNotificationService.ensureChannels failed: $error');
    }
  }

  /// Requests the notification permission (Android 13+ runtime
  /// permission; iOS alert/badge/sound). Returns true when
  /// notifications may be shown. On Android versions before 13 this
  /// returns true without a prompt.
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        final granted = await android.requestNotificationsPermission();
        return granted ?? false;
      }
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        final granted = await ios.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
      // Other platforms (desktop/web tests): nothing to request.
      return true;
    } catch (error) {
      debugPrint('LocalNotificationService.requestPermission: $error');
      return false;
    }
  }

  /// Whether notifications are currently enabled for the app, without
  /// prompting. Returns true on platforms that have no such setting.
  Future<bool> areNotificationsEnabled() async {
    if (!_ready) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        return await android.areNotificationsEnabled() ?? false;
      }
      return true;
    } catch (error) {
      debugPrint('LocalNotificationService.areNotificationsEnabled: $error');
      return false;
    }
  }

  /// Shows the GPS station-alarm notification. The payload opens the
  /// train when [trainSlug] is known, otherwise it carries the
  /// station slug as `station_alarm:<slug>`.
  Future<void> showStationAlarm({
    required String title,
    required String body,
    String? trainSlug,
    String? stationSlug,
  }) async {
    final payload = trainSlug != null && trainSlug.isNotEmpty
        ? trainPayload(trainSlug)
        : 'station_alarm:${stationSlug ?? ''}';
    await _show(
      id: stationAlarmNotificationId,
      title: title,
      body: body,
      channelId: stationAlarmChannelId,
      channelNameKey: 'notif_channel_station_alarm',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      payload: payload,
    );
  }

  /// Shows a train delay / departure alert. [body] must already carry
  /// its honesty label (delay alerts are passenger-reported — see
  /// SmartAlertService and the `smart_alert_delay` string). One
  /// notification per train: a newer alert for the same train
  /// replaces the older one.
  Future<void> showTrainAlert({
    required String title,
    required String body,
    required String trainSlug,
  }) async {
    await _show(
      id: 3000 + _stableHash(trainSlug) % 1000,
      title: title,
      body: body,
      channelId: delayAlertsChannelId,
      channelNameKey: 'notif_channel_delay_alerts',
      importance: Importance.high,
      priority: Priority.high,
      payload: trainPayload(trainSlug),
    );
  }

  /// Shows a general announcement (a push without a train). The
  /// payload is `announcement`, which the coordinator's navigation
  /// handler treats as "open the app" rather than a train.
  Future<void> showAnnouncement({
    required String title,
    required String body,
  }) async {
    await _show(
      id: 4000 + _stableHash('$title|$body') % 1000,
      title: title,
      body: body,
      channelId: delayAlertsChannelId,
      channelNameKey: 'notif_channel_delay_alerts',
      importance: Importance.high,
      priority: Priority.high,
      payload: 'announcement',
    );
  }

  /// Shows the GPS auto-stopped notification (v2.18.6): the
  /// train reached its destination and live sharing stopped
  /// itself. Tapping opens the train.
  Future<void> showGpsAutoStopped({
    required String title,
    required String body,
    required String trainSlug,
  }) async {
    await _show(
      id: 5002,
      title: title,
      body: body,
      channelId: delayAlertsChannelId,
      channelNameKey: 'notif_channel_delay_alerts',
      importance: Importance.high,
      priority: Priority.high,
      payload: trainPayload(trainSlug),
    );
  }

  /// Cancels the station-alarm notification, if shown.
  Future<void> cancelStationAlarm() async {
    if (!_ready) return;
    try {
      await _plugin.cancel(stationAlarmNotificationId);
    } catch (error) {
      debugPrint('LocalNotificationService.cancelStationAlarm: $error');
    }
  }

  /// The payload of the notification that launched the app from a
  /// terminated state, or null when the app was not launched by a
  /// notification tap. Call once after [init] during startup.
  Future<String?> getLaunchPayload() async {
    if (!_ready) return null;
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details == null || !details.didNotificationLaunchApp) {
        return null;
      }
      return details.notificationResponse?.payload;
    } catch (error) {
      debugPrint('LocalNotificationService.getLaunchPayload: $error');
      return null;
    }
  }

  /// Forwards a tap that arrived outside this plugin (for example a
  /// Firebase push opened from the system tray) into the same tap
  /// stream, so the coordinator needs only one navigation listener.
  void emitTap(String? payload) {
    _dispatchTap(payload);
  }

  void _handleResponse(NotificationResponse response) {
    _dispatchTap(response.payload);
  }

  void _dispatchTap(String? payload) {
    if (!_tapController.isClosed) {
      _tapController.add(payload);
    }
    onTap?.call(payload);
  }

  Future<void> _show({
    required int id,
    required String title,
    required String body,
    required String channelId,
    required String channelNameKey,
    required Importance importance,
    required Priority priority,
    AndroidNotificationCategory? category,
    String? payload,
  }) async {
    if (!_ready) {
      debugPrint('LocalNotificationService: show before init, skipped.');
      return;
    }
    try {
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          _strings.get(channelNameKey),
          channelDescription: _strings.get('${channelNameKey}_desc'),
          importance: importance,
          priority: priority,
          category: category,
          visibility: NotificationVisibility.public,
          icon: '@mipmap/ic_launcher',
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      );
      await _plugin.show(id, title, body, details, payload: payload);
    } catch (error) {
      debugPrint('LocalNotificationService.show failed: $error');
    }
  }

  bool _tzReady = false;

  /// Schedules a one-shot reminder (v2.15.0 favourite-train
  /// alerts). [when] is device-local time; Asia/Dhaka is used so
  /// reminders stay correct even if the device timezone differs.
  Future<void> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    String? payload,
  }) async {
    if (!_ready) return;
    try {
      if (!_tzReady) {
        tz_data.initializeTimeZones();
        _tzReady = true;
      }
      final dhaka = tz.getLocation('Asia/Dhaka');
      final scheduled = tz.TZDateTime(
          dhaka, when.year, when.month, when.day, when.hour, when.minute);
      if (scheduled.isBefore(tz.TZDateTime.now(dhaka))) return;
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          delayAlertsChannelId,
          _strings.get('notif_channel_delay_alerts'),
          channelDescription: _strings.get('notif_channel_delay_alerts_desc'),
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          icon: '@mipmap/ic_launcher',
          styleInformation: BigTextStyleInformation(body),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      );
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        scheduled,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
    } catch (error) {
      debugPrint('LocalNotificationService.scheduleReminder failed: $error');
    }
  }

  Future<void> cancelReminder(int id) async {
    try {
      await _plugin.cancel(id);
    } catch (_) {}
  }

  /// Small stable string hash (Dart's String.hashCode is not
  /// guaranteed stable across runs, which would break the
  /// replace-per-train notification id behaviour).
  static int _stableHash(String value) {
    var hash = 0;
    for (final unit in value.codeUnits) {
      hash = (hash * 31 + unit) & 0x3fffffff;
    }
    return hash;
  }

  void dispose() {
    _tapController.close();
  }
}

/// Background-isolate tap handler required by
/// flutter_local_notifications. It runs in a separate isolate with no
/// access to app state, so it intentionally does nothing: a tap that
/// cold-starts the app is delivered through
/// [LocalNotificationService.getLaunchPayload] during startup.
@pragma('vm:entry-point')
void _onBackgroundNotificationResponse(NotificationResponse response) {}
