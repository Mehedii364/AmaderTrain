import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/history_service.dart';

/// Search history + trip history (on-device only, clearable).
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final history = context.watch<HistoryService>();

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.get('search_history')),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete),
            tooltip: strings.get('clear_history'),
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: Text(strings.get('clear_history')),
                  content: Text(strings.get('clear_history_confirm')),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: Text(strings.get('cancel')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      child: Text(strings.get('clear')),
                    ),
                  ],
                ),
              );
              if (confirm == true && context.mounted) {
                await history.clear();
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('search_history'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (history.searches.isEmpty)
            Text(strings.get('no_history'))
          else
            ...history.searches.map(
              (entry) => Card(
                child: ListTile(
                  leading: const Icon(Icons.search),
                  title: Text(entry.label),
                  subtitle: Text(
                    appState.formatTimeOfDay(entry.at),
                  ),
                  onTap: () => Navigator.pushNamed(
                    context,
                    '/search',
                    arguments: entry.query,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 24),
          Text(
            strings.get('trip_history'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (history.trips.isEmpty)
            Text(strings.get('no_history'))
          else
            ...history.trips.map(
              (trip) => Card(
                child: ListTile(
                  leading: const Icon(Icons.train),
                  title: Text(
                    '${trip.trainNameFor(context.read<AppState>().language)} (${trip.trainNumber})',
                  ),
                  subtitle: Text(
                    trip.sharedLive
                        ? strings.get('shared_live_trip')
                        : strings.get('followed_trip'),
                  ),
                  trailing: Text(
                    DateFormat.yMd(context.read<AppState>().language == 'bn' ? 'bn' : 'en_US')
                        .format(trip.at),
                  ),
                  onTap: () => Navigator.pushNamed(
                    context,
                    '/train',
                    arguments: trip.trainSlug,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
