import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/coach_formation.dart';
import '../models/crowding.dart';
import 'anonymous_id.dart';

/// Crowding reports — user-reported per coach.
///
/// Reports are kept 2 hours; the tally is the majority of fresh
/// reports, labelled "user-reported — estimate". In v1 reports live
/// on-device only; the server contract is in docs/live-api.md.
class CrowdingService extends ChangeNotifier {
  CrowdingService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _reportsKey = 'crowd_reports';

  /// Coach letters used on Bangladesh Railway trains.
  static const List<String> coachLetters = [
    'ক',
    'খ',
    'গ',
    'ঘ',
    'ঙ',
    'চ',
    'ছ',
    'জ',
  ];

  static const String wholeTrain = 'all';

  final List<CrowdReport> _reports = [];
  String _deviceId = '';

  String get deviceId => _deviceId;

  Future<void> load() async {
    _deviceId = await AnonymousId.get(_prefs);
    final raw = _prefs?.getString(_reportsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _reports
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                CrowdReport.fromJson,
              ),
        );
    } catch (_) {
      _reports.clear();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _reportsKey,
      jsonEncode(_reports.map((r) => r.toJson()).toList()),
    );
  }

  /// Reports (or replaces) this device's crowding report for one
  /// train + coach.
  Future<void> report({
    required String trainSlug,
    required String coach,
    required CrowdLevel level,
  }) async {
    _reports.removeWhere(
      (r) =>
          r.trainSlug == trainSlug &&
          r.coach == coach &&
          r.reporterDeviceId == _deviceId,
    );
    _reports.add(
      CrowdReport(
        trainSlug: trainSlug,
        coach: coach,
        level: level,
        reporterDeviceId: _deviceId,
        reportedAt: DateTime.now(),
      ),
    );
    await _persist();
    notifyListeners();
  }

  CrowdTally tally(String trainSlug, String coach, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final reports = _reports
        .where((r) => r.trainSlug == trainSlug && r.coach == coach)
        .toList();
    return CrowdTally.fromReports(trainSlug, coach, reports, now: at);
  }

  CrowdReport? myReport(String trainSlug, String coach) {
    for (final report in _reports) {
      if (report.trainSlug == trainSlug &&
          report.coach == coach &&
          report.reporterDeviceId == _deviceId) {
        return report;
      }
    }
    return null;
  }

  /// All reports made by this device (for "My reports").
  List<CrowdReport> get myReports =>
      _reports.where((r) => r.reporterDeviceId == _deviceId).toList();

  /// All reports (admin verification queue).
  List<CrowdReport> get allReports =>
      List<CrowdReport>.unmodifiable(_reports);

  /// Coach crowd hint for a train, aggregated from fresh per-coach
  /// reports into formation zones. Honest "insufficient" when data
  /// is thin — see [aggregateCrowdByZone].
  CrowdZoneHint zoneHint(
    String trainSlug,
    List<CoachUnit> formation, {
    DateTime? now,
  }) {
    final reports =
        _reports.where((r) => r.trainSlug == trainSlug).toList();
    return aggregateCrowdByZone(
      reports: reports,
      formation: formation,
      now: now,
    );
  }
}
