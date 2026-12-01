import 'package:shared_preferences/shared_preferences.dart';

/// Wipes all locally stored personal/community data on this device.
///
/// Used by "Delete my account": after the server deletes the account,
/// the client removes every local trace (profile, points, history,
/// favourites, chat, votes, ratings, crowding, Lost & Found, alerts,
/// feedback, announcements, audit log, notification settings, device
/// id). The auth session cookie is cleared separately by logout().
///
/// Keys are matched by prefix so future features only need to add
/// their prefix here.
class LocalDataWipe {
  LocalDataWipe._();

  static const List<String> _prefixes = [
    'user_profile',
    'points_',
    'search_history',
    'trip_history',
    'favourite_',
    'chat_',
    'station_votes',
    'journey_ratings',
    'crowd_reports',
    'lost_found_',
    'station_alerts',
    'alert_events',
    'delay_observations',
    'feedback_items',
    'announcements',
    'audit_log',
    'notification_settings',
    'anonymous_device_id',
    'gps_consent',
  ];

  static Future<void> wipe(SharedPreferences prefs) async {
    final keys = prefs.getKeys().toList();
    for (final key in keys) {
      if (_prefixes.any((prefix) => key.startsWith(prefix))) {
        await prefs.remove(key);
      }
    }
  }
}
