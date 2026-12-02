import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/announcement_service.dart';

/// Eid special card — "ঈদ স্পেশাল".
///
/// Static general information about how Eid special trains and
/// ticket sales usually work, clearly labelled general info.
/// Specific dates are shown ONLY when an admin announcement
/// provides them (announcements are admin-managed) — dates are
/// never invented here.
class EidSpecialCard extends StatelessWidget {
  const EidSpecialCard({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final theme = Theme.of(context);
    final announcements =
        context.watch<AnnouncementService>().activeAnnouncements;

    return Card(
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
            if (announcements.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                strings.get('eid_latest_notice'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              for (final announcement in announcements)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.campaign_outlined),
                  title: Text(announcement.title),
                  subtitle: Text(announcement.body),
                ),
            ] else ...[
              const SizedBox(height: 8),
              Text(
                strings.get('eid_no_dates'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
