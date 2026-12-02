import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/live_report_store.dart';
import '../widgets/delay_chart.dart';
import '../widgets/delay_prediction_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/error_view.dart';

/// Delay history — per-train lateness patterns with charts.
///
/// Built from locally recorded delay observations only (user-reported
/// estimates, never official data). The chart shows the average delay
/// by weekday; the list below shows the most recent observations.
/// When a train has no observations yet, the screen says so plainly.
class DelayHistoryScreen extends StatelessWidget {
  const DelayHistoryScreen({super.key, required this.slug});

  final String slug;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final store = context.watch<LiveReportStore>();
    final observations = store.delaysForTrain(slug);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('delay_history'))),
      body: FutureBuilder(
        future: context.read<ApiService>().getTrainDetail(slug),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: localizedApiError(strings, snapshot.error),
              onRetry: () => (context as Element).markNeedsBuild(),
            );
          }
          final detail = snapshot.data;
          if (detail == null) {
            return EmptyState(
              icon: Icons.schedule,
              title: strings.get('no_delay_history'),
              message: strings.get('no_delay_history_detail'),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${detail.train.nameFor(lang)} '
                '(${detail.train.trainNumber})',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                strings.get('user_reported_estimate'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              // Historical delay prediction (median of real reports,
              // shown only with 5+ observations) — never live status.
              DelayPredictionCard(
                trainSlug: slug,
                observations: observations,
              ),
              const SizedBox(height: 16),
              if (observations.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(strings.get('no_delay_history')),
                  ),
                )
              else ...[
                Text(
                  strings.get('average_delay_by_day'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                DelayChart(
                  observations: observations,
                  noDataText: strings.get('no_data'),
                  onTimeText: strings.get('on_time'),
                ),
                const SizedBox(height: 24),
                Text(
                  strings.get('recent_delays'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                ...observations.take(10).map(
                      (obs) => ListTile(
                        leading: const Icon(Icons.schedule),
                        title: Text(obs.stationNameFor(
                            context.read<AppState>().language)),
                        subtitle: Text(
                          DateFormat.yMd(context.read<AppState>().language == 'bn' ? 'bn' : 'en_US')
                              .format(obs.observedAt),
                        ),
                        trailing: Text(
                          obs.delayMinutes == 0
                              ? strings.get('on_time')
                              : '${obs.delayMinutes > 0 ? '+' : ''}'
                                  '${strings.get('minutes_short', {'n': context.read<AppState>().formatNumber(obs.delayMinutes)})}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}
