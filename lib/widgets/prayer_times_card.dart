import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/app_state.dart';
import '../services/location_service.dart';
import '../services/prayer_times.dart';

/// Prayer times card — "নামাজের সময়".
///
/// Times are calculated on-device from solar astronomy (Fajr/Isha
/// 18°, Asr Hanafi — stated in the small print). Uses the device
/// location only when permission is already granted; otherwise
/// Dhaka coordinates with an honest label. Shows today's five
/// prayers, the next-prayer countdown, and an optional in-app
/// reminder (fires while the app is open).
class PrayerTimesCard extends StatefulWidget {
  const PrayerTimesCard({super.key});

  @override
  State<PrayerTimesCard> createState() => _PrayerTimesCardState();
}

class _PrayerTimesCardState extends State<PrayerTimesCard> {
  static const double _dhakaLat = 23.8103;
  static const double _dhakaLng = 90.4125;
  static const String _reminderKey = 'prayer_reminder_enabled';
  static const String _remindedKey = 'prayer_reminded_last';

  double _lat = _dhakaLat;
  double _lng = _dhakaLng;
  bool _usingDeviceLocation = false;
  bool _reminderEnabled = false;
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadLocation();
    _loadReminder();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      _maybeRemind();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _loadLocation() async {
    try {
      final location = context.read<LocationService>();
      if (await location.hasPermission()) {
        final position = await location.currentPosition();
        if (position != null && mounted) {
          setState(() {
            _lat = position.latitude;
            _lng = position.longitude;
            _usingDeviceLocation = true;
          });
        }
      }
    } catch (_) {
      // Dhaka fallback stays.
    }
  }

  Future<void> _loadReminder() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(
        () => _reminderEnabled = prefs.getBool(_reminderKey) ?? false,
      );
    }
  }

  Future<void> _setReminder(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_reminderKey, enabled);
    if (mounted) setState(() => _reminderEnabled = enabled);
  }

  /// In-app reminder: when a prayer time arrives while the app is
  /// open, show a banner once per prayer per day.
  Future<void> _maybeRemind() async {
    if (!_reminderEnabled || !mounted) return;
    final times = computePrayerTimes(
      date: _now,
      latitude: _lat,
      longitude: _lng,
    );
    for (final prayer in times) {
      if (prayer.name == PrayerName.sunrise) continue;
      final diff = _now.difference(prayer.time).inMinutes;
      if (diff >= 0 && diff < 2) {
        final prefs = await SharedPreferences.getInstance();
        final stamp =
            '${_now.year}-${_now.month}-${_now.day}-${prayer.name.name}';
        if (prefs.getString(_remindedKey) == stamp) return;
        await prefs.setString(_remindedKey, stamp);
        if (!mounted) return;
        final strings = context.read<AppState>().strings;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings.get('prayer_now', {
                'name': strings.get(prayer.nameKey),
              }),
            ),
            duration: const Duration(seconds: 8),
          ),
        );
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final theme = Theme.of(context);

    final times = computePrayerTimes(
      date: _now,
      latitude: _lat,
      longitude: _lng,
    );
    final next = nextPrayer(
      now: _now,
      latitude: _lat,
      longitude: _lng,
    );
    final countdown = countdownParts(_now, next.prayer.time);
    final countdownText = countdown.hours > 0
        ? '${appState.formatNumber(countdown.hours)} '
            '${strings.get('hours')} '
            '${appState.formatNumber(countdown.minutes)} '
            '${strings.get('minutes')}'
        : '${appState.formatNumber(countdown.minutes)} '
            '${strings.get('minutes')}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.mosque_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('prayer_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (!_usingDeviceLocation)
                  Chip(
                    label: Text(
                      strings.get('prayer_location_dhaka'),
                      style: theme.textTheme.bodySmall,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${strings.get('prayer_next')}: '
                '${strings.get(next.prayer.nameKey)} '
                '${appState.formatTimeOfDay(next.prayer.time)} — '
                '${strings.get('prayer_in', {'time': countdownText})}',
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: 10),
            for (final prayer in times)
              if (prayer.name != PrayerName.sunrise)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.get(prayer.nameKey),
                          style: TextStyle(
                            fontWeight:
                                prayer.name == next.prayer.name &&
                                        !next.isTomorrow
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                          ),
                        ),
                      ),
                      Text(appState.formatTimeOfDay(prayer.time)),
                    ],
                  ),
                ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.get('prayer_reminder')),
              subtitle: Text(strings.get('prayer_reminder_note')),
              value: _reminderEnabled,
              onChanged: _setReminder,
            ),
            Text(
              strings.get('prayer_method'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
