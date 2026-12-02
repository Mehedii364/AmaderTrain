import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/push_notification_service.dart';

/// Push-notification settings card (feature K, v2.0.9).
///
/// Shows the honest push status (active / not set up in this build /
/// permission off), the master enable switch, and per-train topic
/// toggles for [trains] (the coordinator passes the user's favourite
/// trains). Choices are saved even when Firebase is not configured
/// yet and take effect after the setup in FIREBASE-SETUP-BANGLA.md
/// plus a rebuild.
///
/// The card never claims push is active unless
/// [PushNotificationService.isPushActive] is true; until then it
/// explains that alerts are checked in-app (polling fallback) and
/// that delay alerts are passenger-reported.
class PushSettingsCard extends StatelessWidget {
  const PushSettingsCard({super.key, required this.trains});

  /// Trains the user can follow for push alerts.
  final List<TrainSummary> trains;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final push = context.watch<PushNotificationService>();
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  push.isPushActive
                      ? Icons.notifications_active
                      : Icons.notifications_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('push_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('push_subtitle'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _statusRow(context, push),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.get('push_enable')),
              value: push.isEnabled,
              onChanged: (value) => push.setEnabled(value),
            ),
            if (push.shouldUsePollingFallback) ...[
              Text(
                strings.get('push_polling_note'),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
            ],
            Text(
              strings.get('push_delay_note'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Text(
              strings.get('push_trains_title'),
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('push_trains_note'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (trains.isEmpty)
              Text(strings.get('push_no_trains'))
            else
              ...trains.map(
                (train) => SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${train.nameFor(lang)} (${train.trainNumber})',
                  ),
                  value: push.isSubscribedToTrain(train.slug),
                  onChanged: push.isEnabled
                      ? (value) => value
                          ? push.subscribeToTrain(train.slug)
                          : push.unsubscribeFromTrain(train.slug)
                      : null,
                ),
              ),
            if (push.token != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${strings.get('push_device_token')}: '
                      '${_shortToken(push.token!)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: push.token!),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(strings.get('push_token_copied')),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(strings.get('push_copy_token')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusRow(BuildContext context, PushNotificationService push) {
    final strings = context.read<AppState>().strings;
    final theme = Theme.of(context);

    final (IconData icon, String text, String? note) = switch (push.status) {
      PushStatus.ready => (
          Icons.check_circle_outline,
          push.isEnabled
              ? strings.get('push_status_ready')
              : strings.get('push_status_off'),
          null,
        ),
      PushStatus.notConfigured => (
          Icons.info_outline,
          strings.get('push_status_not_configured'),
          strings.get('push_not_configured_note'),
        ),
      PushStatus.denied => (
          Icons.notifications_off,
          strings.get('push_status_denied'),
          strings.get('push_denied_note'),
        ),
      PushStatus.unavailable => (
          Icons.error_outline,
          strings.get('push_status_unavailable'),
          null,
        ),
      PushStatus.initializing => (
          Icons.hourglass_empty,
          strings.get('push_status_checking'),
          null,
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: theme.textTheme.bodyMedium),
            ),
          ],
        ),
        if (note != null) ...[
          const SizedBox(height: 4),
          Text(note, style: theme.textTheme.bodySmall),
        ],
        if (push.status == PushStatus.denied) ...[
          const SizedBox(height: 4),
          TextButton(
            onPressed: push.openNotificationSettings,
            child: Text(strings.get('open_settings')),
          ),
        ],
      ],
    );
  }

  static String _shortToken(String token) =>
      token.length <= 16 ? token : '${token.substring(0, 16)}…';
}
