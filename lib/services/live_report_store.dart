import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/journey.dart';
import '../models/live_report.dart';
import '../models/train.dart';
import 'local_data_service.dart';
import 'passenger_gps_logic.dart';

/// In-memory store of live reports on this device (own shares + reports
/// fetched from the server), plus locally recorded delay observations.
///
/// Reports expire 10 minutes after they are reported — expired reports
/// are filtered out everywhere, so no stale dot stays on the map.
/// Everything here is user-reported and labelled as such; nothing is
/// ever presented as official railway data.
class LiveReportStore extends ChangeNotifier {
  LiveReportStore({required LocalDataService local, SharedPreferences? prefs})
      : _local = local,
        _prefs = prefs;

  final LocalDataService _local;
  final SharedPreferences? _prefs;

  final List<LiveReport> _reports = [];
  final List<DelayObservation> _delays = [];

  /// Reports shared by THIS device (GPS sharing), keyed by train slug.
  final Map<String, LiveReport> _myReports = {};

  /// This device's share history (newest first, max 50).
  ///
  /// Privacy rule (Phase গ): an event records only WHICH train was
  /// shared and WHEN the session started — never coordinates. No
  /// location history is kept anywhere in the app.
  final List<_MyShareEvent> _myShareEvents = [];

  /// This device's currently active share, if any (for the live map
  /// "you are here" marker and the profile's trips-shared count).
  LiveReport? get myActiveReport {
    final now = DateTime.now();
    for (final report in _myReports.values) {
      if (report.isActiveAt(now)) return report;
    }
    return null;
  }

  List<_MyShareEvent> get myShareEvents =>
      List<_MyShareEvent>.unmodifiable(_myShareEvents);

  static const String _delaysKey = 'delay_observations';

  /// Loads persisted delay observations (reports themselves are never
  /// persisted — a report older than 10 minutes is worthless).
  Future<void> load() async {
    final raw = _prefs?.getString(_delaysKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _delays
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                DelayObservation.fromJson,
              ),
        );
    } catch (_) {
      // Corrupt cache: start fresh rather than crash.
      _delays.clear();
    }
  }

  Future<void> _persistDelays() async {
    await _prefs?.setString(
      _delaysKey,
      jsonEncode(_delays.map((d) => d.toJson()).toList()),
    );
  }

  /// Adds a validated report from this device (or a peer report fetched
  /// from the server). Returns the stored [LiveReport].
  /// Pass [mine] = true for reports this device shared (GPS sharing):
  /// they are tracked separately so the live map can show "you" and
  /// the profile can count trips shared.
  LiveReport addReport({
    required String trainSlug,
    required double lat,
    required double lng,
    double? speedKmh,
    DateTime? reportedAt,
    bool mine = false,
    bool recordShareEvent = true,
  }) {
    final now = reportedAt ?? DateTime.now();
    final train = _local.trainBySlug(trainSlug) ??
        TrainSummary(
          id: 0,
          slug: trainSlug,
          trainNumber: trainSlug,
          nameEn: trainSlug,
          nameBn: '',
          scheduleAvailable: false,
        );
    final report = LiveReport(
      train: train,
      position: LivePosition(
        lat: lat,
        lng: lng,
        speedKmh: speedKmh,
        reportedAt: now,
        expiresAt: now.add(const Duration(minutes: 10)),
        isUserReported: true,
      ),
    );
    // One active report per train: the newest wins.
    _reports.removeWhere((r) => r.train.slug == trainSlug);
    _reports.add(report);
    if (mine) {
      _myReports[trainSlug] = report;
      // One history event per sharing SESSION, not per GPS update:
      // the session service passes recordShareEvent only for its
      // first publish. The event holds no coordinates (see above).
      if (recordShareEvent) {
        _myShareEvents.insert(
          0,
          _MyShareEvent(trainSlug: trainSlug, at: now),
        );
        if (_myShareEvents.length > 50) {
          _myShareEvents.removeRange(50, _myShareEvents.length);
        }
      }
    }
    notifyListeners();
    return report;
  }

  /// Active (unexpired) reports, newest first.
  List<LiveReport> activeReports({DateTime? now}) {
    final at = now ?? DateTime.now();
    return _reports.where((r) => r.isActiveAt(at)).toList()
      ..sort((a, b) => (b.position.reportedAt ?? b.position.expiresAt ?? at)
          .compareTo(a.position.reportedAt ?? a.position.expiresAt ?? at));
  }

  LiveReport? reportFor(String trainSlug, {DateTime? now}) {
    final at = now ?? DateTime.now();
    for (final report in activeReports(now: at)) {
      if (report.train.slug == trainSlug) return report;
    }
    return null;
  }

  /// Merges passenger GPS entries received from Firebase RTDB.
  ///
  /// Newest timestamp wins per train; expired entries and entries
  /// older than (or equal to) the stored report are dropped, so an
  /// RTDB echo of this device's own share never regresses the map.
  /// Returns how many trains changed.
  int mergeGpsEntries(List<ParsedGpsEntry> entries, {DateTime? now}) {
    final at = now ?? DateTime.now();
    var changed = 0;
    for (final entry in entries) {
      if (!entry.expiresAt.isAfter(at)) continue;
      final existing = reportFor(entry.trainSlug, now: at);
      if (!shouldReplaceReport(
        existing?.position.reportedAt,
        entry.reportedAt,
      )) {
        continue;
      }
      final train = _local.trainBySlug(entry.trainSlug) ??
          TrainSummary(
            id: 0,
            slug: entry.trainSlug,
            trainNumber: entry.trainSlug,
            nameEn: entry.trainSlug,
            nameBn: '',
            scheduleAvailable: false,
          );
      _reports.removeWhere((r) => r.train.slug == entry.trainSlug);
      _reports.add(
        LiveReport(
          train: train,
          position: LivePosition(
            lat: entry.lat,
            lng: entry.lng,
            speedKmh: entry.speedKmh,
            reportedAt: entry.reportedAt,
            expiresAt: entry.expiresAt,
            isUserReported: true,
          ),
        ),
      );
      changed++;
    }
    if (changed > 0) notifyListeners();
    return changed;
  }

  /// Removes this device's active share for [trainSlug] (the user
  /// stopped sharing, or the train reached its destination). The
  /// map dot disappears immediately; a peer report for the same
  /// train, if any, returns on the next server fetch.
  void clearMyReport(String trainSlug) {
    final hadMine = _myReports.remove(trainSlug) != null;
    if (!hadMine) return;
    _reports.removeWhere((r) => r.train.slug == trainSlug);
    notifyListeners();
  }

  void pruneExpired({DateTime? now}) {
    final at = now ?? DateTime.now();
    final before = _reports.length;
    _reports.removeWhere((r) => !r.isActiveAt(at));
    _myReports.removeWhere((_, r) => !r.isActiveAt(at));
    if (_reports.length != before) notifyListeners();
  }

  /// Records a delay observation (max 50 kept, newest first).
  Future<void> recordDelay(DelayObservation observation) async {
    _delays.removeWhere(
      (d) =>
          d.trainSlug == observation.trainSlug &&
          d.stationSlug == observation.stationSlug &&
          d.observedAt.day == observation.observedAt.day,
    );
    _delays.insert(0, observation);
    if (_delays.length > 50) _delays.removeRange(50, _delays.length);
    await _persistDelays();
    notifyListeners();
  }

  List<DelayObservation> recentDelays({int limit = 10}) =>
      List<DelayObservation>.unmodifiable(_delays.take(limit));

  List<DelayObservation> delaysForTrain(String trainSlug) =>
      _delays.where((d) => d.trainSlug == trainSlug).toList();
}

/// One GPS sharing session started by this device.
///
/// Holds the train and the session start time only — coordinates
/// are deliberately NOT stored (no location history, Phase গ).
class _MyShareEvent {
  const _MyShareEvent({
    required this.trainSlug,
    required this.at,
  });

  final String trainSlug;
  final DateTime at;
}
