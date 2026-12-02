import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/announcement_service.dart';
import '../services/eid_special_service.dart';

/// Eid special card — "ঈদ স্পেশাল" home entry (v2.0.9, feature H).
///
/// Tapping opens the Eid special screen (`/eid-special`, registered
/// by the coordinator in app.dart). Dates and trains appear ONLY
/// when an admin announcement provides them
/// ([EidSpecialService]); otherwise the card shows general
/// information and says no Eid announcement has arrived yet.
/// Dates are never invented here.
class EidSpecialCard extends StatelessWidget {
  const EidSpecialCard({super.key, this.onTap});

  /// Optional override for tests/previews. Defaults to navigating
  /// to `/eid-special`.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final theme = Theme.of(context);
    final data = const EidSpecialService()
        .current(context.watch<AnnouncementService>());

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap ?? () => Navigator.pushNamed(context, '/eid-special'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.celebration_outlined,
                      color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.get('eid_title'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  Chip(
                    label: Text(strings.get('eid_general_info')),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(strings.get('eid_info_body')),
              const SizedBox(height: 8),
              Text(
                strings.get('eid_ticket_tip'),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              if (data == null)
                Text(
                  strings.get('eid_no_dates'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else ...[
                if (data.hasDate) _countdownLine(context, appState, data),
                if (data.hasTrains) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.train_outlined,
                          size: 18, color: theme.colorScheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          strings.get('eid_trains_count', {
                            'count':
                                appState.formatNumber(data.trains.length),
                          }),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.campaign_outlined,
                        size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        data.announcement.title,
                        style: theme.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onTap ??
                      () => Navigator.pushNamed(context, '/eid-special'),
                  icon: const Icon(Icons.arrow_forward, size: 18),
                  label: Text(strings.get('eid_view_details')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _countdownLine(
    BuildContext context,
    AppState appState,
    EidSpecialData data,
  ) {
    final strings = appState.strings;
    final theme = Theme.of(context);
    final remaining = data.countdown() ?? Duration.zero;

    final String text;
    if (remaining <= Duration.zero) {
      text = strings.get('eid_today');
    } else if (remaining.inDays >= 1) {
      text = strings.get('eid_countdown_days', {
        'days': appState.formatNumber(remaining.inDays),
      });
    } else {
      text = strings.get('eid_countdown_hours', {
        'hours': appState.formatNumber(remaining.inHours),
        'mins': appState.formatNumber(remaining.inMinutes % 60),
      });
    }

    return Row(
      children: [
        Icon(Icons.hourglass_bottom_outlined,
            size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: theme.textTheme.bodyMedium),
        ),
      ],
    );
  }
}
