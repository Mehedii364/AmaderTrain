import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/journey.dart';
import '../providers/app_state.dart';

/// Delay history chart — per-train lateness pattern by weekday.
///
/// Built from locally recorded [DelayObservation]s only (user-reported
/// estimates, never official data). Each bar is the average delay in
/// minutes for that weekday; weekdays with no observations show
/// "no data". Pure Flutter widgets — no chart package needed.
class DelayChart extends StatelessWidget {
  const DelayChart({
    super.key,
    required this.observations,
    required this.noDataText,
    required this.onTimeText,
  });

  final List<DelayObservation> observations;
  final String noDataText;
  final String onTimeText;

  static const List<String> _weekdayLabels = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const List<String> _weekdayLabelsBn = [
    'সোম',
    'মঙ্গল',
    'বুধ',
    'বৃহ',
    'শুক্র',
    'শনি',
    'রবি',
  ];

  /// Average delay per weekday (0 = Monday .. 6 = Sunday), or null
  /// when there are no observations for that day. Pure logic, tested.
  static List<double?> averageByWeekday(List<DelayObservation> observations) {
    final sums = List<double>.filled(7, 0);
    final counts = List<int>.filled(7, 0);
    for (final obs in observations) {
      final index = obs.observedAt.weekday - 1;
      sums[index] += obs.delayMinutes;
      counts[index] += 1;
    }
    return List<double?>.generate(
      7,
      (i) => counts[i] == 0 ? null : sums[i] / counts[i],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final averages = averageByWeekday(observations);
    final maxValue = averages
        .whereType<double>()
        .fold<double>(0, (max, v) => v > max ? v : max);
    final scale = maxValue > 0 ? maxValue : 1.0;
    final isBn = Localizations.localeOf(context).languageCode == 'bn';
    final labels = isBn ? _weekdayLabelsBn : _weekdayLabels;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < 7; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(labels[i]),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final average = averages[i];
                      if (average == null) {
                        return Text(
                          noDataText,
                          style: Theme.of(context).textTheme.bodySmall,
                        );
                      }
                      final width =
                          (average / scale) * constraints.maxWidth;
                      return Row(
                        children: [
                          Container(
                            width: width.clamp(4.0, constraints.maxWidth),
                            height: 18,
                            decoration: BoxDecoration(
                              color: average <= 0
                                  ? Colors.green
                                  : average <= 15
                                      ? Colors.amber
                                      : Colors.red,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            average <= 0
                                ? onTimeText
                                : '+${strings.get('minutes_short', {'n': appState.formatNumber(average.round())})}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
