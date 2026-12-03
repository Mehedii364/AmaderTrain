import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';

/// In-app update checker (v2.11.0).
///
/// Free-store distribution means no store auto-update, so the
/// app checks the website's app-download endpoint (admin-set
/// latest version + download path) and prompts when a newer
/// version exists. The prompt shows once per version; "Later"
/// remembers that version. Offline or endpoint errors are
/// silent — the checker never blocks the app.
class UpdateInfo {
  const UpdateInfo({
    required this.latestVersion,
    required this.currentVersion,
    required this.downloadUrl,
    required this.note,
  });

  final String latestVersion;
  final String currentVersion;
  final String downloadUrl;
  final String note;
}

class UpdateService {
  UpdateService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 6),
            ));

  final Dio _dio;

  static const String _dismissedKey = 'update_dismissed_version';

  /// Returns update info when a newer version is published
  /// and not dismissed, else null.
  Future<UpdateInfo?> checkForUpdate() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final current = info.version;
      final response = await _dio.get<dynamic>(
        '${AppConfig.apiBaseUrl}/api/v1/app-download',
      );
      final data = response.data;
      if (data is! Map) return null;
      final enabled = data['enabled'] == true;
      final latest = (data['version'] ?? '').toString();
      if (!enabled || latest.isEmpty) return null;
      if (!isNewer(latest, current)) return null;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_dismissedKey) == latest) return null;
      final path = (data['download_path'] ?? 'download.php').toString();
      return UpdateInfo(
        latestVersion: latest,
        currentVersion: current,
        downloadUrl: '${AppConfig.apiBaseUrl}/$path',
        note: (data['note'] ?? '').toString(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> dismiss(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dismissedKey, version);
  }

  /// Numeric dotted-version compare: is [a] newer than [b]?
  static bool isNewer(String a, String b) {
    List<int> parts(String v) => v
        .split('+')
        .first
        .split('.')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final pa = parts(a);
    final pb = parts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final x = i < pa.length ? pa[i] : 0;
      final y = i < pb.length ? pb[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }
}
