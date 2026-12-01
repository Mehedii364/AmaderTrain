import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/auth_service.dart';

/// Sign-in gate for features that need an account.
///
/// Guests can use search, schedules, station boards and the live map
/// without an account. Profile, points sync, chat posting, Lost & Found
/// posting and ratings need sign-in. When a guest reaches a gated
/// feature, [SignInGate.ensure] shows this dialog: sign in / register,
/// or "Continue as guest" — guest activity stays on this device only
/// and is clearly labelled as such.
class SignInGate {
  SignInGate._();

  /// Returns true when the caller may proceed (signed in, or the user
  /// chose guest-continue for this session). Returns false when the
  /// user dismissed the dialog.
  static Future<bool> ensure(BuildContext context) async {
    final auth = context.read<AuthService>();
    if (auth.isLoggedIn) return true;
    final strings = context.read<AppState>().strings;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.get('sign_in_required')),
        content: Text(strings.get('sign_in_required_detail')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'guest'),
            child: Text(strings.get('continue_as_guest')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'login'),
            child: Text(strings.get('login')),
          ),
        ],
      ),
    );
    if (choice == 'login') {
      if (context.mounted) {
        await Navigator.pushNamed(context, '/login');
      }
      return context.mounted && context.read<AuthService>().isLoggedIn;
    }
    return choice == 'guest';
  }
}
