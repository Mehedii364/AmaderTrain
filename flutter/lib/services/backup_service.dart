import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User-data backup (v2.9.0).
///
/// Export: every SharedPreferences value EXCEPT secrets
/// (tokens, passwords, auth/session keys) is written to a
/// JSON file and handed to the system share sheet — the
/// user can save it to Google Drive, WhatsApp, anywhere.
/// Import: pick that file back; values are restored
/// (secrets are never restored either).
///
/// Direct one-tap Google Drive sync needs a Google OAuth
/// client (Firebase project) and activates with it; the
/// file route works today with no account at all.
class BackupService {
  static const _format = 'amader-train-backup';
  static const _version = 1;

  static bool _isSecret(String key) {
    final k = key.toLowerCase();
    return k.contains('token') ||
        k.contains('password') ||
        k.contains('auth') ||
        k.contains('session') ||
        k.contains('secret') ||
        k.contains('cookie') ||
        // v2.16.0 Fast Ticket: passenger profiles hold NID/mobile
        // and are promised on-device only — never back them up.
        k.startsWith('fast_ticket_');
  }

  /// Builds the backup JSON. Returns (json, itemCount).
  static Future<(String, int)> buildBackupJson() async {
    final prefs = await SharedPreferences.getInstance();
    final data = <String, dynamic>{};
    for (final key in prefs.getKeys()) {
      if (_isSecret(key)) continue;
      final value = prefs.get(key);
      if (value == null) continue;
      data[key] = value;
    }
    final payload = {
      'format': _format,
      'version': _version,
      'created_at': DateTime.now().toIso8601String(),
      'data': data,
    };
    return (const JsonEncoder.withIndent('  ').convert(payload), data.length);
  }

  /// Exports and opens the share sheet (Drive included).
  /// Returns the number of backed-up items, or -1 on error.
  static Future<int> exportAndShare() async {
    try {
      final (json, count) = await buildBackupJson();
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .substring(0, 10);
      final file = File('${dir.path}/amader-train-backup-$stamp.json');
      await file.writeAsString(json);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: 'Amader Train backup $stamp',
      );
      return count;
    } catch (_) {
      return -1;
    }
  }

  /// Lets the user pick a backup file and restores it.
  /// Returns restored count, 0 = cancelled, -1 = invalid.
  static Future<int> importFromFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return 0;
      final bytes = picked.files.single.bytes;
      if (bytes == null) return -1;
      return restoreFromJson(utf8.decode(bytes));
    } catch (_) {
      return -1;
    }
  }

  /// Restores values from backup JSON text.
  /// Returns restored count, or -1 when the file is invalid.
  static Future<int> restoreFromJson(String text) async {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return -1;
      if (decoded['format'] != _format) return -1;
      final data = decoded['data'];
      if (data is! Map) return -1;
      final prefs = await SharedPreferences.getInstance();
      var count = 0;
      for (final entry in data.entries) {
        final key = entry.key.toString();
        if (_isSecret(key)) continue;
        final value = entry.value;
        if (value is String) {
          await prefs.setString(key, value);
        } else if (value is bool) {
          await prefs.setBool(key, value);
        } else if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is List) {
          await prefs.setStringList(
              key, value.map((e) => e.toString()).toList());
        } else {
          continue;
        }
        count++;
      }
      return count;
    } catch (_) {
      return -1;
    }
  }
}
