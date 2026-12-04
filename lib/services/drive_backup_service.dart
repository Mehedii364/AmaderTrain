import 'dart:convert';

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_service.dart';

/// Outcome of a Drive backup/restore attempt. [error] carries a
/// readable reason (sign-in failure code, network problem, …) so the
/// UI can show what actually went wrong instead of a generic
/// failure. [noBackup] distinguishes "signed in fine, but no backup
/// file exists yet" from a real failure.
class DriveResult {
  const DriveResult({
    required this.ok,
    this.count,
    this.error,
    this.noBackup = false,
    this.email,
  });

  final bool ok;
  final int? count;
  final String? error;
  final bool noBackup;

  /// Signed-in Google account email (sign-in results only).
  final String? email;
}

/// Direct Google Drive backup (v2.12.0, hardened v2.12.2).
///
/// One tap: the user signs in with Google in the app and
/// their backup JSON goes to their OWN Drive appDataFolder
/// (drive.appdata scope — the app can only see its own
/// backup file, nothing else in their Drive). Restore pulls
/// the same file back. Works even if the website is down.
/// Secrets (tokens/passwords) are excluded by
/// [BackupService] both ways. The file-based export/import
/// remains as a no-sign-in fallback.
class DriveBackupService {
  DriveBackupService({GoogleSignIn? signIn})
      : _signIn = signIn ??
            GoogleSignIn(scopes: const [drive.DriveApi.driveAppdataScope]);

  final GoogleSignIn _signIn;

  static const String _fileName = 'amader-train-backup.json';
  static const String _lastBackupKey = 'drive_backup_last_at';
  static const String _autoKey = 'drive_backup_auto';

  /// Email of the currently signed-in Google account, if any.
  /// Tries a silent sign-in so the settings screen can show the
  /// account without prompting.
  Future<String?> currentEmail() async {
    try {
      var account = _signIn.currentUser;
      account ??= await _signIn.signInSilently();
      return account?.email;
    } catch (_) {
      return null;
    }
  }

  /// Interactive Google sign-in. On success [DriveResult.email]
  /// carries the account; a cancelled sign-in reports
  /// error 'cancelled', other failures carry the platform error.
  Future<DriveResult> signInDetailed() async {
    try {
      final account = await _signIn.signIn();
      if (account == null) {
        return const DriveResult(ok: false, error: 'cancelled');
      }
      return DriveResult(ok: true, email: account.email);
    } catch (e) {
      return DriveResult(ok: false, error: _describe(e));
    }
  }

  Future<void> signOut() async {
    try {
      await _signIn.signOut();
    } catch (_) {
      // Signing out locally is enough; never block the UI.
    }
  }

  String _describe(Object e) {
    if (e is PlatformException) {
      final msg = (e.message ?? '').trim();
      return msg.isEmpty ? e.code : '${e.code}: $msg';
    }
    return e.toString();
  }

  Future<drive.DriveApi> _api() async {
    var account = _signIn.currentUser;
    account ??= await _signIn.signInSilently();
    account ??= await _signIn.signIn();
    if (account == null) {
      throw StateError('cancelled');
    }
    final client = await _signIn.authenticatedClient();
    if (client == null) {
      throw StateError('no_auth_client');
    }
    return drive.DriveApi(client);
  }

  Future<String?> _findFileId(drive.DriveApi api) async {
    final list = await api.files.list(
      spaces: 'appDataFolder',
      q: "name = '$_fileName'",
      $fields: 'files(id,name,modifiedTime)',
    );
    final files = list.files;
    if (files == null || files.isEmpty) return null;
    return files.first.id;
  }

  /// Uploads the current backup to Drive.
  Future<DriveResult> backupNow() async {
    try {
      final api = await _api();
      final (json, _) = await BackupService.buildBackupJson();
      final bytes = utf8.encode(json);
      final media = drive.Media(
        Stream.value(bytes),
        bytes.length,
        contentType: 'application/json',
      );
      final existingId = await _findFileId(api);
      if (existingId != null) {
        await api.files.update(drive.File(), existingId, uploadMedia: media);
      } else {
        final file = drive.File()
          ..name = _fileName
          ..parents = ['appDataFolder'];
        await api.files.create(file, uploadMedia: media);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
          _lastBackupKey, DateTime.now().millisecondsSinceEpoch);
      return const DriveResult(ok: true);
    } on StateError catch (e) {
      return DriveResult(ok: false, error: e.message);
    } catch (e) {
      return DriveResult(ok: false, error: _describe(e));
    }
  }

  /// Downloads the Drive backup and restores it.
  Future<DriveResult> restoreNow() async {
    try {
      final api = await _api();
      final id = await _findFileId(api);
      if (id == null) {
        return const DriveResult(ok: false, noBackup: true);
      }
      final media = await api.files.get(
        id,
        downloadOptions: drive.DownloadOptions.fullMedia,
      ) as drive.Media;
      final bytes = <int>[];
      await for (final chunk in media.stream) {
        bytes.addAll(chunk);
      }
      final count = await BackupService.restoreFromJson(utf8.decode(bytes));
      return DriveResult(ok: count > 0, count: count);
    } on StateError catch (e) {
      return DriveResult(ok: false, error: e.message);
    } catch (e) {
      return DriveResult(ok: false, error: _describe(e));
    }
  }

  Future<DateTime?> lastBackupAt() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_lastBackupKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<bool> autoEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoKey) ?? false;
  }

  Future<void> setAutoEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoKey, value);
  }

  /// Weekly auto-backup check (called on app start when
  /// enabled and a Google account is already signed in —
  /// never prompts).
  Future<void> maybeAutoBackup() async {
    try {
      if (!await autoEnabled()) return;
      final last = await lastBackupAt();
      if (last != null &&
          DateTime.now().difference(last) < const Duration(days: 7)) {
        return;
      }
      final account = await _signIn.signInSilently();
      if (account == null) return;
      await backupNow();
    } catch (_) {
      // Silent: auto-backup never blocks the app.
    }
  }
}
