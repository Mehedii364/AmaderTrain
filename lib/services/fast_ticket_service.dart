import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/fast_ticket.dart';
import 'local_notification_service.dart';

/// Fast Ticket (দ্রুত টিকিট) storage, official-site links and
/// seat-opening alerts — v2.16.1.
///
/// Privacy contract (also stated in the UI): passenger profiles
/// are stored ONLY in this device's app-private storage. Nothing
/// here calls the Amader Train server. The app never stores
/// eTicket passwords, OTPs or payment PINs, and never automates
/// login or purchase — the user completes those steps on the
/// official site in their own browser.
class FastTicketService {
  FastTicketService({required LocalNotificationService notifications})
      : _notifications = notifications;

  final LocalNotificationService _notifications;

  static const String _profilesKey = 'fast_ticket_profiles_v1';
  static const String _presetsKey = 'fast_ticket_presets_v1';

  /// Notification id block for seat-opening alerts (favourite
  /// alerts use 5000–5199; station alarm uses 1001).
  static const int _idBase = 6000;
  static const int _idsPerPreset = 4;
  static const int _maxPresets = 20;

  /// Official Bangladesh Railway e-ticketing site.
  static const String officialSiteUrl = 'https://eticket.railway.gov.bd/';

  /// Builds the official search link for a preset.
  ///
  /// The eTicket search route accepts `fromcity`, `tocity`, `doj`
  /// (DD-Mon-YYYY, e.g. 10-Dec-2026) and `class` parameters.
  /// Without login the official site redirects this route to its
  /// login page; after login the form may be prefilled. If it is
  /// not, the in-app copy-helper still carries the user through
  /// the form — the UI says so honestly.
  static Uri searchUri(RoutePreset preset, DateTime journeyDate) {
    final doj = _formatEticketDate(journeyDate);
    return Uri.https('eticket.railway.gov.bd', '/booking/train/search', {
      'fromcity': eticketStationName(preset.fromNameEn),
      'tocity': eticketStationName(preset.toNameEn),
      'doj': doj,
      'class': preset.ticketClass.code,
    });
  }

  /// Returns the eTicket site's city name for a dataset station.
  ///
  /// The alias follows the Druto Ticket extension station map
  /// (notably Dhaka Airport → Airport); the search query value is
  /// uppercase, matching the official site's city parameters.
  static String eticketStationName(String nameEn) {
    const aliases = {
      'Dhaka Airport': 'Airport',
      'Biman Bandar': 'Airport',
    };
    return (aliases[nameEn] ?? nameEn).toUpperCase();
  }

  /// Formats a date for the eTicket `doj` query parameter:
  /// DD-Mon-YYYY (for example, 10-Dec-2026).
  static String _formatEticketDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final day = date.day.toString().padLeft(2, '0');
    return '$day-${months[date.month - 1]}-${date.year}';
  }

  static String _formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  // ------------------------------------------------------------------
  // Passenger profiles (on-device only)
  // ------------------------------------------------------------------

  Future<List<PassengerProfile>> loadProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profilesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => PassengerProfile.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (error) {
      debugPrint('FastTicketService.loadProfiles failed: $error');
      return [];
    }
  }

  Future<void> saveProfile(PassengerProfile profile) async {
    final profiles = await loadProfiles();
    final index = profiles.indexWhere((p) => p.id == profile.id);
    if (profile.isSelf) {
      // Only one "self" profile: demote the others.
      for (var i = 0; i < profiles.length; i++) {
        if (profiles[i].isSelf && profiles[i].id != profile.id) {
          profiles[i] = profiles[i].copyWith(isSelf: false);
        }
      }
    }
    if (index >= 0) {
      profiles[index] = profile;
    } else {
      profiles.add(profile);
    }
    await _writeProfiles(profiles);
  }

  Future<void> deleteProfile(String id) async {
    final profiles = await loadProfiles();
    profiles.removeWhere((p) => p.id == id);
    await _writeProfiles(profiles);
    // Presets pointing at the deleted profile fall back to none.
    final presets = await loadPresets();
    var changed = false;
    for (var i = 0; i < presets.length; i++) {
      if (presets[i].profileId == id) {
        presets[i] = presets[i].copyWith(clearProfile: true);
        changed = true;
      }
    }
    if (changed) await _writePresets(presets);
  }

  Future<void> _writeProfiles(List<PassengerProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _profilesKey, jsonEncode(profiles.map((p) => p.toJson()).toList()));
  }

  // ------------------------------------------------------------------
  // Route presets
  // ------------------------------------------------------------------

  Future<List<RoutePreset>> loadPresets() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_presetsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => RoutePreset.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (error) {
      debugPrint('FastTicketService.loadPresets failed: $error');
      return [];
    }
  }

  Future<void> savePreset(RoutePreset preset, AppStrings strings) async {
    final presets = await loadPresets();
    final index = presets.indexWhere((p) => p.id == preset.id);
    if (index >= 0) {
      presets[index] = preset;
    } else {
      presets.add(preset);
    }
    await _writePresets(presets);
    await _rescheduleAll(presets, strings);
  }

  Future<void> deletePreset(String id, AppStrings strings) async {
    final presets = await loadPresets();
    presets.removeWhere((p) => p.id == id);
    await _writePresets(presets);
    await _rescheduleAll(presets, strings);
  }

  Future<void> _writePresets(List<RoutePreset> presets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _presetsKey, jsonEncode(presets.map((p) => p.toJson()).toList()));
  }

  // ------------------------------------------------------------------
  // Seat-opening alerts
  //
  // Rule (official site): tickets can be bought online ten days
  // in advance; daily sales normally open 08:00 Asia/Dhaka.
  // Per preset with a journey date we schedule:
  //   * the evening before release (20:00) — "tomorrow morning";
  //   * release day 07:55 — "get ready, log in now";
  //   * release day 08:00 — "sales are open".
  // During Eid, eastern-zone trains may open at 14:00 instead;
  // the notification text and UI carry that note.
  // ------------------------------------------------------------------

  /// Re-schedules alerts for all presets (call after any change
  /// and on app start).
  Future<void> refreshAlerts(AppStrings strings) async {
    await _rescheduleAll(await loadPresets(), strings);
  }

  Future<void> _rescheduleAll(
      List<RoutePreset> presets, AppStrings strings) async {
    for (var i = 0; i < _maxPresets * _idsPerPreset; i++) {
      await _notifications.cancelReminder(_idBase + i);
    }
    final now = DateTime.now();
    var slot = 0;
    for (final preset in presets) {
      if (slot >= _maxPresets) break;
      final journey = preset.journeyDateTime;
      final base = _idBase + slot * _idsPerPreset;
      slot++;
      if (!preset.alertsEnabled || journey == null) continue;
      final window = SaleWindow.forJourney(journey, now: now);
      if (window.status == SaleStatus.journeyPassed) continue;
      final route =
          '${preset.fromNameFor(strings.language)} → ${preset.toNameFor(strings.language)}';
      final journeyText = _formatDate(journey);
      final release = window.releaseAt;

      final eveningBefore = DateTime(
          release.year, release.month, release.day - 1, 20, 0);
      if (eveningBefore.isAfter(now)) {
        await _notifications.scheduleReminder(
          id: base,
          title: strings.get('ft_notif_eve_title'),
          body: strings.get('ft_notif_eve_body', {
            'route': route,
            'journey': journeyText,
          }),
          when: eveningBefore,
          payload: 'fast_ticket:${preset.id}',
        );
      }
      final getReady =
          DateTime(release.year, release.month, release.day, 7, 55);
      if (getReady.isAfter(now)) {
        await _notifications.scheduleReminder(
          id: base + 1,
          title: strings.get('ft_notif_ready_title'),
          body: strings.get('ft_notif_ready_body', {
            'route': route,
            'journey': journeyText,
          }),
          when: getReady,
          payload: 'fast_ticket:${preset.id}',
        );
      }
      if (release.isAfter(now)) {
        await _notifications.scheduleReminder(
          id: base + 2,
          title: strings.get('ft_notif_open_title'),
          body: strings.get('ft_notif_open_body', {
            'route': route,
            'journey': journeyText,
          }),
          when: release,
          payload: 'fast_ticket:${preset.id}',
        );
      }
    }
  }

  /// New unique id for profiles/presets (timestamp-based; these
  /// never leave the device).
  static String newId() =>
      DateTime.now().microsecondsSinceEpoch.toRadixString(36);
}
