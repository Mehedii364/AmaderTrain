/// App-wide configuration.
///
/// The API base URL comes from `--dart-define=API_BASE_URL=...` at build
/// time. The default value is a placeholder and must be replaced with the
/// real backend host before release.
class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://train-api.example.com',
  );

  /// How often the live map refreshes markers from the API.
  static const Duration liveRefreshInterval = Duration(seconds: 60);

  /// How often an active share refreshes while the share screen is open.
  /// Never more often than this; sharing stops when the user leaves the
  /// screen. No background location tracking in Phase 1.
  static const Duration shareRefreshInterval = Duration(seconds: 30);

  /// Server-side live report lifetime (reports expire 10 minutes after
  /// they are reported). The client also filters expired reports.
  static const Duration liveReportTtl = Duration(minutes: 10);

  static const String appName = 'আমাদের ট্রেন 🚆';
  static const String appVersion = '2.0.4';

  /// Default map centre (Dhaka, Bangladesh) shown before any live data.
  static const double defaultMapLat = 23.8103;
  static const double defaultMapLng = 90.4125;
  static const double defaultMapZoom = 7;
}
