import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:train_tracker_bd/providers/app_state.dart';
import 'package:train_tracker_bd/screens/auth/forgot_password_screen.dart';
import 'package:train_tracker_bd/screens/auth/login_screen.dart';
import 'package:train_tracker_bd/screens/auth/register_screen.dart';
import 'package:train_tracker_bd/screens/home_screen.dart';
import 'package:train_tracker_bd/screens/journey_screen.dart';
import 'package:train_tracker_bd/screens/live_trains_screen.dart';
import 'package:train_tracker_bd/screens/onboarding_screen.dart';
import 'package:train_tracker_bd/screens/profile_screen.dart';
import 'package:train_tracker_bd/screens/radar_screen.dart';
import 'package:train_tracker_bd/screens/search_screen.dart';
import 'package:train_tracker_bd/screens/settings_screen.dart';
import 'package:train_tracker_bd/screens/stations_screen.dart';
import 'package:train_tracker_bd/screens/train_detail_screen.dart';
import 'package:train_tracker_bd/services/alert_service.dart';
import 'package:train_tracker_bd/services/announcement_service.dart';
import 'package:train_tracker_bd/services/api_service.dart';
import 'package:train_tracker_bd/services/audit_service.dart';
import 'package:train_tracker_bd/services/auth_service.dart';
import 'package:train_tracker_bd/services/authz_service.dart';
import 'package:train_tracker_bd/services/chat_service.dart';
import 'package:train_tracker_bd/services/connectivity_service.dart';
import 'package:train_tracker_bd/services/crowding_service.dart';
import 'package:train_tracker_bd/services/diary_service.dart';
import 'package:train_tracker_bd/services/favourite_alerts_service.dart';
import 'package:train_tracker_bd/services/favourites_service.dart';
import 'package:train_tracker_bd/services/feedback_service.dart';
import 'package:train_tracker_bd/services/history_service.dart';
import 'package:train_tracker_bd/services/live_cache_service.dart';
import 'package:train_tracker_bd/services/live_report_store.dart';
import 'package:train_tracker_bd/services/local_data_service.dart';
import 'package:train_tracker_bd/services/local_notification_service.dart';
import 'package:train_tracker_bd/services/location_service.dart';
import 'package:train_tracker_bd/services/lost_found_service.dart';
import 'package:train_tracker_bd/services/notification_settings_service.dart';
import 'package:train_tracker_bd/services/passenger_photo_report_service.dart';
import 'package:train_tracker_bd/services/points_service.dart';
import 'package:train_tracker_bd/services/profile_service.dart';
import 'package:train_tracker_bd/services/push_notification_service.dart';
import 'package:train_tracker_bd/services/rating_service.dart';
import 'package:train_tracker_bd/services/smart_alert_service.dart';
import 'package:train_tracker_bd/services/station_alarm_service.dart';
import 'package:train_tracker_bd/services/train_repository.dart';
import 'package:train_tracker_bd/services/trip_budget_service.dart';
import 'package:train_tracker_bd/services/vote_service.dart';
import 'package:train_tracker_bd/services/weather_service.dart';
import 'package:train_tracker_bd/theme/app_theme.dart';
import 'package:train_tracker_bd/widgets/empty_state.dart';
import 'package:train_tracker_bd/widgets/premium.dart';

/// Premium screenshot harness (v2.13.0). Renders real screens at
/// phone size into test/goldens/*.png for the screenshots PDF and
/// store pack. Skipped unless PREMIUM_SHOTS=1 so CI stays green:
///   PREMIUM_SHOTS=1 flutter test test/premium_screenshots_test.dart --update-goldens
void main() {
  final runShots = Platform.environment['PREMIUM_SHOTS'] == '1';

  late AppState appState;
  late SharedPreferences prefs;
  late TrainRepository repository;
  late LocalDataService local;
  late AuthService auth;
  late String sampleSlug;

  Future<void> loadFonts() async {
    final regular =
        await rootBundle.load('assets/fonts/NotoSansBengali-Regular.ttf');
    final bold = await rootBundle.load('assets/fonts/NotoSansBengali-Bold.ttf');
    final loader = FontLoader('NotoSansBengali')
      ..addFont(Future.value(regular))
      ..addFont(Future.value(bold));
    await loader.load();
    final latinFile = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    if (await latinFile.exists()) {
      final bytes = await latinFile.readAsBytes();
      final latinLoader = FontLoader('Roboto')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await latinLoader.load();
    }
    final emojiFile = File('/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    if (await emojiFile.exists()) {
      final bytes = await emojiFile.readAsBytes();
      final emojiLoader = FontLoader('NotoColorEmoji')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await emojiLoader.load();
    }
    final iconFile = File(
      '${Platform.environment['HOME']}/workspace/flutter-sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (await iconFile.exists()) {
      final bytes = await iconFile.readAsBytes();
      final iconLoader = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await iconLoader.load();
    }
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('bn');
    await initializeDateFormatting('en_US');
    SharedPreferences.setMockInitialValues({});
    await loadFonts();
    appState = await AppState.load();
    local = LocalDataService();
    await local.ensureLoaded();
    prefs = await SharedPreferences.getInstance();
    final liveStore = LiveReportStore(local: local, prefs: prefs);
    await liveStore.load();
    final liveCache = LiveCacheService(prefs: prefs);
    await liveCache.load();
    repository = TrainRepository(
      api: ApiService(dio: Dio()),
      local: local,
      liveStore: liveStore,
      liveCache: liveCache,
    );
    auth = AuthService(repository);
    final trains = await local.searchTrains();
    sampleSlug = trains
        .firstWhere(
          (t) => t.scheduleAvailable,
          orElse: () => trains.first,
        )
        .slug;
  });

  Widget harness(Widget screen) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: appState),
        Provider<ApiService>.value(value: repository),
        Provider<TrainRepository>.value(value: repository),
        Provider<LocalDataService>.value(value: local),
        ChangeNotifierProvider<LiveReportStore>.value(
          value: LiveReportStore(
            local: local,
            prefs: prefs,
          ),
        ),
        Provider<LiveCacheService>.value(
          value: LiveCacheService(prefs: prefs),
        ),
        ChangeNotifierProvider<ConnectivityService>.value(
          value: ConnectivityService(),
        ),
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<AuthZService>.value(
          value: AuthZService(auth),
        ),
        Provider<LocationService>(create: (_) => LocationService()),
        ChangeNotifierProvider<AlertService>.value(
          value: AlertService(prefs: prefs),
        ),
        ChangeNotifierProvider<VoteService>.value(
          value: VoteService(prefs: prefs),
        ),
        ChangeNotifierProvider<FavouritesService>.value(
          value: FavouritesService(prefs: prefs),
        ),
        Provider<FavouriteAlertsService>.value(
          value: FavouriteAlertsService(
            notifications: LocalNotificationService(),
            favourites: FavouritesService(prefs: prefs),
            data: LocalDataService(),
          ),
        ),
        ChangeNotifierProvider<ChatService>.value(
          value: ChatService(prefs: prefs),
        ),
        ChangeNotifierProvider<LostFoundService>.value(
          value: LostFoundService(prefs: prefs),
        ),
        ChangeNotifierProvider<CrowdingService>.value(
          value: CrowdingService(prefs: prefs),
        ),
        ChangeNotifierProvider<ProfileService>.value(
          value: ProfileService(prefs: prefs),
        ),
        ChangeNotifierProvider<RatingService>.value(
          value: RatingService(prefs: prefs),
        ),
        ChangeNotifierProvider<PointsService>.value(
          value: PointsService(prefs: prefs),
        ),
        ChangeNotifierProvider<FeedbackService>.value(
          value: FeedbackService(prefs: prefs),
        ),
        ChangeNotifierProvider<AnnouncementService>.value(
          value: AnnouncementService(prefs: prefs),
        ),
        ChangeNotifierProvider<AuditService>.value(
          value: AuditService(prefs: prefs),
        ),
        ChangeNotifierProvider<HistoryService>.value(
          value: HistoryService(prefs: prefs),
        ),
        ChangeNotifierProvider<NotificationSettingsService>.value(
          value: NotificationSettingsService(prefs: prefs),
        ),
        ChangeNotifierProvider<TripBudgetService>.value(
          value: TripBudgetService(prefs: prefs),
        ),
        ChangeNotifierProvider<DiaryService>.value(
          value: DiaryService(prefs: prefs),
        ),
        ChangeNotifierProvider<SmartAlertService>.value(
          value: SmartAlertService(prefs: prefs),
        ),
        Provider<WeatherService>.value(
          value: WeatherService(prefs: prefs),
        ),
        Provider<LocalNotificationService>.value(
          value: LocalNotificationService(),
        ),
        ChangeNotifierProvider<StationAlarmService>.value(
          value: StationAlarmService(
            prefs: prefs,
            notifications: LocalNotificationService(),
            stringsProvider: () => appState.strings,
          ),
        ),
        ChangeNotifierProvider<PushNotificationService>.value(
          value: PushNotificationService(
            prefs: prefs,
            localNotifications: LocalNotificationService(),
            stringsProvider: () => appState.strings,
          ),
        ),
        ChangeNotifierProvider<PassengerPhotoReportService>.value(
          value: PassengerPhotoReportService(
            prefs: prefs,
            api: repository,
          ),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark.copyWith(
          textTheme: AppTheme.dark.textTheme.apply(
            fontFamilyFallback: const ['Roboto', 'NotoColorEmoji'],
          ),
          appBarTheme: AppTheme.dark.appBarTheme.copyWith(
            titleTextStyle: AppTheme.dark.appBarTheme.titleTextStyle
                ?.copyWith(
              fontFamilyFallback: const ['Roboto', 'NotoColorEmoji'],
            ),
          ),
        ),
        home: screen,
      ),
    );
  }

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget screen, {
    Duration settle = const Duration(milliseconds: 900),
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness(screen));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump(settle);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(milliseconds: 700));
    // ignore: avoid_print
    print('PROBE $name skeleton=${find.byType(SkeletonTrainList).evaluate().length} '
        'empty=${find.byType(EmptyState).evaluate().length} '
        'listviews=${find.byType(ListView).evaluate().length} '
        'cards=${find.byType(PremiumCard).evaluate().length}');
    final ex = tester.takeException();
    if (ex != null) {
      // ignore: avoid_print
      print('SHOT $name exception: $ex');
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('premium screenshots', (tester) async {
    await shoot(tester, '01-onboarding', const OnboardingScreen());
    await shoot(tester, '02-home', const HomeScreen());
    await shoot(
      tester,
      '03-live-trains',
      const LiveTrainsScreen(),
      settle: const Duration(seconds: 3),
    );
    await shoot(tester, '04-search', const SearchScreen());
    await shoot(
      tester,
      '05-train-detail',
      TrainDetailScreen(slug: sampleSlug),
      settle: const Duration(seconds: 2),
    );
    await shoot(
      tester,
      '06-journey',
      JourneyScreen(slug: sampleSlug),
      settle: const Duration(seconds: 2),
    );
    await shoot(
      tester,
      '07-radar',
      const RadarScreen(),
      settle: const Duration(seconds: 2),
    );
    await shoot(tester, '08-stations', const StationsScreen());
    await shoot(tester, '09-profile', const ProfileScreen());
    await shoot(tester, '10-login', const LoginScreen());
    await shoot(tester, '11-register', const RegisterScreen());
    await shoot(tester, '12-forgot-password', const ForgotPasswordScreen());
    await shoot(tester, '13-settings', const SettingsScreen());
  }, skip: !runShots);
}
