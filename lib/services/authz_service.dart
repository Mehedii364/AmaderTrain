import 'package:flutter/foundation.dart';

import '../models/admin.dart';
import '../models/user.dart';
import 'api_service.dart';
import 'auth_service.dart';

/// Authorization — "what can you do?" (AuthZ).
///
/// Authentication ("who are you?") lives in AuthService: the logged-in
/// [User] and its server-issued `role`. This service maps that role to
/// permissions using the matrix in `lib/models/admin.dart`.
///
/// **Client checks here are UI gating ONLY.** They hide or disable
/// admin buttons so users don't tap into actions they can't do. The
/// real enforcement is server-side: every admin endpoint re-checks the
/// session + role and returns 401 (not logged in) or 403 (logged in
/// but not allowed). AdminService surfaces those errors and the admin
/// panel shows them distinctly. Never add a client-side "make me admin"
/// path — roles are granted server-side by an existing admin.
class AuthZService extends ChangeNotifier {
  AuthZService(this._auth) {
    _auth.addListener(notifyListeners);
  }

  final AuthService _auth;

  User? get user => _auth.user;

  bool get isLoggedIn => _auth.isLoggedIn;

  AppRole get role => AppRoleKey.fromKey(_auth.user?.role);

  bool get isAdmin => role == AppRole.admin;

  bool get isModerator => role == AppRole.moderator;

  bool get isStaff => isAdmin || isModerator;

  /// Whether the current role may open the admin panel (staff only).
  bool get canOpenPanel => isStaff;

  /// UI gating only — see the class docs.
  bool hasPermission(AdminPermission permission) =>
      RolePermissions.can(role, permission);

  /// Throws [ApiException] 403 FORBIDDEN when the role lacks the
  /// permission, 401 UNAUTHENTICATED when not logged in. Callers use
  /// this before attempting an admin action so the UI can show the
  /// right state; the server still re-checks on every request.
  void requirePermission(AdminPermission permission) {
    if (!isLoggedIn) {
      throw const ApiException(
        code: 'UNAUTHENTICATED',
        message: 'Please sign in first.',
        statusCode: 401,
      );
    }
    if (!hasPermission(permission)) {
      throw const ApiException(
        code: 'FORBIDDEN',
        message: 'Your account does not have this permission.',
        statusCode: 403,
      );
    }
  }

  @override
  void dispose() {
    _auth.removeListener(notifyListeners);
    super.dispose();
  }
}
