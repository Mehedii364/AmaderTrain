import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Travel diary — "যাত্রীর ডায়েরি".
///
/// Local-only journey entries: train, date, from→to, notes and an
/// optional photo (copied into the app documents directory so it
/// survives cache clears). Stored on-device; nothing is uploaded.

class DiaryEntry {
  const DiaryEntry({
    required this.id,
    required this.trainLabel,
    required this.dateIso,
    required this.fromLabel,
    required this.toLabel,
    this.trainSlug,
    this.notes = '',
    this.photoPath,
    required this.createdAt,
  });

  final String id;
  final String? trainSlug;
  final String trainLabel;

  /// Journey date (yyyy-MM-dd).
  final String dateIso;
  final String fromLabel;
  final String toLabel;
  final String notes;

  /// Absolute path of the copied photo in app documents, if any.
  final String? photoPath;
  final DateTime createdAt;

  DiaryEntry copyWith({
    String? trainLabel,
    String? dateIso,
    String? fromLabel,
    String? toLabel,
    String? notes,
    String? photoPath,
  }) =>
      DiaryEntry(
        id: id,
        trainSlug: trainSlug,
        trainLabel: trainLabel ?? this.trainLabel,
        dateIso: dateIso ?? this.dateIso,
        fromLabel: fromLabel ?? this.fromLabel,
        toLabel: toLabel ?? this.toLabel,
        notes: notes ?? this.notes,
        photoPath: photoPath ?? this.photoPath,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'train_slug': trainSlug,
        'train_label': trainLabel,
        'date': dateIso,
        'from_label': fromLabel,
        'to_label': toLabel,
        'notes': notes,
        'photo_path': photoPath,
        'created_at': createdAt.toIso8601String(),
      };

  factory DiaryEntry.fromJson(Map<String, dynamic> json) => DiaryEntry(
        id: json['id'] as String? ?? '',
        trainSlug: json['train_slug'] as String?,
        trainLabel: json['train_label'] as String? ?? '',
        dateIso: json['date'] as String? ?? '',
        fromLabel: json['from_label'] as String? ?? '',
        toLabel: json['to_label'] as String? ?? '',
        notes: json['notes'] as String? ?? '',
        photoPath: json['photo_path'] as String?,
        createdAt:
            DateTime.tryParse(json['created_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// Validates a diary entry before saving (pure, unit-tested):
/// train label and both stations are required; the date must parse.
bool isValidDiaryEntry({
  required String trainLabel,
  required String dateIso,
  required String fromLabel,
  required String toLabel,
}) {
  if (trainLabel.trim().isEmpty) return false;
  if (fromLabel.trim().isEmpty || toLabel.trim().isEmpty) return false;
  return DateTime.tryParse(dateIso) != null;
}

class DiaryService extends ChangeNotifier {
  DiaryService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;
  static const String _key = 'travel_diary';

  final List<DiaryEntry> _entries = [];

  List<DiaryEntry> get entries => List<DiaryEntry>.unmodifiable(_entries);

  DiaryEntry? byId(String id) {
    for (final entry in _entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  Future<void> load() async {
    final raw = _prefs?.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      _entries
        ..clear()
        ..addAll(
          list.whereType<Map<String, dynamic>>().map(DiaryEntry.fromJson),
        );
      _entries.sort((a, b) => b.dateIso.compareTo(a.dateIso));
    } catch (_) {
      _entries.clear();
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(
      _key,
      jsonEncode(_entries.map((e) => e.toJson()).toList()),
    );
  }

  /// Copies a picked photo into app documents and returns the new
  /// path (null on failure — the entry can still save without it).
  Future<String?> copyPhoto(String sourcePath, String entryId) async {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/diary');
      await dir.create(recursive: true);
      final ext = sourcePath.contains('.')
          ? sourcePath.substring(sourcePath.lastIndexOf('.'))
          : '.jpg';
      final target = '${dir.path}/$entryId$ext';
      await File(sourcePath).copy(target);
      return target;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(DiaryEntry entry) async {
    _entries.removeWhere((e) => e.id == entry.id);
    _entries.insert(0, entry);
    _entries.sort((a, b) => b.dateIso.compareTo(a.dateIso));
    await _persist();
    notifyListeners();
  }

  Future<void> delete(String id) async {
    final entry = byId(id);
    _entries.removeWhere((e) => e.id == id);
    await _persist();
    notifyListeners();
    final photo = entry?.photoPath;
    if (photo != null) {
      try {
        await File(photo).delete();
      } catch (_) {
        // Photo already gone — fine.
      }
    }
  }
}
