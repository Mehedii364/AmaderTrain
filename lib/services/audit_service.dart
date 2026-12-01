import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/audit_log.dart';

/// Audit log — every admin data change, with who/when.
///
/// Appended by the admin panel's data-management actions (and mirrored
/// server-side by each admin data endpoint). Shown in the admin panel's
/// Audit tab. Newest first, capped at 200 entries.
class AuditService extends ChangeNotifier {
  AuditService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _logKey = 'audit_log';

  final List<AuditLogEntry> _entries = [];

  List<AuditLogEntry> get entries => List<AuditLogEntry>.unmodifiable(_entries);

  Future<void> load() async {
    final raw = _prefs?.getString(_logKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _entries
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(
                AuditLogEntry.fromJson,
              ),
        );
    } catch (_) {
      _entries.clear();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _logKey,
      jsonEncode(_entries.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> log({
    required String actor,
    required String action,
    required String target,
    required String details,
  }) async {
    _entries.insert(
      0,
      AuditLogEntry(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        actor: actor,
        action: action,
        target: target,
        details: details,
        at: DateTime.now(),
      ),
    );
    if (_entries.length > 200) _entries.removeRange(200, _entries.length);
    await _persist();
    notifyListeners();
  }

  Future<void> clear() async {
    _entries.clear();
    await _persist();
    notifyListeners();
  }
}
