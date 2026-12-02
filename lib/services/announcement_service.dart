import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/announcement.dart';

/// Announcements — notices from admins to all users.
///
/// Created in the admin panel (permission: sendAnnouncements). In v1
/// announcements are local; the server feed is GET /api/v1/announcements.
class AnnouncementService extends ChangeNotifier {
  AnnouncementService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _announcementsKey = 'announcements';
  static const String _dismissedKey = 'announcements_dismissed';

  final List<Announcement> _announcements = [];
  final Set<String> _dismissed = {};

  List<Announcement> get activeAnnouncements => _announcements
      .where((a) => a.active && !_dismissed.contains(a.id))
      .toList();

  List<Announcement> get all => List<Announcement>.unmodifiable(_announcements);

  Future<void> load() async {
    final raw = _prefs?.getString(_announcementsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        _announcements
          ..clear()
          ..addAll(
            list.whereType<Map<String, dynamic>>().map(
                  Announcement.fromJson,
                ),
          );
      } catch (_) {
        _announcements.clear();
      }
    }
    final dismissed = _prefs?.getStringList(_dismissedKey);
    if (dismissed != null) _dismissed.addAll(dismissed);
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _announcementsKey,
      jsonEncode(_announcements.map((a) => a.toJson()).toList()),
    );
    await _prefs?.setStringList(_dismissedKey, _dismissed.toList());
  }

  /// Creates an announcement. The Eid parameters are optional and
  /// backward-compatible: existing callers passing only
  /// title/body/createdBy keep working, and admins may instead embed
  /// `EID_DATE:` / `TRAIN:` lines in [body] (see
  /// models/announcement.dart). When [eventDate] is given it is
  /// normalised to local midnight; [kind] is stored lower-cased.
  Future<Announcement> add({
    required String title,
    required String body,
    required String createdBy,
    String? kind,
    DateTime? eventDate,
    List<EidTrainInfo> eidTrains = const [],
    DateTime? until,
  }) async {
    final normalizedKind = kind?.trim().toLowerCase();
    final announcement = Announcement(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      title: title.trim(),
      body: body.trim(),
      createdBy: createdBy,
      createdAt: DateTime.now(),
      kind: (normalizedKind == null || normalizedKind.isEmpty)
          ? null
          : normalizedKind,
      eventDate: eventDate == null
          ? null
          : DateTime(eventDate.year, eventDate.month, eventDate.day),
      eidTrains: eidTrains,
      until: until,
    );
    _announcements.insert(0, announcement);
    await _persist();
    notifyListeners();
    return announcement;
  }

  Future<void> deactivate(String id) async {
    final index = _announcements.indexWhere((a) => a.id == id);
    if (index < 0) return;
    _announcements[index] = _announcements[index].copyWith(active: false);
    await _persist();
    notifyListeners();
  }

  Future<void> dismiss(String id) async {
    _dismissed.add(id);
    await _persist();
    notifyListeners();
  }

  Future<void> clear() async {
    _announcements.clear();
    _dismissed.clear();
    await _persist();
    notifyListeners();
  }
}
