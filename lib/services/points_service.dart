import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/points.dart';
import 'anonymous_id.dart';

/// Points ledger — community rewards, stored on-device in v1.
///
/// Awards are deduped by (type, refId, day): the same action for the
/// same thing on the same day awards points only once. Rules
/// (points per action) come from [PointsRules] and can be changed by
/// an admin (admin panel → Points rules; server enforced).
class PointsService extends ChangeNotifier {
  PointsService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;
  SharedPreferences? _prefsInstance;

  /// The injected prefs when provided, otherwise the platform
  /// instance (fetched once). Without this, a service created
  /// without injection silently persisted nothing.
  Future<SharedPreferences> _sp() async =>
      _prefsInstance ??= _prefs ?? await SharedPreferences.getInstance();

  static const String _eventsKey = 'points_events';
  static const String _rulesKey = 'points_rules';

  final List<PointEvent> _events = [];
  PointsRules _rules = const PointsRules();
  String _deviceId = '';

  PointsRules get rules => _rules;

  int get totalPoints =>
      _events.fold<int>(0, (sum, event) => sum + event.points);

  List<PointEvent> get events => List<PointEvent>.unmodifiable(_events);

  int countByType(PointType type) =>
      _events.where((e) => e.type == type).length;

  Future<void> load() async {
    final prefs = await _sp();
    _deviceId = await AnonymousId.get(prefs);
    final rulesRaw = prefs.getString(_rulesKey);
    if (rulesRaw != null && rulesRaw.isNotEmpty) {
      try {
        _rules = PointsRules.fromJson(
          jsonDecode(rulesRaw) as Map<String, dynamic>,
        );
      } catch (_) {
        _rules = const PointsRules();
      }
    }
    final raw = prefs.getString(_eventsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _events
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                PointEvent.fromJson,
              ),
        );
    } catch (_) {
      _events.clear();
    }
  }

  Future<void> _persist() async {
    final prefs = await _sp();
    await prefs.setString(
      _eventsKey,
      jsonEncode(_events.map((e) => e.toJson()).toList()),
    );
  }

  /// Awards points for an action. Returns the points awarded (0 when
  /// this action was already rewarded today — dedupe by refId).
  /// [refId] should identify the thing acted on, e.g.
  /// "vote:subarna-express:dhaka" or "share:701:2026-12-01".
  Future<int> award(PointType type, {String? refId}) async {
    final now = DateTime.now();
    if (refId != null) {
      final already = _events.any(
        (e) =>
            e.type == type &&
            e.refId == refId &&
            e.at.year == now.year &&
            e.at.month == now.month &&
            e.at.day == now.day,
      );
      if (already) return 0;
    }
    final points = _rules.pointsFor(type);
    _events.add(PointEvent(type: type, points: points, at: now, refId: refId));
    await _persist();
    notifyListeners();
    return points;
  }

  /// Admin: replaces the points rules (server-enforced via
  /// AdminService; this local copy is the v1 store).
  Future<void> setRules(PointsRules rules) async {
    _rules = rules;
    final prefs = await _sp();
    await prefs.setString(_rulesKey, jsonEncode(rules.toJson()));
    notifyListeners();
  }

  /// Local leaderboard: in v1 only this device is listed. The server
  /// leaderboard (all users) is specified in docs/live-api.md §10.
  List<LeaderboardEntry> localLeaderboard(String nickname) => [
        LeaderboardEntry(
          nickname: nickname,
          points: totalPoints,
          isMe: true,
        ),
      ];

  Future<void> clear() async {
    _events.clear();
    await _persist();
    notifyListeners();
  }
}
