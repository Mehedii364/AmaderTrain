import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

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
import 'screens/feedback_screen.dart';
import 'screens/help_faq_screen.dart';
import 'screens/history_screen.dart';
import 'screens/home_screen.dart';
import 'screens/journey_screen.dart';
import 'screens/kids_corner_screen.dart';
import 'screens/leaderboard_screen.dart';
import 'screens/live_map_screen.dart';
import 'screens/live_trains_screen.dart';
import 'screens/lost_found_screen.dart';
import 'screens/main_shell.dart';
import 'screens/my_ratings_screen.dart';
import 'screens/my_reports_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/radar_screen.dart';
import 'screens/rail_safety_screen.dart';
import 'screens/ride_3d_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/share_location_screen.dart';
import 'screens/shop_screen.dart';
import 'screens/station_board_screen.dart';
import 'screens/stations_screen.dart';
import 'screens/train_detail_screen.dart';

/// Amader Train — original design in deep forest green, warm ivory
/// and gold (the BANGLADESH UNDISCOVERED palette).
class TrainTrackerApp extends StatelessWidget {
  const TrainTrackerApp({super.key});

  static const Color forestGreen = Color(0xFF1B4332);
  static const Color forestGreenDark = Color(0xFF081C15);
  static const Color ivory = Color(0xFFFAF6EF);
  static const Color gold = Color(0xFFC9A227);

  static final ThemeData lightTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: forestGreen,
      brightness: Brightness.light,
    ),
    scaffoldBackgroundColor: ivory,
    appBarTheme: const AppBarTheme(
      backgroundColor: forestGreen,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    // Premium polish (v2.0.7): soft rounded cards with gentle
    // shadow, pill buttons and chips in the brand palette.
    cardTheme: CardTheme(
      color: Colors.white,
      elevation: 1.5,
      shadowColor: forestGreen.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      margin: const EdgeInsets.symmetric(vertical: 4),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      filled: true,
      fillColor: Colors.white,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: gold,
      foregroundColor: Colors.black87,
    ),
  );

  static final ThemeData darkTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: forestGreen,
      brightness: Brightness.dark,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: forestGreenDark,
      foregroundColor: Colors.white,
      elevation: 0,
    ),
    cardTheme: CardTheme(
      elevation: 1.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      margin: const EdgeInsets.symmetric(vertical: 4),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    return MaterialApp(
      title: appState.strings.appName,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: appState.themeMode,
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
            return MaterialPageRoute(
              builder: (_) => const FeedbackScreen(),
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
