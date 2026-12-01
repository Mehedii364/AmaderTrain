import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_profile.dart';

/// User profile storage (on-device in v1).
///
/// The photo is picked from the gallery and copied into the app's
/// documents directory; only the local path is stored. Phone/email are
/// optional and private — never shown to other users.
class ProfileService extends ChangeNotifier {
  ProfileService({SharedPreferences? prefs}) : _prefs = prefs;

  final SharedPreferences? _prefs;

  static const String _profileKey = 'user_profile';

  UserProfile? _profile;

  UserProfile? get profile => _profile;

  bool get hasProfile => _profile != null;

  Future<void> load() async {
    final raw = _prefs?.getString(_profileKey);
    if (raw == null || raw.isEmpty) return;
    try {
      _profile = UserProfile.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      _profile = null;
    }
  }

  Future<void> _persist() async {
    if (_profile == null) {
      await _prefs?.remove(_profileKey);
      return;
    }
    await _prefs?.setString(_profileKey, jsonEncode(_profile!.toJson()));
  }

  Future<void> save(UserProfile profile) async {
    _profile = profile;
    await _persist();
    notifyListeners();
  }

  Future<void> update({
    String? displayName,
    String? phone,
    String? email,
    String? homeStationSlug,
    String? homeStationNameEn,
  }) async {
    final current = _profile;
    if (current == null) return;
    _profile = current.copyWith(
      displayName: displayName,
      phone: phone,
      email: email,
      homeStationSlug: homeStationSlug,
      homeStationNameEn: homeStationNameEn,
    );
    await _persist();
    notifyListeners();
  }

  /// Picks a photo from the gallery and stores a local copy.
  /// Returns the stored path, or null when the user cancels / it fails.
  /// NOTE: not tested on a real device (no device builds here).
  Future<String?> pickPhoto() async {
    try {
      final picker = ImagePicker();
      final picked =
          await picker.pickImage(source: ImageSource.gallery, maxWidth: 1024);
      if (picked == null) return null;
      final dir = await getApplicationDocumentsDirectory();
      final target = File('${dir.path}/profile_photo.jpg');
      await File(picked.path).copy(target.path);
      final current = _profile;
      if (current != null) {
        _profile = current.copyWith(photoPath: target.path);
        await _persist();
        notifyListeners();
      }
      return target.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> removePhoto() async {
    final current = _profile;
    if (current == null) return;
    final path = current.photoPath;
    if (path != null) {
      try {
        await File(path).delete();
      } catch (_) {
        // File may already be gone; the profile update still applies.
      }
    }
    _profile = current.copyWith(clearPhoto: true);
    await _persist();
    notifyListeners();
  }

  Future<void> clear() async {
    _profile = null;
    await _persist();
    notifyListeners();
  }
}
