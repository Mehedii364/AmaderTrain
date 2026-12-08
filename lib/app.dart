import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'models/feedback.dart';
import 'providers/app_state.dart';
import 'screens/about_screen.dart';
import 'screens/admin_panel_screen.dart';
import 'screens/alerts_screen.dart';
import 'screens/auth/forgot_password_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/register_screen.dart';
import 'screens/chat_screen.dart';
import 'screens/chats_list_screen.dart';
import 'screens/delay_history_screen.dart';
import 'screens/diary_screen.dart';
import 'screens/eid_special_screen.dart';
import 'screens/emergency_screen.dart';
import 'screens/favourites_screen.dart';
import 'screens/experiences_screen.dart';
import 'screens/passenger_diary_screen.dart';
import 'screens/route_planner_screen.dart';
import 'screens/fast_ticket_screen.dart';
import 'screens/feedback_screen.dart';
import 'screens/help_faq_screen.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'screens/journey_feel_screen.dart';
import 'screens/demo_video_screen.dart';
import 'screens/journey_screen.dart';
import 'screens/kids_corner_screen.dart';
import 'screens/leaderboard_screen.dart';
import 'screens/live_map_screen.dart';
import 'screens/live_trains_screen.dart';
import 'screens/lost_found_screen.dart';
import 'screens/main_shell.dart';
import 'screens/my_ratings_screen.dart';
import 'screens/my_reports_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/radar_screen.dart';
import 'screens/rail_safety_screen.dart';
import 'screens/ride_3d_screen.dart';
import 'screens/ride_3d_web_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/share_location_screen.dart';
import 'screens/shop_screen.dart';
import 'screens/station_board_screen.dart';
import 'screens/stations_screen.dart';
import 'screens/trust_screen.dart';
import 'screens/train_detail_screen.dart';
import 'theme/app_theme.dart';

/// Amader Train — original design in deep forest green, warm ivory
/// and gold (the BANGLADESH UNDISCOVERED palette).
class TrainTrackerApp extends StatelessWidget {
  const TrainTrackerApp({super.key});

  // Premium design system (v2.13.0) lives in theme/app_theme.dart:
  // deep green + gold, Noto Sans Bengali, soft radii and shadows.
  static ThemeData get lightTheme => AppTheme.light;
  static ThemeData get darkTheme => AppTheme.dark;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    return MaterialApp(
      title: appState.strings.appName,
      theme: AppTheme.lightWith(appState.accentName),
      darkTheme: AppTheme.darkWith(appState.accentName),
      themeMode: appState.themeMode,
      scrollBehavior: const PremiumScrollBehavior(),
      locale: appState.locale,
      supportedLocales: const [Locale('en'), Locale('bn')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      initialRoute: '/',
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case '/':
            return MaterialPageRoute(
              builder: (_) => const MainShell(),
              settings: settings,
            );
          case '/home':
            return MaterialPageRoute(
              builder: (_) => const HomeScreen(),
              settings: settings,
            );
          case '/live-trains':
            return MaterialPageRoute(
              builder: (_) => const LiveTrainsScreen(),
              settings: settings,
            );
          case '/radar':
            return MaterialPageRoute(
              builder: (_) => const RadarScreen(),
              settings: settings,
            );
          case '/chats':
            return MaterialPageRoute(
              builder: (_) => const ChatsListScreen(),
              settings: settings,
            );
          case '/search':
            // Argument 'voice' auto-starts Bangla voice search.
            final voice = settings.arguments == 'voice';
            return MaterialPageRoute(
              builder: (_) => SearchScreen(autoVoice: voice),
              settings: settings,
            );
          case '/emergency':
            return MaterialPageRoute(
              builder: (_) => const EmergencyScreen(),
              settings: settings,
            );
          case '/kids':
            return MaterialPageRoute(
              builder: (_) => const KidsCornerScreen(),
              settings: settings,
            );
          case '/diary':
            return MaterialPageRoute(
              builder: (_) => const DiaryScreen(),
              settings: settings,
            );
          case '/eid-special':
            return MaterialPageRoute(
              builder: (_) => const EidSpecialScreen(),
              settings: settings,
            );
          case '/stations':
            return MaterialPageRoute(
              builder: (_) => const StationsScreen(),
              settings: settings,
            );
          case '/live-map':
            return MaterialPageRoute(
              builder: (_) => const LiveMapScreen(),
              settings: settings,
            );
          case '/share':
            final slug = settings.arguments as String?;
            return MaterialPageRoute(
              builder: (_) => ShareLocationScreen(initialTrainSlug: slug),
              settings: settings,
            );
          case '/train':
            final slug = settings.arguments as String;
            return MaterialPageRoute(
              builder: (_) => TrainDetailScreen(slug: slug),
              settings: settings,
            );
          case '/station-board':
            final slug = settings.arguments as String;
            return MaterialPageRoute(
              builder: (_) => StationBoardScreen(slug: slug),
              settings: settings,
            );
          case '/journey':
            final slug = settings.arguments as String;
            return MaterialPageRoute(
              builder: (_) => JourneyScreen(slug: slug),
              settings: settings,
            );
          case '/ride-3d':
            final slug = settings.arguments as String;
            return MaterialPageRoute(
              builder: (_) => Ride3DScreen(slug: slug),
              settings: settings,
            );
          case '/ride-3d-web':
            final slug = settings.arguments as String;
            return MaterialPageRoute(
              builder: (_) => Ride3DWebScreen(slug: slug),
              settings: settings,
            );
          case '/journey-feel':
            final slug = settings.arguments as String;
            return MaterialPageRoute(
              builder: (_) => JourneyFeelScreen(slug: slug),
              settings: settings,
            );
          case '/demo-video':
            return MaterialPageRoute(
              builder: (_) => const DemoVideoScreen(),
              settings: settings,
            );
          case '/safety':
            return MaterialPageRoute(
              builder: (_) => const RailSafetyScreen(),
              settings: settings,
            );
          case '/alerts':
            final slug = settings.arguments as String?;
            return MaterialPageRoute(
              builder: (_) => AlertsScreen(trainSlug: slug),
              settings: settings,
            );
          case '/favourites':
            return MaterialPageRoute(
              builder: (_) => const FavouritesScreen(),
              settings: settings,
            );
          case '/shop':
            return MaterialPageRoute(
              builder: (_) => const ShopScreen(),
              settings: settings,
            );
          case '/about':
            return MaterialPageRoute(
              builder: (_) => const AboutScreen(),
              settings: settings,
            );
          case '/trust':
            return MaterialPageRoute(
              builder: (_) => const TrustScreen(),
              settings: settings,
            );
          case '/chat':
            final args = settings.arguments as Map<String, String?>?;
            return MaterialPageRoute(
              builder: (_) => ChatScreen(
                channelId: args?['channelId'] ?? 'general',
                title: args?['title'],
              ),
              settings: settings,
            );
          case '/lost-found':
            final slug = settings.arguments as String?;
            return MaterialPageRoute(
              builder: (_) => LostFoundScreen(trainSlug: slug),
              settings: settings,
            );
          case '/delay-history':
            final slug = settings.arguments as String;
            return MaterialPageRoute(
              builder: (_) => DelayHistoryScreen(slug: slug),
              settings: settings,
            );
          case '/profile':
            return MaterialPageRoute(
              builder: (_) => const ProfileScreen(),
              settings: settings,
            );
          case '/history':
            return MaterialPageRoute(
              builder: (_) => const HistoryScreen(),
              settings: settings,
            );
          case '/my-reports':
            return MaterialPageRoute(
              builder: (_) => const MyReportsScreen(),
              settings: settings,
            );
          case '/my-ratings':
            return MaterialPageRoute(
              builder: (_) => const MyRatingsScreen(),
              settings: settings,
            );
          case '/help':
            return MaterialPageRoute(
              builder: (_) => const HelpFaqScreen(),
              settings: settings,
            );
          case '/feedback':
            final args = settings.arguments as Map<String, String?>?;
            return MaterialPageRoute(
              builder: (_) => FeedbackScreen(
                initialText: args?['prefill'],
                initialKind: args?['kind'] == 'problem'
                    ? FeedbackKind.problem
                    : null,
              ),
              settings: settings,
            );
          case '/route-planner':
            return MaterialPageRoute(
              builder: (_) => const RoutePlannerScreen(),
              settings: settings,
            );
          case '/fast-ticket':
            return MaterialPageRoute(
              builder: (_) => const FastTicketScreen(),
              settings: settings,
            );
          case '/passenger-diary':
            return MaterialPageRoute(
              builder: (_) => const PassengerDiaryScreen(),
              settings: settings,
            );
          case '/experiences':
            return MaterialPageRoute(
              builder: (_) => const ExperiencesScreen(),
              settings: settings,
            );
          case '/leaderboard':
            return MaterialPageRoute(
              builder: (_) => const LeaderboardScreen(),
              settings: settings,
            );
          case '/admin':
            return MaterialPageRoute(
              builder: (_) => const AdminPanelScreen(),
              settings: settings,
            );
          case '/login':
            return MaterialPageRoute(
              builder: (_) => const LoginScreen(),
              settings: settings,
            );
          case '/register':
            return MaterialPageRoute(
              builder: (_) => const RegisterScreen(),
              settings: settings,
            );
          case '/forgot-password':
            return MaterialPageRoute(
              builder: (_) => const ForgotPasswordScreen(),
              settings: settings,
            );
          case '/onboarding':
            return MaterialPageRoute(
              builder: (_) => const OnboardingScreen(),
              settings: settings,
              fullscreenDialog: true,
            );
          case '/settings':
            return MaterialPageRoute(
              builder: (_) => const SettingsScreen(),
              settings: settings,
            );
          default:
            return MaterialPageRoute(
              builder: (_) => const HomeScreen(),
              settings: settings,
            );
        }
      },
    );
  }
}
