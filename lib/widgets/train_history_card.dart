import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/train_history.dart';
import '../providers/app_state.dart';

/// Train history card — "ট্রেনের ইতিহাস".
///
/// Short curated history for famous trains (name origin, launch
/// era, route highlights). Rendered only when a curated card
/// exists for the train.
class TrainHistoryCard extends StatelessWidget {
  const TrainHistoryCard({super.key, required this.history});

  final TrainHistory history;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('train_history_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              history.titleFor(lang),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(history.bodyFor(lang)),
          ],
        ),
      ),
    );
  }
}
