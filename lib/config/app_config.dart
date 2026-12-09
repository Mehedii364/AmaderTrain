/// App-wide configuration.
///
/// The API base URL comes from `--dart-define=API_BASE_URL=...` at build
/// time. The default value is a placeholder and must be replaced with the
/// real backend host before release.
class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://amadertrain.site.je',
  );

  /// How often the live map refreshes markers from the API.
  static const Duration liveRefreshInterval = Duration(seconds: 60);

  /// Legacy share-screen refresh interval (pre-session builds). The
  /// passenger GPS session uses [passengerGpsInterval]; this constant
  /// is kept so older call sites keep compiling.
  static const Duration shareRefreshInterval = Duration(seconds: 30);

  /// How often an active passenger GPS session publishes a fresh
  /// position while sharing is on. The session runs in the
  /// background behind a visible foreground-service notification
  /// (consent sheet says so); each report still expires after
  /// [liveReportTtl], so a missed publish never leaves a stale dot.
  static const Duration passengerGpsInterval = Duration(seconds: 45);

  /// Realtime Database URL override (`--dart-define=FIREBASE_DATABASE_URL=...`).
  /// Empty (the default) uses the URL from google-services.json once
  /// RTDB is enabled in the Firebase Console and the file is
  /// re-downloaded; until then the RTDB path stays off and the PHP
  /// API alone carries live reports (the app never breaks on it).
  static const String firebaseDatabaseUrl = String.fromEnvironment(
    'FIREBASE_DATABASE_URL',
    defaultValue: '',
  );

  /// Timeout for one RTDB write. The PHP path is independent: an
  /// RTDB timeout never blocks or fails a share.
  static const Duration rtdbWriteTimeout = Duration(seconds: 8);

  /// Server-side live report lifetime (reports expire 10 minutes after
  /// they are reported). The client also filters expired reports.
  static const Duration liveReportTtl = Duration(minutes: 10);

  static const String appName = 'আমাদের ট্রেন 🚆';
  static const String appVersion = '2.18.6';

  /// Default map centre (Dhaka, Bangladesh) shown before any live data.
  static const double defaultMapLat = 23.8103;
  static const double defaultMapLng = 90.4125;
  static const double defaultMapZoom = 7;
}
