import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/notification_settings.dart';
import '../models/station_alert.dart';
import '../models/train.dart';

/// Station alerts — all four types:
/// 1. Distance (10 km / 5 km / custom) before arrival.
/// 2. Arrival — train reaches the station.
/// 3. Departure — train leaves the station.
/// 4. Pre-departure reminder — N minutes before the train departs the
///    chosen station (before the journey starts).
///
/// Evaluation is IN-APP in v1: [evaluate] is called by the journey
/// screen (every 30 s while open) and whenever fresh live data arrives.
/// Times are timetable-based, shifted by the known live delay when one
/// exists. Distance alerts need verified station coordinates — the
/// bundled dataset has none, so [canUseDistance] is false until
/// coordinates are added; the UI explains this instead of guessing.
///
/// An alert fires once ([StationAlert.firedAt]) and lands in the inbox.
/// True background alarms (app closed) need a notifications plugin and
/// are a documented later step — see docs/live-api.md.
class AlertService extends ChangeNotifier {
  AlertService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _alertsKey = 'station_alerts';
  static const String _eventsKey = 'alert_events';

  final List<StationAlert> _alerts = [];
  final List<AlertEvent> _events = [];

  List<StationAlert> get alerts => List<StationAlert>.unmodifiable(_alerts);

  List<AlertEvent> get events => List<AlertEvent>.unmodifiable(_events);

  int get unreadCount => _events.where((e) => !e.read).length;

  Future<void> load() async {
    final alertsRaw = _prefs?.getString(_alertsKey);
    if (alertsRaw != null && alertsRaw.isNotEmpty) {
      try {
        final list = jsonDecode(alertsRaw) as List<dynamic>;
        _alerts
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(
                  StationAlert.fromJson,
                ),
          );
      } catch (_) {
        _alerts.clear();
      }
    }
    final eventsRaw = _prefs?.getString(_eventsKey);
    if (eventsRaw != null && eventsRaw.isNotEmpty) {
      try {
        final list = jsonDecode(eventsRaw) as List<dynamic>;
        _events
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(
                  AlertEvent.fromJson,
                ),
          );
      } catch (_) {
        _events.clear();
      }
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _alertsKey,
      jsonEncode(_alerts.map((a) => a.toJson()).toList()),
    );
    await _prefs?.setString(
      _eventsKey,
      jsonEncode(_events.map((e) => e.toJson()).toList()),
    );
  }

  /// Distance alerts are usable only when the station has verified
  /// coordinates. The bundled dataset has none — see dataset.json.
  static bool canUseDistance(TrainStop? stop) =>
      stop?.station.hasCoordinates ?? false;

  static String newId() =>
      DateTime.now().microsecondsSinceEpoch.toRadixString(36) +
      math.Random().nextInt(1 << 32).toRadixString(36);

  Future<void> addAlert(StationAlert alert) async {
    _alerts.add(alert);
    await _persist();
    notifyListeners();
  }

  Future<void> removeAlert(String id) async {
    _alerts.removeWhere((a) => a.id == id);
    await _persist();
    notifyListeners();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final index = _alerts.indexWhere((a) => a.id == id);
    if (index < 0) return;
    _alerts[index] = _alerts[index].copyWith(enabled: enabled);
    await _persist();
    notifyListeners();
  }

  Future<void> markAllRead() async {
    for (var i = 0; i < _events.length; i++) {
      _events[i] = _events[i].copyWith(read: true);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> clearInbox() async {
    _events.clear();
    await _persist();
    notifyListeners();
  }

  /// Checks due alerts for one train and fires any that are due.
  /// Returns the newly fired events (also stored in the inbox).
  ///
  /// [stops] is the train's timetable, [journeyDate] the journey date,
  /// [delayMinutes] the known live delay (shifts expected times).
  /// [live] is the freshest live position, used only for distance alerts.
  /// [settings] is the user's notification settings — a disabled alert
  /// type never fires, even when an alert of that type exists.
  Future<List<AlertEvent>> evaluate({
    required String trainSlug,
    required List<TrainStop> stops,
    required DateTime journeyDate,
    required DateTime now,
    int? delayMinutes,
    LivePosition? live,
    NotificationSettings? settings,
  }) async {
    final fired = <AlertEvent>[];
    var changed = false;
    for (var i = 0; i < _alerts.length; i++) {
      final alert = _alerts[i];
      if (alert.trainSlug != trainSlug) continue;
      if (!alert.enabled || alert.hasFired) continue;
      if (settings != null && !_typeEnabled(settings, alert.trigger)) {
        continue;
      }
      final stop = _stopFor(stops, alert.stationSlug);
      if (stop == null) continue;
      final due = _isDue(
        alert: alert,
        stop: stop,
        journeyDate: journeyDate,
        now: now,
        delayMinutes: delayMinutes,
        live: live,
      );
      if (!due) continue;
      final event = AlertEvent(
        id: newId(),
        alertId: alert.id,
        trainSlug: alert.trainSlug,
        trainNumber: alert.trainNumber,
        stationSlug: alert.stationSlug,
        stationNameEn: alert.stationNameEn,
        stationNameBn: alert.stationNameBn,
        trigger: alert.trigger,
        distanceKm: alert.distanceKm,
        minutesBefore: alert.minutesBefore,
        firedAt: now,
      );
      _events.insert(0, event);
      _alerts[i] = alert.copyWith(firedAt: now);
      fired.add(event);
      changed = true;
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
    return fired;
  }

  static TrainStop? _stopFor(List<TrainStop> stops, String stationSlug) {
    for (final stop in stops) {
      if (stop.station.slug == stationSlug) return stop;
    }
    return null;
  }

  static bool _typeEnabled(
    NotificationSettings settings,
    AlertTrigger trigger,
  ) {
    if (!settings.alertsEnabled) return false;
    return switch (trigger) {
      AlertTrigger.onArrival => settings.arrivalAlerts,
      AlertTrigger.onDeparture => settings.departureAlerts,
      AlertTrigger.distanceBefore => settings.distanceAlerts,
      AlertTrigger.preDeparture => settings.preDepartureReminders,
    };
  }

  static bool _isDue({
    required StationAlert alert,
    required TrainStop stop,
    required DateTime journeyDate,
    required DateTime now,
    int? delayMinutes,
    LivePosition? live,
  }) {
    final delay = Duration(minutes: delayMinutes ?? 0);
    switch (alert.trigger) {
      case AlertTrigger.onArrival:
        final arrival =
            stopDateTime(stop, journeyDate, useArrival: true);
        if (arrival == null) return false;
        return !now.isBefore(arrival.add(delay));
      case AlertTrigger.onDeparture:
        final departure =
            stopDateTime(stop, journeyDate, useArrival: false);
        if (departure == null) return false;
        return !now.isBefore(departure.add(delay));
      case AlertTrigger.preDeparture:
        final departure =
            stopDateTime(stop, journeyDate, useArrival: false);
        if (departure == null) return false;
        final minutes = alert.minutesBefore ?? 30;
        final remindAt =
            departure.add(delay).subtract(Duration(minutes: minutes));
        return !now.isBefore(remindAt);
      case AlertTrigger.distanceBefore:
        final distanceKm = alert.distanceKm;
        if (distanceKm == null || live == null) return false;
        if (!stop.station.hasCoordinates) return false;
        final distance = haversineKm(
          live.lat,
          live.lng,
          stop.station.lat!,
          stop.station.lng!,
        );
        return distance <= distanceKm;
    }
  }
}
