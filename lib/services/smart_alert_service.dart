import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Smart alerts — "স্মার্ট অ্যালার্ট" for favourite/saved trains.
///
/// Two alert kinds, per-train toggle:
/// 1. Departure reminder — 30 minutes before the scheduled
///    departure from the user's station (timetable-based).
/// 2. Delay alert — when a passenger live report shows a delay of
///    15+ minutes (labelled as passenger-reported).
///
/// Evaluation runs in-app (the existing AlertService plumbing is
/// in-app in v1; true background push needs a notifications plugin
/// and is a documented later step). Fired alerts surface as an
/// in-app banner and are kept in [firedAlerts]. Decisions are pure
/// and unit-tested; each alert fires once per train per day.

enum SmartAlertKind { departureSoon, delay }

class SmartAlert {
  const SmartAlert({
    required this.id,
    required this.trainSlug,
    required this.trainLabel,
    required this.kind,
    required this.firedAt,
    this.delayMinutes,
    this.stationLabel,
    this.departureTimeLabel,
  });

  final String id;
  final String trainSlug;
  final String trainLabel;
  final SmartAlertKind kind;
  final DateTime firedAt;
  final int? delayMinutes;
  final String? stationLabel;
  final String? departureTimeLabel;

  Map<String, dynamic> toJson() => {
        'id': id,
        'train_slug': trainSlug,
        'train_label': trainLabel,
        'kind': kind.name,
        'fired_at': firedAt.toIso8601String(),
        'delay_minutes': delayMinutes,
        'station_label': stationLabel,
        'departure_time_label': departureTimeLabel,
      };

  factory SmartAlert.fromJson(Map<String, dynamic> json) => SmartAlert(
        id: json['id'] as String? ?? '',
        trainSlug: json['train_slug'] as String? ?? '',
        trainLabel: json['train_label'] as String? ?? '',
        kind: SmartAlertKind.values.firstWhere(
          (k) => k.name == json['kind'],
          orElse: () => SmartAlertKind.departureSoon,
        ),
        firedAt:
            DateTime.tryParse(json['fired_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
        delayMinutes: (json['delay_minutes'] as num?)?.toInt(),
        stationLabel: json['station_label'] as String?,
        departureTimeLabel: json['departure_time_label'] as String?,
      );
}

/// Pure decision: should the 30-minute departure reminder fire now?
/// Fires when departure is within [leadMinutes] (and not past),
/// the alert is enabled, and it has not fired today.
bool shouldFireDepartureReminder({
  required DateTime now,
  required DateTime departure,
  required bool enabled,
  required bool alreadyFiredToday,
  int leadMinutes = 30,
}) {
  if (!enabled || alreadyFiredToday) return false;
  final until = departure.difference(now);
  return !until.isNegative && until.inMinutes <= leadMinutes;
}

/// Pure decision: should the delay alert fire now? Fires when a
/// passenger-reported delay is at least [thresholdMinutes].
bool shouldFireDelayAlert({
  required int? delayMinutes,
  required bool enabled,
  required bool alreadyFiredToday,
  int thresholdMinutes = 15,
}) {
  if (!enabled || alreadyFiredToday) return false;
  if (delayMinutes == null) return false;
  return delayMinutes >= thresholdMinutes;
}

/// Dedupe key: one alert of a kind per train per day.
String smartAlertKey(String trainSlug, SmartAlertKind kind, DateTime day) =>
    '$trainSlug:${kind.name}:${day.year}-${day.month}-${day.day}';

class SmartAlertService extends ChangeNotifier {
  SmartAlertService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;
  static const String _enabledKey = 'smart_alerts_enabled';
  static const String _firedKey = 'smart_alerts_fired';

  final Set<String> _enabledTrains = {};
  final List<SmartAlert> _firedAlerts = [];
  final Set<String> _firedKeys = {};

  bool isEnabled(String trainSlug) => _enabledTrains.contains(trainSlug);

  List<SmartAlert> get firedAlerts =>
      List<SmartAlert>.unmodifiable(_firedAlerts);

  /// Alerts fired since the UI last acknowledged them (banner).
  final List<SmartAlert> _pendingBanner = [];
  List<SmartAlert> get pendingBanner =>
      List<SmartAlert>.unmodifiable(_pendingBanner);

  void acknowledgeBanner() {
    if (_pendingBanner.isEmpty) return;
    _pendingBanner.clear();
    notifyListeners();
  }

  Future<void> load() async {
    final enabledRaw = _prefs?.getStringList(_enabledKey);
    if (enabledRaw != null) _enabledTrains.addAll(enabledRaw);
    final firedRaw = _prefs?.getString(_firedKey);
    if (firedRaw != null && firedRaw.isNotEmpty) {
      try {
        final list = jsonDecode(firedRaw) as List<dynamic>;
        _firedAlerts
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(SmartAlert.fromJson),
          );
        _firedKeys
          ..clear()
          ..addAll(_firedAlerts.map((a) => a.id));
      } catch (_) {
        _firedAlerts.clear();
        _firedKeys.clear();
      }
    }
  }

  Future<void> _persist() async {
    await _prefs?.setStringList(_enabledKey, _enabledTrains.toList());
    // Keep only the last 50 fired alerts.
    final kept = _firedAlerts.length > 50
        ? _firedAlerts.sublist(_firedAlerts.length - 50)
        : _firedAlerts;
    await _prefs?.setString(
      _firedKey,
      jsonEncode(kept.map((a) => a.toJson()).toList()),
    );
  }

  Future<void> setEnabled(String trainSlug, bool enabled) async {
    if (enabled) {
      _enabledTrains.add(trainSlug);
    } else {
      _enabledTrains.remove(trainSlug);
    }
    await _persist();
    notifyListeners();
  }

  /// Evaluates one train and fires alerts that are due. Returns the
  /// alerts fired by this call (also added to [pendingBanner]).
  Future<List<SmartAlert>> evaluateTrain({
    required String trainSlug,
    required String trainLabel,
    required DateTime now,
    DateTime? nextDepartureFromUserStation,
    String? userStationLabel,
    String? departureTimeLabel,
    int? delayMinutes,
  }) async {
    final fired = <SmartAlert>[];
    final enabled = isEnabled(trainSlug);
    if (!enabled) return fired;

    if (nextDepartureFromUserStation != null) {
      final key = smartAlertKey(trainSlug, SmartAlertKind.departureSoon, now);
      if (shouldFireDepartureReminder(
        now: now,
        departure: nextDepartureFromUserStation,
        enabled: enabled,
        alreadyFiredToday: _firedKeys.contains(key),
      )) {
        fired.add(SmartAlert(
          id: key,
          trainSlug: trainSlug,
          trainLabel: trainLabel,
          kind: SmartAlertKind.departureSoon,
          firedAt: now,
          stationLabel: userStationLabel,
          departureTimeLabel: departureTimeLabel,
        ));
      }
    }

    final delayKey = smartAlertKey(trainSlug, SmartAlertKind.delay, now);
    if (shouldFireDelayAlert(
      delayMinutes: delayMinutes,
      enabled: enabled,
      alreadyFiredToday: _firedKeys.contains(delayKey),
    )) {
      fired.add(SmartAlert(
        id: delayKey,
        trainSlug: trainSlug,
        trainLabel: trainLabel,
        kind: SmartAlertKind.delay,
        firedAt: now,
        delayMinutes: delayMinutes,
      ));
    }

    if (fired.isNotEmpty) {
      _firedAlerts.addAll(fired);
      _firedKeys.addAll(fired.map((a) => a.id));
      _pendingBanner.addAll(fired);
      await _persist();
      notifyListeners();
    }
    return fired;
  }
}
