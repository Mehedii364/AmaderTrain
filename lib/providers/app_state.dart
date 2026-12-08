import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../map/map_type.dart';

/// App-level preferences: language (EN/বাংলা), theme and clock format.
///
/// Persisted in SharedPreferences. Constructing without prefs keeps state
/// in memory only (used by widget tests).
///
/// Bangla-first: on first launch (no stored preference) the app starts in
/// Bangla. The in-memory constructor default stays English so existing
/// widget tests that assert English strings keep passing.
class AppState extends ChangeNotifier {
  AppState({SharedPreferences? prefs}) : _prefs = prefs;

  static Future<AppState> load() async {
    final prefs = await SharedPreferences.getInstance();
    final state = AppState(prefs: prefs);
    // Bangla-first on first launch.
    state._language = prefs.getString(_languageKey) ?? 'bn';
    if (state._language != 'en' && state._language != 'bn') {
      state._language = 'bn';
    }
    final theme = prefs.getString(_themeKey);
    // Concept design (v2.14.0): dark premium is the default for
    // new installs; an explicit stored choice always wins.
    state._themeMode = switch (theme) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    final clock = prefs.getString(_clockKey);
    state._clockFormat = clock == '24' ? '24' : '12';
    state._trainColorValue =
        prefs.getInt(_trainColorKey) ?? 0xFF0B3D2E;
    state._mapType = MapType.fromStorage(prefs.getString(_mapTypeKey));
    state._accentName = prefs.getString('accent_name') ?? 'green_gold';
    state._leaveBufferMin = prefs.getInt('leave_buffer_min') ?? 30;
    return state;
  }

  static const String _languageKey = 'language';
  static const String _themeKey = 'theme';
  static const String _clockKey = 'clock_format';
  static const String _trainColorKey = 'train_color';
  static const String _mapTypeKey = 'map_type';

  /// Colours the user can pick for their train (live-map markers,
  /// the 3D ride train and the journey progress bar). The default
  /// is the WAFA emerald.
  static const List<Color> trainColorOptions = [
    Color(0xFF0B3D2E), // emerald (default)
    Color(0xFF1565C0), // blue
    Color(0xFFC62828), // red
    Color(0xFFEF6C00), // orange
    Color(0xFF6A1B9A), // purple
    Color(0xFF00897B), // teal
    Color(0xFFAD1457), // pink
    Color(0xFF795548), // brown
  ];

  final SharedPreferences? _prefs;
  String _language = 'en';
  ThemeMode _themeMode = ThemeMode.system;

  /// '12' or '24'.
  String _clockFormat = '12';

  /// Stored as an ARGB int; defaults to the WAFA emerald.
  int _trainColorValue = 0xFF0B3D2E;

  /// Live-map tile style; defaults to the standard OpenStreetMap style.
  MapType _mapType = MapType.standard;

  Color get trainColor => Color(_trainColorValue);

  MapType get mapType => _mapType;

  String get language => _language;

  Locale get locale => Locale(_language);

  ThemeMode get themeMode => _themeMode;

  String get clockFormat => _clockFormat;

  AppStrings get strings => AppStrings(_language);

  /// Formats [time] using the user's clock preference (12h with am/pm,
  /// or 24h). Timetable times are stored as "HH:mm:ss" strings and are
  /// formatted separately by the screens that show them.
  String get _dateLocale => _language == 'bn' ? 'bn' : 'en_US';

  String formatTimeOfDay(DateTime time) {
    if (_clockFormat == '24') return DateFormat.Hm(_dateLocale).format(time);
    return DateFormat('h:mm a', _dateLocale).format(time);
  }

  /// Formats a bundled timetable time ("HH:mm" or "HH:mm:ss")
  /// with the user's 12/24-hour preference and Bangla digits in
  /// Bangla mode. Unparseable input is returned unchanged —
  /// never replaced by an invented time.
  String formatTimetableTime(String? hhmm) {
    if (hhmm == null) return '';
    final parts = hhmm.trim().split(':');
    if (parts.length < 2) return hhmm;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return hhmm;
    return formatTimeOfDay(
      DateTime(2000, 1, 1, hour % 24, minute % 60),
    );
  }

  /// Converts Latin digits in [text] to Bangla digits in Bangla
  /// mode; returns [text] unchanged in English mode. Use for
  /// train numbers, dates and other digit-bearing labels.
  String toBnDigits(String text) {
    if (_language != 'bn') return text;
    const banglaDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    return text.replaceAllMapped(
      RegExp(r'[0-9]'),
      (m) => banglaDigits[int.parse(m.group(0)!)],
    );
  }

  /// Formats an integer with Bangla digits in Bangla mode.
  String formatNumber(int value) => toBnDigits('$value');

  Future<void> setLanguage(String language) async {
    if (language != 'en' && language != 'bn') return;
    _language = language;
    await _prefs?.setString(_languageKey, language);
    notifyListeners();
  }

  Future<void> toggleLanguage() async {
    await setLanguage(_language == 'en' ? 'bn' : 'en');
  }

  String _accentName = 'green_gold';
  String get accentName => _accentName;

  Future<void> setAccentName(String name) async {
    _accentName = name;
    await _prefs?.setString('accent_name', name);
    notifyListeners();
  }

  int _leaveBufferMin = 30;
  int get leaveBufferMin => _leaveBufferMin;

  Future<void> setLeaveBufferMin(int minutes) async {
    _leaveBufferMin = minutes;
    await _prefs?.setInt('leave_buffer_min', minutes);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await _prefs?.setString(
      _themeKey,
      switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
    );
    notifyListeners();
  }

  Future<void> setClockFormat(String format) async {
    if (format != '12' && format != '24') return;
    _clockFormat = format;
    await _prefs?.setString(_clockKey, format);
    notifyListeners();
  }

  Future<void> setTrainColor(Color color) async {
    _trainColorValue = color.value;
    await _prefs?.setInt(_trainColorKey, _trainColorValue);
    notifyListeners();
  }

  Future<void> setMapType(MapType type) async {
    _mapType = type;
    await _prefs?.setString(_mapTypeKey, type.storageKey);
    notifyListeners();
  }
}
