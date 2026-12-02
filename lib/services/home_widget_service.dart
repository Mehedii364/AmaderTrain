import 'dart:convert';

import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/station.dart';
import '../models/train.dart';
import 'local_data_service.dart';

/// One upcoming scheduled departure at the widget station.
class NextTrainInfo {
  const NextTrainInfo({
    required this.trainNumber,
    required this.nameEn,
    required this.nameBn,
    required this.stationEn,
    required this.stationBn,
    required this.dueAt,
  });

  final String trainNumber;
  final String nameEn;
  final String nameBn;
  final String stationEn;
  final String stationBn;

  /// Scheduled departure (or arrival at a terminus) from the bundled
  /// TT-54 timetable — never a live estimate.
  final DateTime dueAt;

  String trainNameFor(String language) =>
      language == 'bn' && nameBn.isNotEmpty ? nameBn : nameEn;

  String stationNameFor(String language) =>
      language == 'bn' && stationBn.isNotEmpty ? stationBn : stationEn;

  Map<String, String> toJson() => {
        't': dueAt.toIso8601String(),
        'num': trainNumber,
        'name_en': nameEn,
        'name_bn': nameBn,
        'st_en': stationEn,
        'st_bn': stationBn,
      };

  static NextTrainInfo? fromJson(Map<String, dynamic> json) {
    final dueAt = DateTime.tryParse(json['t'] as String? ?? '');
    if (dueAt == null) return null;
    return NextTrainInfo(
      trainNumber: json['num'] as String? ?? '',
      nameEn: json['name_en'] as String? ?? '',
      nameBn: json['name_bn'] as String? ?? '',
      stationEn: json['st_en'] as String? ?? '',
      stationBn: json['st_bn'] as String? ?? '',
      dueAt: dueAt,
    );
  }
}

/// Android home-screen widget ("Next train") data pipeline.
///
/// Honesty rules:
/// - The widget shows the next SCHEDULED train from the bundled local
///   timetable only. It never claims live status, delay or platform.
/// - Every refresh stamps the widget with the time it was computed
///   ("updated_text") and a "scheduled time" label.
///
/// Refresh model (and its honest limits):
/// - Foreground: [refresh] recomputes from [LocalDataService] whenever
///   the app runs (init, station change, manual "update widget") and
///   saves a snapshot of the next departures covering ~4 days.
/// - Background: Android asks the widget to update at most every
///   30 minutes (the platform minimum for `updatePeriodMillis`); the
///   system may delay this further to save battery, and some OEM
///   launchers throttle widget updates more. The background callback
///   picks the next still-future entry from the saved snapshot — it
///   does not load the full timetable asset in the background isolate.
///   If the snapshot runs out (app not opened for several days), the
///   widget keeps showing its last values with the old "updated"
///   stamp until the app is opened again. Tapping the widget opens
///   the app, which refreshes everything.
class HomeWidgetService {
  HomeWidgetService(this._local);

  final LocalDataService _local;

  static const String androidWidgetName = 'NextTrainWidgetProvider';
  static const String qualifiedAndroidName =
      'com.mehedi364.traintracker.NextTrainWidgetProvider';

  // SharedPreferences keys (app-side).
  static const String _stationSlugKey = 'home_widget_station_slug';
  static const String _stationEnKey = 'home_widget_station_en';
  static const String _stationBnKey = 'home_widget_station_bn';
  static const String _snapshotKey = 'home_widget_snapshot';

  // AppState's own preference keys, read so the background callback
  // formats text in the user's chosen language/clock.
  static const String _languageKey = 'language';
  static const String _clockKey = 'clock_format';

  // Widget data keys (read by NextTrainWidgetProvider.kt from the
  // HomeWidgetPreferences store).
  static const String keyStationName = 'station_name';
  static const String keyTrainNumber = 'train_number';
  static const String keyTrainName = 'train_name';
  static const String keyTimeText = 'time_text';
  static const String keyUpdatedText = 'updated_text';
  static const String keyScheduleLabel = 'schedule_label';

  static const List<String> _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// Registers the background callback and refreshes the widget.
  /// Call once at app start (after WidgetsFlutterBinding).
  Future<void> init() async {
    await HomeWidget.registerBackgroundCallback(
      homeWidgetBackgroundCallback,
    );
    await refresh();
  }

  Future<String?> stationSlug() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_stationSlugKey);
  }

  Future<void> setStation(Station station) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_stationSlugKey, station.slug);
    await prefs.setString(_stationEnKey, station.nameEn);
    await prefs.setString(_stationBnKey, station.nameBn);
    await refresh();
  }

  /// The next scheduled departure at the chosen station, computed
  /// from the local timetable. Null when no station is chosen or the
  /// station has no scheduled trains in the next few days.
  Future<NextTrainInfo?> previewNext({DateTime? now}) async {
    final upcoming = await _upcoming(now: now);
    return upcoming.isEmpty ? null : upcoming.first;
  }

  /// Recomputes the next train, saves the snapshot for the
  /// background callback, writes the widget keys and asks Android
  /// to redraw the widget.
  Future<void> refresh({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final language = prefs.getString(_languageKey) ?? 'bn';
    final clock24 = prefs.getString(_clockKey) == '24';
    final strings = AppStrings(language);

    final upcoming = await _upcoming(now: current);
    await prefs.setString(
      _snapshotKey,
      jsonEncode(upcoming.map((e) => e.toJson()).toList()),
    );

    final slug = prefs.getString(_stationSlugKey);
    if (slug == null || slug.isEmpty) {
      await _saveWidgetData(
        stationName: strings.get('widget_app_label'),
        trainNumber: '',
        trainName: strings.get('widget_pick_station'),
        timeText: '',
        updatedText: _updatedText(strings, current, clock24),
        scheduleLabel: strings.get('widget_schedule_label'),
      );
      return;
    }

    final next = upcoming.isEmpty ? null : upcoming.first;
    if (next == null) {
      await _saveWidgetData(
        stationName: _stationName(prefs, language),
        trainNumber: '',
        trainName: strings.get('widget_no_train'),
        timeText: '',
        updatedText: _updatedText(strings, current, clock24),
        scheduleLabel: strings.get('widget_schedule_label'),
      );
      return;
    }

    await _saveWidgetData(
      stationName: next.stationNameFor(language),
      trainNumber: next.trainNumber,
      trainName: next.trainNameFor(language),
      timeText: _timeText(strings, next.dueAt, current, clock24),
      updatedText: _updatedText(strings, current, clock24),
      scheduleLabel: strings.get('widget_schedule_label'),
    );
  }

  Future<void> _saveWidgetData({
    required String stationName,
    required String trainNumber,
    required String trainName,
    required String timeText,
    required String updatedText,
    required String scheduleLabel,
  }) async {
    await HomeWidget.saveWidgetData<String>(keyStationName, stationName);
    await HomeWidget.saveWidgetData<String>(keyTrainNumber, trainNumber);
    await HomeWidget.saveWidgetData<String>(keyTrainName, trainName);
    await HomeWidget.saveWidgetData<String>(keyTimeText, timeText);
    await HomeWidget.saveWidgetData<String>(keyUpdatedText, updatedText);
    await HomeWidget.saveWidgetData<String>(keyScheduleLabel, scheduleLabel);
    await HomeWidget.updateWidget(
      name: androidWidgetName,
      androidName: androidWidgetName,
      qualifiedAndroidName: qualifiedAndroidName,
    );
  }

  String _stationName(SharedPreferences prefs, String language) {
    final bn = prefs.getString(_stationBnKey) ?? '';
    final en = prefs.getString(_stationEnKey) ?? '';
    return language == 'bn' && bn.isNotEmpty ? bn : en;
  }

  /// Upcoming scheduled departures at the chosen station, soonest
  /// first, covering journey dates from yesterday (overnight trains
  /// still due today) through three days ahead. Off-days are
  /// honoured. Mirrors the date maths in LocalDataService.
  Future<List<NextTrainInfo>> _upcoming({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final slug = prefs.getString(_stationSlugKey);
    if (slug == null || slug.isEmpty) return const [];

    await _local.ensureLoaded();
    final station = _local.stationBySlug(slug);
    if (station == null) return const [];

    final today = DateTime(current.year, current.month, current.day);
    final results = <NextTrainInfo>[];
    final trains = await _local.searchTrains();
    for (final train in trains) {
      final stop = _stopAt(train, station.id);
      if (stop == null) continue;
      for (var offset = -1; offset <= 3; offset++) {
        final base = today.add(Duration(days: offset));
        if (train.offDay != null &&
            train.offDay!.toLowerCase() ==
                _weekdays[base.weekday - 1].toLowerCase()) {
          continue;
        }
        final due = _stopDateTime(stop, base);
        if (due == null || due.isBefore(current)) continue;
        results.add(
          NextTrainInfo(
            trainNumber: train.trainNumber,
            nameEn: train.nameEn,
            nameBn: train.nameBn,
            stationEn: station.nameEn,
            stationBn: station.nameBn,
            dueAt: due,
          ),
        );
      }
    }
    results.sort((a, b) => a.dueAt.compareTo(b.dueAt));
    return results.take(24).toList();
  }

  TrainStop? _stopAt(TrainSummary train, int stationId) {
    for (final stop in _local.stopsForTrain(train.id)) {
      if (stop.station.id == stationId) return stop;
    }
    return null;
  }

  static DateTime? _stopDateTime(TrainStop stop, DateTime baseDate) {
    final time = _parseTime(stop.departureTime) ??
        _parseTime(stop.arrivalTime);
    if (time == null) return null;
    return baseDate.add(time).add(Duration(days: stop.dayOffset));
  }

  static Duration? _parseTime(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final s = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
    if (h == null || m == null) return null;
    return Duration(hours: h, minutes: m, seconds: s);
  }

  static String _clock(DateTime time, bool clock24, String locale) =>
      clock24
          ? DateFormat.Hm(locale).format(time)
          : DateFormat('h:mm a', locale).format(time);

  static String _timeText(
    AppStrings strings,
    DateTime dueAt,
    DateTime now,
    bool clock24,
  ) {
    final locale = strings.language == 'bn' ? 'bn' : 'en_US';
    final clock = _clock(dueAt, clock24, locale);
    final today = DateTime(now.year, now.month, now.day);
    final dueDay = DateTime(dueAt.year, dueAt.month, dueAt.day);
    if (dueDay == today) return clock;
    if (dueDay == today.add(const Duration(days: 1))) {
      return '${strings.get('widget_tomorrow')} $clock';
    }
    return '${DateFormat('d MMM', locale).format(dueAt)} $clock';
  }

  static String _updatedText(
    AppStrings strings,
    DateTime now,
    bool clock24,
  ) =>
      strings.get('widget_updated_at',
          {'time': _clock(now, clock24, strings.language == 'bn' ? 'bn' : 'en_US')});
}

/// Background refresh entry point (home_widget background isolate).
///
/// Reads the departure snapshot the app saved on its last foreground
/// refresh and re-points the widget at the next still-future train.
/// It intentionally does not load the bundled timetable here — the
/// snapshot is the contract. When every snapshot entry is in the
/// past, the widget keeps its last values (with their honest
/// "updated" stamp) until the app is opened again.
@pragma('vm:entry-point')
Future<void> homeWidgetBackgroundCallback(Uri? uri) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(HomeWidgetService._snapshotKey);
  if (raw == null || raw.isEmpty) return;

  final now = DateTime.now();
  NextTrainInfo? next;
  try {
    final decoded = jsonDecode(raw) as List<dynamic>;
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      final info = NextTrainInfo.fromJson(entry);
      if (info != null && !info.dueAt.isBefore(now)) {
        next = info;
        break;
      }
    }
  } catch (_) {
    return;
  }
  if (next == null) return;

  final language = prefs.getString(HomeWidgetService._languageKey) ?? 'bn';
  final clock24 = prefs.getString(HomeWidgetService._clockKey) == '24';
  final strings = AppStrings(language);

  await HomeWidget.saveWidgetData<String>(
    HomeWidgetService.keyStationName,
    next.stationNameFor(language),
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetService.keyTrainNumber,
    next.trainNumber,
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetService.keyTrainName,
    next.trainNameFor(language),
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetService.keyTimeText,
    HomeWidgetService._timeText(strings, next.dueAt, now, clock24),
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetService.keyUpdatedText,
    HomeWidgetService._updatedText(strings, now, clock24),
  );
  await HomeWidget.saveWidgetData<String>(
    HomeWidgetService.keyScheduleLabel,
    strings.get('widget_schedule_label'),
  );
  await HomeWidget.updateWidget(
    name: HomeWidgetService.androidWidgetName,
    androidName: HomeWidgetService.androidWidgetName,
    qualifiedAndroidName: HomeWidgetService.qualifiedAndroidName,
  );
}
