import 'dart:async';

import 'package:flutter/material.dart';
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
import 'services/crowding_service.dart';
import 'services/favourites_service.dart';
import 'services/feedback_service.dart';
import 'services/history_service.dart';
import 'services/live_report_store.dart';
import 'services/local_data_service.dart';
import 'services/location_service.dart';
import 'services/lost_found_service.dart';
import 'services/notification_settings_service.dart';
import 'services/points_service.dart';
import 'services/profile_service.dart';
import 'services/rating_service.dart';
import 'services/train_repository.dart';
import 'services/vote_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final appState = await AppState.load();
  final local = LocalDataService();
  await local.ensureLoaded();
  final liveStore = LiveReportStore(local: local, prefs: prefs);
  await liveStore.load();
  final repository = await TrainRepository.create(
    local: local,
    liveStore: liveStore,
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
  final feedback = FeedbackService(prefs: prefs);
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
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<AuthZService>.value(value: authz),
        ChangeNotifierProvider<AdminService>.value(value: admin),
        Provider<LocationService>(create: (_) => LocationService()),
        ChangeNotifierProvider<AlertService>.value(value: alerts),
        ChangeNotifierProvider<VoteService>.value(value: votes),
        ChangeNotifierProvider<FavouritesService>.value(value: favourites),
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
      ],
      child: const TrainTrackerApp(),
    ),
  );
}
