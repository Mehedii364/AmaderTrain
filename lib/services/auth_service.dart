import 'package:flutter/foundation.dart';

import '../models/user.dart';
import 'api_service.dart';

/// Holds the logged-in user and drives the auth screens.
///
/// On a 401 UNAUTHENTICATED from any API call, [ApiService] calls
/// [handleUnauthenticated], which clears the user so the UI shows login.
class AuthService extends ChangeNotifier {
  AuthService(this._api) {
    _api.onUnauthenticated = handleUnauthenticated;
  }

  final ApiService _api;

  User? _user;
  bool _loading = false;
  String? _error;

  User? get user => _user;
  bool get isLoggedIn => _user != null;
  bool get isLoading => _loading;
  String? get error => _error;

  /// Called by ApiService when the session is no longer authenticated.
  void handleUnauthenticated() {
    if (_user != null) {
      _user = null;
      _error = null;
      notifyListeners();
    }
  }

  /// Checks the current session (used at startup). A failure simply means
  /// the user is logged out — it is not an error state.
  Future<void> checkSession() async {
    try {
      _user = await _api.me();
    } on ApiException {
      _user = null;
    }
    notifyListeners();
  }

  Future<bool> login({required String email, required String password}) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _api.login(email: email, password: password);
      // The server rotates the CSRF token on login; refresh the cached one
      // so later writes (share-location, logout) don't fail with 403.
      try {
        await _api.refreshCsrfToken();
      } on ApiException {
        // Non-fatal: ApiService retries once on a stale token.
      }
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<bool> register({
    required String name,
    required String email,
    required String password,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _api.register(name: name, email: email, password: password);
      // Registration may log the user in (rotating the CSRF token); refresh
      // the cached one so later writes don't fail with 403.
      try {
        await _api.refreshCsrfToken();
      } on ApiException {
        // Non-fatal: ApiService retries once on a stale token.
      }
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  String? _info;

  /// Last informational message from the server (e.g. reset-code
  /// instructions) — shown by the forgot-password screen.
  String? get info => _info;

  /// Requests a password-reset code by email. Returns true when the
  /// request was accepted (the server answers generically either
  /// way); [info] carries the server's guidance text.
  Future<bool> forgotPassword({required String email}) async {
    _loading = true;
    _error = null;
    _info = null;
    notifyListeners();
    try {
      _info = await _api.forgotPassword(email: email);
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Completes the reset with the emailed code. On success the user
  /// returns to login and signs in with the new password.
  Future<bool> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    _loading = true;
    _error = null;
    _info = null;
    notifyListeners();
    try {
      _info = await _api.resetPassword(
        email: email,
        code: code,
        newPassword: newPassword,
      );
      _user = null; // server revoked all sessions
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    try {
      await _api.logout();
    } on ApiException {
      // Logging out locally even if the server call fails.
    }
    _user = null;
    _error = null;
    notifyListeners();
  }

  /// Changes the password. Returns false with [_error] set when the
  /// current password is wrong (server returns 422).
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _api.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Deletes the account server-side (irreversible). On success the
  /// local session is cleared; the caller wipes local data
  /// (LocalDataWipe) and navigates home.
  Future<bool> deleteAccount({required String password}) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _api.deleteAccount(password: password);
      _user = null;
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
