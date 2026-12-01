import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/admin.dart';
import '../models/points.dart';
import 'api_service.dart';
import 'authz_service.dart';

/// Admin actions — the client half of the RBAC contract.
///
/// Every method here:
/// 1. Checks the permission client-side FIRST (AuthZService) so the UI
///    can show 401/403 immediately without a wasted request.
/// 2. Calls the server, which re-checks the session + role and returns
///    401 UNAUTHENTICATED or 403 FORBIDDEN. Those errors are surfaced
///    as-is — the client never retries an admin call with a different
///    role and never hides a 403 as a generic error.
///
/// In v1 (no server) the calls fail with NETWORK_ERROR when offline;
/// the admin panel then applies the action LOCALLY and marks it
/// "pending server confirmation". Local application is a v1 demo
/// convenience only — the server remains the source of truth.
class AdminService extends ChangeNotifier {
  AdminService(this._api, this._authz, {SharedPreferences? prefs})
      : _prefs = prefs;

  final ApiService _api;
  final AuthZService _authz;
  final SharedPreferences? _prefs;

  static const String _blockedKey = 'admin_local_blocked';
  static const String _verifiedKey = 'admin_verified_reports';

  /// Local demo stores (v1, no server): blocked user ids and verified
  /// report ids. The server is the source of truth; these are only a
  /// local preview until the server confirms.
  final Set<int> _localBlocked = {};
  final Set<String> _verifiedReports = {};

  Future<void> load() async {
    final blocked = _prefs?.getStringList(_blockedKey);
    if (blocked != null) {
      _localBlocked.addAll(blocked.map((e) => int.tryParse(e) ?? -1).where((e) => e >= 0));
    }
    final verified = _prefs?.getStringList(_verifiedKey);
    if (verified != null) _verifiedReports.addAll(verified);
  }

  bool isLocallyBlocked(int userId) => _localBlocked.contains(userId);

  Future<void> setLocalBlocked(int userId, bool blocked) async {
    if (blocked) {
      _localBlocked.add(userId);
    } else {
      _localBlocked.remove(userId);
    }
    await _prefs?.setStringList(
      _blockedKey,
      _localBlocked.map((e) => '$e').toList(),
    );
    notifyListeners();
  }

  bool isVerified(String reportId) => _verifiedReports.contains(reportId);

  Future<void> setLocalVerified(String reportId, bool verified) async {
    if (verified) {
      _verifiedReports.add(reportId);
    } else {
      _verifiedReports.remove(reportId);
    }
    await _prefs?.setStringList(_verifiedKey, _verifiedReports.toList());
    notifyListeners();
  }

  /// True when the current user may open the admin panel at all.
  bool get canOpenPanel => _authz.isStaff;

  Future<Map<String, dynamic>> dashboard() async {
    _authz.requirePermission(AdminPermission.viewDashboard);
    return _api.adminDashboard();
  }

  Future<List<AdminUser>> listUsers({int page = 1}) async {
    _authz.requirePermission(AdminPermission.manageUsers);
    final result = await _api.adminListUsers(page: page);
    return result.items;
  }

  Future<AdminUser> setUserBlocked({
    required int userId,
    required bool blocked,
  }) async {
    _authz.requirePermission(AdminPermission.blockUsers);
    return _api.adminSetUserBlocked(userId: userId, blocked: blocked);
  }

  Future<AdminUser> setUserRole({
    required int userId,
    required AppRole role,
  }) async {
    _authz.requirePermission(AdminPermission.manageUsers);
    return _api.adminSetUserRole(userId: userId, role: role.key);
  }

  Future<void> moderate({
    required String kind,
    required String itemId,
    required bool approved,
  }) async {
    final permission = switch (kind) {
      'chat' => AdminPermission.moderateChat,
      'lost_found' => AdminPermission.moderateLostFound,
      'rating' => AdminPermission.moderateRatings,
      _ => AdminPermission.moderateChat,
    };
    _authz.requirePermission(permission);
    await _api.adminModerate(kind: kind, itemId: itemId, approved: approved);
  }

  Future<void> verifyReport({
    required String reportId,
    required bool verified,
  }) async {
    _authz.requirePermission(AdminPermission.verifyReports);
    await _api.adminVerifyReport(reportId: reportId, verified: verified);
  }

  Future<void> updateData({
    required String kind,
    required String id,
    required Map<String, dynamic> changes,
  }) async {
    _authz.requirePermission(AdminPermission.manageData);
    await _api.adminUpdateData(kind: kind, id: id, changes: changes);
  }

  Future<void> sendAnnouncement({
    required String title,
    required String body,
  }) async {
    _authz.requirePermission(AdminPermission.sendAnnouncements);
    await _api.adminSendAnnouncement(title: title, body: body);
  }

  Future<PointsRules> getPointsRules() async {
    _authz.requirePermission(AdminPermission.configurePoints);
    return _api.adminGetPointsRules();
  }

  Future<PointsRules> setPointsRules(PointsRules rules) async {
    _authz.requirePermission(AdminPermission.configurePoints);
    return _api.adminSetPointsRules(rules);
  }
}
