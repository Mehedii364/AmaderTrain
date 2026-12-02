import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/live_report.dart';

/// On-device cache of the last successful live responses.
///
/// When the server is unreachable, the app shows the cached live
/// position (while it is still within its expiry) labelled with the
/// "সর্বশেষ হালনাগাদ" (last updated) time — never presented as
/// fresh live data. Expired cache entries are dropped, so a frozen
/// dot can never linger.
class LiveCacheService {
  LiveCacheService({SharedPreferences? prefs}) : _prefs = prefs;

  SharedPreferences? _prefs;

  static const String _key = 'live_cache_v1';

  /// In-memory mirror: slug -> (position, cachedAt).
  final Map<String, ({LivePosition position, DateTime cachedAt})> _entries =
      {};

  Future<SharedPreferences> _sp() async =>
      _prefs ??= await SharedPreferences.getInstance();

  Future<void> load() async {
    try {
      final prefs = await _sp();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final now = DateTime.now();
      decoded.forEach((slug, value) {
        if (value is! Map<String, dynamic>) return;
        final positionJson = value['position'];
        final cachedAt = DateTime.tryParse(value['cached_at'] as String? ?? '');
        if (positionJson is! Map<String, dynamic> || cachedAt == null) return;
        final position = LivePosition.fromJson(positionJson);
        if (position.isActiveAt(now)) {
          _entries[slug] = (position: position, cachedAt: cachedAt);
        }
      });
    } catch (_) {
      // A corrupt cache must never break startup.
      _entries.clear();
    }
  }

  /// Stores a fresh server live position for [slug].
  Future<void> store(String slug, LivePosition position) async {
    _entries[slug] = (position: position, cachedAt: DateTime.now());
    await _persist();
  }

  /// The cached position for [slug] when one exists and is still
  /// within its expiry at [now]; null otherwise.
  ({LivePosition position, DateTime cachedAt})? freshEntry(
    String slug, {
    DateTime? now,
  }) {
    final entry = _entries[slug];
    if (entry == null) return null;
    if (!entry.position.isActiveAt(now ?? DateTime.now())) return null;
    return entry;
  }

  /// All still-active cached entries (for the live list offline).
  Map<String, ({LivePosition position, DateTime cachedAt})> activeEntries({
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return {
      for (final entry in _entries.entries)
        if (entry.value.position.isActiveAt(at)) entry.key: entry.value,
    };
  }

  Future<void> _persist() async {
    try {
      final prefs = await _sp();
      final now = DateTime.now();
      _entries.removeWhere((_, e) => !e.position.isActiveAt(now));
      final encoded = jsonEncode({
        for (final entry in _entries.entries)
          entry.key: {
            'position': entry.value.position.toJson(),
            'cached_at': entry.value.cachedAt.toIso8601String(),
          },
      });
      await prefs.setString(_key, encoded);
    } catch (_) {
      // Best-effort: cache persistence never blocks the UI.
    }
  }
}

/// Pure stamping helper (unit-tested): a cached entry is usable
/// only while its position is unexpired AND the cache itself is
/// younger than [maxAge] — stale caches are treated as no data.
bool isCacheUsable({
  required LivePosition position,
  required DateTime cachedAt,
  required DateTime now,
  Duration maxAge = const Duration(minutes: 30),
}) {
  if (!position.isActiveAt(now)) return false;
  return now.difference(cachedAt) <= maxAge;
}
