import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import 'favourites_service.dart';
import 'local_data_service.dart';
import 'local_notification_service.dart';

/// Favourite-train departure alerts (v2.15.0).
///
/// When enabled, schedules a local reminder 30 minutes before
/// each favourite train's origin departure for the next 7 days,
/// skipping the train's weekly off-day when the data provides
/// one. Times are timetable times (labelled in the notification).
class FavouriteAlertsService {
  FavouriteAlertsService({
    required LocalNotificationService notifications,
    required FavouritesService favourites,
    required LocalDataService data,
  })  : _notifications = notifications,
        _favourites = favourites,
        _data = data;

  final LocalNotificationService _notifications;
  final FavouritesService _favourites;
  final LocalDataService _data;

  static const String _enabledKey = 'fav_alerts_enabled';
  static const int _idBase = 5000;
  static const int _maxIds = 200;

  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? false;
  }

  Future<void> setEnabled(bool enabled, AppStrings strings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
    if (enabled) {
      await refresh(strings);
    } else {
      await _cancelAll();
    }
  }

  Future<void> _cancelAll() async {
    for (var i = 0; i < _maxIds; i++) {
      await _notifications.cancelReminder(_idBase + i);
    }
  }

  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday'
  ];

  /// Re-schedules reminders from the current favourites.
  Future<void> refresh(AppStrings strings) async {
    if (!await isEnabled()) return;
    await _cancelAll();
    final data = _data;
    await data.ensureLoaded();
    var id = _idBase;
    final now = DateTime.now();
    for (final slug in _favourites.trainSlugs) {
      final train = data.trainBySlug(slug);
      if (train == null) continue;
      final stops = data.stopsForTrain(train.id);
      if (stops.isEmpty) continue;
      final first = stops.first;
      final dep = first.departureTime ?? first.arrivalTime;
      if (dep == null) continue;
      final parts = dep.split(':');
      if (parts.length < 2) continue;
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h == null || m == null) continue;
      for (var day = 0; day < 7 && id < _idBase + _maxIds; day++) {
        final date = DateTime(now.year, now.month, now.day + day);
        if (train.offDay != null &&
            train.offDay!.isNotEmpty &&
            _weekdays[date.weekday - 1] == train.offDay) {
          continue;
        }
        final departAt = DateTime(date.year, date.month, date.day, h, m);
        final remindAt = departAt.subtract(const Duration(minutes: 30));
        if (remindAt.isBefore(now)) continue;
        final name = strings.language == 'bn' && train.nameBn.isNotEmpty
            ? train.nameBn
            : train.nameEn;
        await _notifications.scheduleReminder(
          id: id++,
          title: strings.get('fav_alert_title'),
          body: strings.get('fav_alert_body', {
            'train': '${train.trainNumber} $name',
            'time': dep,
            'station': first.station.nameBn,
          }),
          when: remindAt,
          payload: 'train:${train.slug}',
        );
      }
    }
  }
}
