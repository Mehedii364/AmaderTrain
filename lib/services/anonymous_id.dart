import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

/// One anonymous device id shared by the community features
/// (chat, votes, lost & found, crowding). Random, stored on-device,
/// never linked to a name, phone or account.
class AnonymousId {
  AnonymousId._();

  static String? _cached;

  static Future<String> get(SharedPreferences? prefs) async {
    if (_cached != null) return _cached!;
    var id = prefs?.getString('anonymous_device_id');
    if (id == null || id.isEmpty) {
      final random = math.Random();
      final parts = List<int>.generate(16, (_) => random.nextInt(256));
      id = parts.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      await prefs?.setString('anonymous_device_id', id);
    }
    _cached = id;
    return id;
  }

  /// Stable 4-digit nickname number derived from the device id.
  static String nicknameNumber(String deviceId) {
    var hash = 0;
    for (final code in deviceId.codeUnits) {
      hash = (hash * 31 + code) % 100000;
    }
    return (1000 + (hash % 9000)).toString();
  }
}
