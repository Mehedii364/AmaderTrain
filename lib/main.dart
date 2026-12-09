import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'providers/app_state.dart';
import 'services/admin_service.dart';
import 'services/alert_service.dart';
import 'services/announcement_service.dart';
import 'services/api_service.dart';
import 'services/audit_service.dart';
import 'services/auth_service.dart';
import 'services/authz_service.dart';
import 'services/chat_service.dart';
import 'services/connectivity_service.dart';
import 'services/crowding_service.dart';
import 'services/diary_service.dart';
import 'services/favourite_alerts_service.dart';
import 'services/favourites_service.dart';
import 'services/feedback_service.dart';
import 'services/history_service.dart';
import 'services/home_widget_service.dart';
import 'services/live_cache_service.dart';
import 'services/live_report_store.dart';
import 'services/local_data_service.dart';
import 'services/local_notification_service.dart';
import 'services/location_service.dart';
import 'services/lost_found_service.dart';
import 'services/notification_settings_service.dart';
import 'services/points_service.dart';
import 'services/profile_service.dart';
import 'services/push_notification_service.dart';
import 'services/rating_service.dart';
import 'services/smart_alert_service.dart';
import 'services/station_alarm_service.dart';
import 'services/passenger_gps_service.dart';
import 'services/passenger_photo_report_service.dart';
import 'services/train_repository.dart';
import 'services/trip_budget_service.dart';
import 'services/vote_service.dart';
import 'services/weather_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Bangla month names / AM-PM for DateFormat in bn mode.
  await initializeDateFormatting('bn');
  await initializeDateFormatting('en_US');
  final prefs = await SharedPreferences.getInstance();
  final appState = await AppState.load();
  final local = LocalDataService();
  await local.ensureLoaded();
  // Home-screen widget: register background callback + refresh the
  // next-train snapshot. Unawaited so startup is never blocked.
  unawaited(HomeWidgetService(local).init());
  final liveStore = LiveReportStore(local: local, prefs: prefs);
  await liveStore.load();
  final liveCache = LiveCacheService(prefs: prefs);
  await liveCache.load();
  final connectivity = ConnectivityService()..start();
  final repository = await TrainRepository.create(
    local: local,
    liveStore: liveStore,
    liveCache: liveCache,
  );
  // Passenger GPS session (Phase গ): consent-based "আমি ট্রেনে
  // আছি" sharing with a dual PHP + Firebase RTDB path. RTDB sync
  // starts after push init below (shared Firebase app); until
  // RTDB is enabled in the console it stays in PHP-only mode.
  final locationService = LocationService();
  final passengerGps = PassengerGpsService(
    api: repository,
    location: locationService,
    store: liveStore,
    local: local,
    prefs: prefs,
    connectivity: connectivity,
  );
  final auth = AuthService(repository);
  unawaited(auth.checkSession());
  final authz = AuthZService(auth);
  final alerts = AlertService(prefs: prefs);
  await alerts.load();
  final votes = VoteService(prefs: prefs);
  await votes.load();
  final favourites = FavouritesService(prefs: prefs);
  await favourites.load();
  final chat = ChatService(prefs: prefs);
  await chat.load();
  final lostFound = LostFoundService(prefs: prefs);
  await lostFound.load();
  final crowding = CrowdingService(prefs: prefs);
  await crowding.load();
  final profile = ProfileService(prefs: prefs);
  await profile.load();
  final ratings = RatingService(prefs: prefs);
  await ratings.load();
  final points = PointsService(prefs: prefs);
  await points.load();
  // Admin points are unlimited: the server flags admins in the user
  // payload (points_unlimited); mirror it locally for display and
  // gating. The server remains the authority.
  void syncPointsUnlimited() =>
      points.setUnlimited(auth.user?.hasUnlimitedPoints ?? false);
  auth.addListener(syncPointsUnlimited);
  syncPointsUnlimited();
  final feedback = FeedbackService(prefs: prefs, api: repository);
  await feedback.load();
  final announcements = AnnouncementService(prefs: prefs);
  await announcements.load();
  final audit = AuditService(prefs: prefs);
  await audit.load();
  final history = HistoryService(prefs: prefs);
  await history.load();
  final notificationSettings = NotificationSettingsService(prefs: prefs);
  await notificationSettings.load();
  final admin = AdminService(repository, authz, prefs: prefs);
  await admin.load();
  final budgets = TripBudgetService(prefs: prefs);
  await budgets.load();
  final diary = DiaryService(prefs: prefs);
  await diary.load();
  final smartAlerts = SmartAlertService(prefs: prefs);
  await smartAlerts.load();
  final weather = WeatherService(prefs: prefs);
  // v2.0.9: local notifications + GPS station alarm + push (guarded
  // Firebase init — the app runs normally without google-services.json;
  // push activates after FIREBASE-SETUP-BANGLA.md + rebuild).
  final localNotifications = LocalNotificationService();
  await localNotifications.init(strings: appState.strings);
  // GPS auto-stop notice (v2.18.6): when sharing stops itself
  // at the destination, tell the passenger with a local
  // notification (the share screen / live map banner is the
  // in-app half of the same signal).
  passengerGps.onAutoStopped = (slug) {
    unawaited(localNotifications.showGpsAutoStopped(
      title: appState.strings.get('gps_auto_stopped_title'),
      body: appState.strings.get('gps_auto_stopped_body'),
      trainSlug: slug,
    ));
  };
  appState.addListener(
    () => localNotifications.ensureChannels(appState.strings),
  );
  final stationAlarm = StationAlarmService(
    prefs: prefs,
    notifications: localNotifications,
    stringsProvider: () => appState.strings,
  );
  await stationAlarm.load();
  final push = PushNotificationService(
    prefs: prefs,
    localNotifications: localNotifications,
    stringsProvider: () => appState.strings,
  );
  await push.init(requestPermissionOnInit: false);
  unawaited(passengerGps.startRtdbSync());
  // v2.0.9: passenger photo reports (moderated server-side).
  final photoReports =
      PassengerPhotoReportService(prefs: prefs, api: repository);
  await photoReports.load();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: appState),
        // TrainRepository IS an ApiService (offline-first), so existing
        // screens keep reading ApiService unchanged.
        Provider<ApiService>.value(value: repository),
        Provider<TrainRepository>.value(value: repository),
        Provider<LocalDataService>.value(value: local),
        ChangeNotifierProvider<LiveReportStore>.value(value: liveStore),
        Provider<LiveCacheService>.value(value: liveCache),
        ChangeNotifierProvider<ConnectivityService>.value(
          value: connectivity,
        ),
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<AuthZService>.value(value: authz),
        ChangeNotifierProvider<AdminService>.value(value: admin),
        Provider<LocationService>.value(value: locationService),
        ChangeNotifierProvider<PassengerGpsService>.value(
          value: passengerGps,
        ),
        ChangeNotifierProvider<AlertService>.value(value: alerts),
        ChangeNotifierProvider<VoteService>.value(value: votes),
        ChangeNotifierProvider<FavouritesService>.value(value: favourites),
        Provider<FavouriteAlertsService>.value(
          value: FavouriteAlertsService(
              notifications: localNotifications,
              favourites: favourites,
              data: local),
        ),
        ChangeNotifierProvider<ChatService>.value(value: chat),
        ChangeNotifierProvider<LostFoundService>.value(value: lostFound),
        ChangeNotifierProvider<CrowdingService>.value(value: crowding),
        ChangeNotifierProvider<ProfileService>.value(value: profile),
        ChangeNotifierProvider<RatingService>.value(value: ratings),
        ChangeNotifierProvider<PointsService>.value(value: points),
        ChangeNotifierProvider<FeedbackService>.value(value: feedback),
        ChangeNotifierProvider<AnnouncementService>.value(
          value: announcements,
        ),
        ChangeNotifierProvider<AuditService>.value(value: audit),
        ChangeNotifierProvider<HistoryService>.value(value: history),
        ChangeNotifierProvider<NotificationSettingsService>.value(
          value: notificationSettings,
        ),
        ChangeNotifierProvider<TripBudgetService>.value(value: budgets),
        ChangeNotifierProvider<DiaryService>.value(value: diary),
        ChangeNotifierProvider<SmartAlertService>.value(
          value: smartAlerts,
        ),
        Provider<WeatherService>.value(value: weather),
        Provider<LocalNotificationService>.value(
          value: localNotifications,
        ),
        ChangeNotifierProvider<StationAlarmService>.value(
          value: stationAlarm,
        ),
        ChangeNotifierProvider<PushNotificationService>.value(
          value: push,
        ),
        ChangeNotifierProvider<PassengerPhotoReportService>.value(
          value: photoReports,
        ),
      ],
      child: const TrainTrackerApp(),
    ),
  );
}
