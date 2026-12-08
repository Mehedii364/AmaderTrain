import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/train.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import 'live_widgets.dart';
import 'premium.dart';

/// A train summary card used in search results and station
/// boards. Premium presentation (v2.18.0): gradient header
/// strip, photo thumbnail with a gold number medallion, route
/// line with a gold connector, status pills and a circled
/// chevron — on the press-aware [PremiumCard], so taps shrink
/// gently and premium-theme cards get the deeper shadow.
///
/// The constructor API is unchanged from v2.13.0. All text
/// slots flex or wrap, so large system font sizes cannot
/// overflow the card.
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
    final scheme = theme.colorScheme;
    final origin = train.origin?.nameFor(lang);
    final destination = train.destination?.nameFor(lang);
    final typeLabel = _typeLabel(train.trainType);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PremiumCard(
        padding: const EdgeInsets.all(14),
        accentStrip: true,
        onTap: onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Real BR photo thumbnail with gradient shade and a
            // gold number medallion (photo is symbolic per type).
            Container(
              width: 76,
              height: 66,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: scheme.shadow.withValues(alpha: 0.3),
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
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            AppColors.green900.withValues(alpha: 0.45),
                          ],
                          stops: const [0.45, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          gradient: AppTheme.goldGradientFor(scheme),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          appState.toBnDigits(train.trainNumber),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.green900,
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          train.nameFor(lang),
                          style: theme.textTheme.titleMedium,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (typeLabel != null) ...[
                        const SizedBox(width: 8),
                        InfoPill(
                          icon: Icons.train,
                          label: typeLabel,
                          backgroundColor: scheme.primaryContainer,
                          foregroundColor: scheme.onPrimaryContainer,
                          borderColor: Colors.transparent,
                        ),
                      ],
                    ],
                  ),
                  if (origin != null && destination != null) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            origin,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            gradient: AppTheme.goldGradientFor(scheme),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.arrow_forward,
                            size: 12,
                            color: AppColors.green900,
                          ),
                        ),
                        Flexible(
                          child: Text(
                            destination,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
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
                        InfoPill(
                          icon: Icons.event_busy,
                          label: strings.get('off_day_badge', {
                            'day': strings.weekdayLabel(train.offDay),
                          }),
                          backgroundColor: scheme.errorContainer,
                          foregroundColor: scheme.onErrorContainer,
                          borderColor: Colors.transparent,
                        ),
                      InfoPill(
                        icon: train.scheduleAvailable
                            ? Icons.schedule
                            : Icons.schedule_outlined,
                        label: train.scheduleAvailable
                            ? strings.get('timetable_last_checked_no_date', {
                                'name':
                                    train.sourceName ?? strings.get('unknown'),
                              })
                            : strings.scheduleNotAvailable,
                        backgroundColor: train.scheduleAvailable
                            ? scheme.primaryContainer
                            : scheme.errorContainer,
                        foregroundColor: train.scheduleAvailable
                            ? scheme.onPrimaryContainer
                            : scheme.onErrorContainer,
                        borderColor: Colors.transparent,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Icon(
                Icons.chevron_right,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Display label for the dataset train type ("intercity" →
  /// "Intercity"); null when the type is unknown, so no badge
  /// is invented for untyped trains.
  String? _typeLabel(String? type) {
    final value = (type ?? '').trim();
    if (value.isEmpty) return null;
    return value[0].toUpperCase() + value.substring(1).toLowerCase();
  }
}
