import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/notification_settings.dart';

/// Notification settings — which alerts the user wants.
///
/// The master switch turns all in-app alerts off. Alert evaluation
/// (AlertService.evaluate) receives these settings from the journey
/// screen; a disabled type never fires.
class NotificationSettingsService extends ChangeNotifier {
  NotificationSettingsService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _settingsKey = 'notification_settings';

  NotificationSettings _settings = const NotificationSettings();

  NotificationSettings get settings => _settings;

  Future<void> load() async {
    final raw = _prefs?.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      _settings = NotificationSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      _settings = const NotificationSettings();
    }
  }

  Future<void> update(NotificationSettings settings) async {
    _settings = settings;
    await _prefs?.setString(_settingsKey, jsonEncode(settings.toJson()));
    notifyListeners();
  }
}
