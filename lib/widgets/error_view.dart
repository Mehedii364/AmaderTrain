import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';

/// Localized, user-safe text for an [ApiException] (or any error).
///
/// Known error codes map to AppStrings so Bangla users never see raw
/// English service messages. Server-sent messages for unknown codes
/// are kept only as a last resort.
String localizedApiError(AppStrings strings, Object? error) {
  if (error is ApiException) {
    final code = error.code;
    if (code.startsWith('HTTP_')) {
      return strings.get('error_server_error', {
        'code': code.substring(5),
      });
    }
    return switch (code) {
      'NETWORK_ERROR' => strings.errorNetwork,
      'INVALID_RESPONSE' => strings.get('error_unexpected_response'),
      'CSRF_FAILED' => strings.get('error_secure_session'),
      'UNAUTHENTICATED' => strings.get('error_sign_in_first'),
      'FORBIDDEN' => strings.get('forbidden_detail'),
      'NOT_FOUND' => error.message.contains('Station')
          ? strings.get('error_station_not_found')
          : strings.get('error_train_not_found'),
      'UNKNOWN_TRAIN' => strings.get('share_error_unknown_train'),
      'TRAIN_NOT_RUNNING_TODAY' =>
        strings.get('share_error_not_running_today'),
      'OUT_OF_RANGE' => strings.get('share_error_out_of_range'),
      'IMPLAUSIBLE_SPEED' => strings.get('share_error_implausible_speed'),
      'STALE_REPORT' => strings.get('share_error_stale_report'),
      'PHOTO_REQUIRED' => strings.get('photo_need_photo'),
      'UNKNOWN_ERROR' => strings.errorGeneric,
      _ => error.message.isNotEmpty ? error.message : strings.errorGeneric,
    };
  }
  return strings.errorGeneric;
}

/// Error view with a retry button. Shows only a user-safe message —
/// never a stack trace.
class ErrorView extends StatelessWidget {
  const ErrorView({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(strings.retry),
            ),
          ],
        ),
      ),
    );
  }
}
