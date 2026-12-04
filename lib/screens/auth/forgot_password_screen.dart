import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/app_state.dart';
import '../../services/auth_service.dart';

/// Two-step password reset: request a 6-digit code by email, then
/// enter the code with a new password. The server answers the code
/// request generically (it never reveals whether the account
/// exists); its guidance text is shown verbatim.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailFormKey = GlobalKey<FormState>();
  final _resetFormKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _codeSent = false;

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (!_emailFormKey.currentState!.validate()) return;
    final auth = context.read<AuthService>();
    final ok = await auth.forgotPassword(email: _emailController.text.trim());
    if (!mounted) return;
    if (ok) setState(() => _codeSent = true);
  }

  Future<void> _reset() async {
    if (!_resetFormKey.currentState!.validate()) return;
    final auth = context.read<AuthService>();
    final strings = context.read<AppState>().strings;
    final ok = await auth.resetPassword(
      email: _emailController.text.trim(),
      code: _codeController.text.trim(),
      newPassword: _newPasswordController.text,
    );
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('reset_success'))),
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final auth = context.watch<AuthService>();

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('forgot_title'))),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(strings.get('forgot_sub')),
          const SizedBox(height: 16),
          Form(
            key: _emailFormKey,
            child: Column(
              children: [
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: strings.get('email')),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return strings.get('field_required');
                    }
                    if (!value.contains('@')) {
                      return strings.get('invalid_email');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: auth.isLoading ? null : _sendCode,
                    child: auth.isLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(strings.get('send_code')),
                  ),
                ),
              ],
            ),
          ),
          if (auth.info != null && auth.info!.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(auth.info!),
          ],
          if (_codeSent) ...[
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 8),
            Form(
              key: _resetFormKey,
              child: Column(
                children: [
                  TextFormField(
                    controller: _codeController,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration:
                        InputDecoration(labelText: strings.get('reset_code')),
                    validator: (value) {
                      if (value == null ||
                          !RegExp(r'^\d{6}$').hasMatch(value.trim())) {
                        return strings.get('invalid_code');
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _newPasswordController,
                    obscureText: true,
                    decoration:
                        InputDecoration(labelText: strings.get('new_password')),
                    validator: (value) {
                      if (value == null || value.length < 8) {
                        return strings.get('password_too_short');
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _confirmPasswordController,
                    obscureText: true,
                    decoration: InputDecoration(
                        labelText: strings.get('confirm_password')),
                    validator: (value) {
                      if (value != _newPasswordController.text) {
                        return strings.get('password_mismatch');
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: auth.isLoading ? null : _reset,
                      child: auth.isLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(strings.get('reset_password_btn')),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (auth.error != null) ...[
            const SizedBox(height: 16),
            Text(
              auth.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}
