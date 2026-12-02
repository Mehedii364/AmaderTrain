import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/announcement.dart';
import '../providers/app_state.dart';
import '../services/announcement_service.dart';
import '../services/eid_special_service.dart';
import '../widgets/empty_state.dart';

/// Eid special screen — "ঈদ স্পেশাল" (v2.0.9, feature H).
///
/// Route: `/eid-special` (coordinator registers it in app.dart).
///
/// Everything date/train-shaped on this screen comes from admin
/// announcements only ([EidSpecialService]). With no Eid
/// announcement the screen shows general information plus the
/// honest empty state — Eid dates and trains are never invented.
class EidSpecialScreen extends StatefulWidget {
  const EidSpecialScreen({super.key});

  @override
  State<EidSpecialScreen> createState() => _EidSpecialScreenState();
}

class _EidSpecialScreenState extends State<EidSpecialScreen> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Refresh the countdown twice a minute so the minute value
    // never lags visibly; cancelled in dispose.
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _formatDate(DateTime date, String language) {
    try {
      return DateFormat.yMMMMd(language).format(date);
    } catch (_) {
      return DateFormat.yMMMMd().format(date);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final announcements = context.watch<AnnouncementService>();
    final data = const EidSpecialService().current(announcements);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('eid_title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _generalInfoCard(context, strings),
          const SizedBox(height: 16),
          if (data == null)
            EmptyState(
              icon: Icons.celebration_outlined,
              title: strings.get('eid_empty_title'),
              message: strings.get('eid_empty_message'),
            )
          else ...[
            if (data.hasDate) ...[
              _countdownCard(context, appState, strings, data),
              const SizedBox(height: 16),
            ],
            _noticeCard(context, appState, strings, data.announcement),
            const SizedBox(height: 16),
            _trainsSection(context, appState, strings, data),
          ],
        ],
      ),
    );
  }

  Widget _generalInfoCard(BuildContext context, AppStrings strings) {
    final theme = Theme.of(context);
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
          ],
        ),
      ),
    );
  }

  Widget _countdownCard(
    BuildContext context,
    AppState appState,
    AppStrings strings,
    EidSpecialData data,
  ) {
    final theme = Theme.of(context);
    final remaining = data.countdown() ?? Duration.zero;
    final past = remaining <= Duration.zero;
    final days = remaining.inDays;
    final hours = remaining.inHours % 24;
    final minutes = remaining.inMinutes % 60;

    Widget unit(int value, String labelKey) {
      return Expanded(
        child: Column(
          children: [
            Text(
              appState.formatNumber(value),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
            Text(
              strings.get(labelKey),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.hourglass_bottom_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  strings.get('eid_countdown_title'),
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              strings.get('eid_date_announced', {
                'date': _formatDate(data.eventDate!, appState.language),
              }),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            if (past)
              Text(
                strings.get(
                  remaining.inDays == 0 && remaining > const Duration(days: -1)
                      ? 'eid_today'
                      : 'eid_date_passed',
                ),
                style: theme.textTheme.titleSmall,
              )
            else
              Row(
                children: [
                  unit(days, 'eid_days'),
                  unit(hours, 'eid_hours'),
                  unit(minutes, 'eid_mins'),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _noticeCard(
    BuildContext context,
    AppState appState,
    AppStrings strings,
    Announcement announcement,
  ) {
    final theme = Theme.of(context);
    final body = announcement.displayBody;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.get('eid_latest_notice'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              announcement.title,
              style: theme.textTheme.titleSmall,
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(body),
            ],
            const SizedBox(height: 8),
            Text(
              strings.get('eid_announced_on', {
                'date': _formatDate(announcement.createdAt, appState.language),
              }),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _trainsSection(
    BuildContext context,
    AppState appState,
    AppStrings strings,
    EidSpecialData data,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.get('eid_trains_title'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          strings.get('eid_trains_from_notice'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        if (!data.hasTrains)
          Text(strings.get('eid_no_trains_yet'))
        else
          for (final train in data.trains)
            Card(
              child: ListTile(
                leading: const Icon(Icons.train_outlined),
                title: Text(
                  train.number.isEmpty
                      ? train.name
                      : '${train.name} (${train.number})',
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (train.route.isNotEmpty) Text(train.route),
                    if (train.departure != null || train.arrival != null)
                      Text([
                        if (train.departure != null)
                          '${strings.get('departure')}: ${train.departure}',
                        if (train.arrival != null)
                          '${strings.get('arrival')}: ${train.arrival}',
                      ].join('  ·  ')),
                    if (train.note != null) Text(train.note!),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}
