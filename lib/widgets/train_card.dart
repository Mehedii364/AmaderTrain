import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/train.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import 'live_widgets.dart';
import 'premium.dart';

/// A train summary card used in search results and station boards.
/// Premium presentation (v2.13.0): gold number medallion, route
/// line with arrow, soft chips.
class TrainCard extends StatelessWidget {
  const TrainCard({super.key, required this.train, this.onTap});

  final TrainSummary train;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final theme = Theme.of(context);
    final origin = train.origin?.nameFor(lang);
    final destination = train.destination?.nameFor(lang);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PremiumCard(
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Real BR photo thumbnail with number badge (v2.13.2).
            Container(
              width: 72,
              height: 62,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.green800.withValues(alpha: 0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      BrPhotos.forTrainType(train.trainType),
                      fit: BoxFit.cover,
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        color: AppColors.green900.withValues(alpha: 0.72),
                        child: Text(
                          appState.toBnDigits(train.trainNumber),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.gold300,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    train.nameFor(lang),
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (origin != null && destination != null) ...[
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            origin,
                            style: theme.textTheme.bodyMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 5),
                          child: Icon(
                            Icons.arrow_forward,
                            size: 14,
                            color: AppColors.gold600,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            destination,
                            style: theme.textTheme.bodyMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (train.offDay != null && train.offDay!.isNotEmpty)
                        _chip(
                          context,
                          strings.get('off_day_badge', {
                            'day': strings.weekdayLabel(train.offDay),
                          }),
                          warning: true,
                          icon: Icons.event_busy,
                        ),
                      _chip(
                        context,
                        train.scheduleAvailable
                            ? strings.get('timetable_last_checked_no_date', {
                                'name':
                                    train.sourceName ?? strings.get('unknown'),
                              })
                            : strings.scheduleNotAvailable,
                        warning: !train.scheduleAvailable,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(
    BuildContext context,
    String label, {
    bool warning = false,
    IconData? icon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final color =
        warning ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: warning ? scheme.errorContainer : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
