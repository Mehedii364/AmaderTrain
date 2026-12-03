import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/train.dart';
import '../providers/app_state.dart';

/// A train summary card used in search results and station boards.
class TrainCard extends StatelessWidget {
  const TrainCard({super.key, required this.train, this.onTap});

  final TrainSummary train;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final origin = train.origin?.nameFor(lang);
    final destination = train.destination?.nameFor(lang);
    final route = (origin != null && destination != null)
        ? '$origin → $destination'
        : null;

    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Theme.of(context).colorScheme.primary,
          child: const Icon(Icons.train, color: Colors.white),
        ),
        title: Text(
          '${train.nameFor(lang)} (${train.trainNumber})',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (route != null) Text(route),
            const SizedBox(height: 4),
            Row(
              children: [
                if (train.offDay != null && train.offDay!.isNotEmpty)
                  _chip(
                    context,
                    '${strings.get('off_day')}: ${strings.weekdayLabel(train.offDay)}',
                  ),
                if (train.offDay != null && train.offDay!.isNotEmpty)
                  const SizedBox(width: 6),
                _chip(
                  context,
                  train.scheduleAvailable
                      ? strings.get('timetable_last_checked_no_date',
                          {'name': train.sourceName ?? strings.get('unknown')})
                      : strings.scheduleNotAvailable,
                  warning: !train.scheduleAvailable,
                ),
              ],
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }

  Widget _chip(BuildContext context, String label, {bool warning = false}) {
    return Flexible(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: warning ? Colors.orange.shade50 : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: warning ? Colors.orange.shade200 : Colors.grey.shade300,
          ),
        ),
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            color: warning ? Colors.orange.shade900 : Colors.grey.shade700,
          ),
        ),
      ),
    );
  }
}
