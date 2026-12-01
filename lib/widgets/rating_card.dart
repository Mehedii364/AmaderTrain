import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/points.dart';
import '../models/train_rating.dart';
import '../providers/app_state.dart';
import '../services/points_service.dart';
import '../services/rating_service.dart';
import '../widgets/sign_in_gate.dart';

/// Train rating card — shows the average user-reported ratings for one
/// train (punctuality / crowding / cleanliness) and lets the user rate
/// the journey (1–5 stars per dimension).
///
/// Averages are community data only — always labelled "user-reported".
class RatingCard extends StatelessWidget {
  const RatingCard({
    super.key,
    required this.trainSlug,
    required this.trainNumber,
  });

  final String trainSlug;
  final String trainNumber;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final service = context.watch<RatingService>();
    final summary = service.summary(trainSlug);
    final myRating = service.myRating(trainSlug);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.get('ratings'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('user_reported_estimate'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (summary.totalRatings == 0)
              Text(strings.get('no_ratings'))
            else ...[
              _dimensionRow(
                context,
                strings.get('rating_punctuality'),
                summary.avgPunctuality,
              ),
              _dimensionRow(
                context,
                strings.get('rating_crowding'),
                summary.avgCrowding,
              ),
              _dimensionRow(
                context,
                strings.get('rating_cleanliness'),
                summary.avgCleanliness,
              ),
              const SizedBox(height: 4),
              Text(
                '${summary.totalRatings} ${strings.get('ratings_count')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _showRateDialog(context),
                icon: const Icon(Icons.star),
                label: Text(
                  myRating == null
                      ? strings.get('rate_journey')
                      : strings.get('update_rating'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dimensionRow(
    BuildContext context,
    String label,
    double? average,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 110, child: Text(label)),
          _stars(average),
          const SizedBox(width: 8),
          Text(
            average == null ? '—' : average.toStringAsFixed(1),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _stars(double? average) {
    final filled = average == null ? 0 : average.round().clamp(0, 5);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        5,
        (i) => Icon(
          i < filled ? Icons.star : Icons.star_border,
          size: 18,
          color: Colors.amber.shade700,
        ),
      ),
    );
  }

  Future<void> _showRateDialog(BuildContext context) async {
    final strings = context.read<AppState>().strings;
    final service = context.read<RatingService>();
    final existing = service.myRating(trainSlug);
    var punctuality = existing?.punctuality ?? 4;
    var crowding = existing?.crowding ?? 3;
    var cleanliness = existing?.cleanliness ?? 4;

    final proceed = await SignInGate.ensure(context);
    if (!proceed || !context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(strings.get('rate_journey')),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _starPicker(
                    strings.get('rating_punctuality'),
                    punctuality,
                    (value) => setDialogState(() => punctuality = value),
                  ),
                  _starPicker(
                    strings.get('rating_crowding'),
                    crowding,
                    (value) => setDialogState(() => crowding = value),
                  ),
                  _starPicker(
                    strings.get('rating_cleanliness'),
                    cleanliness,
                    (value) => setDialogState(() => cleanliness = value),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(strings.get('cancel')),
                ),
                FilledButton(
                  onPressed: () async {
                    await service.rate(
                      trainSlug: trainSlug,
                      trainNumber: trainNumber,
                      punctuality: punctuality,
                      crowding: crowding,
                      cleanliness: cleanliness,
                    );
                    if (dialogContext.mounted) {
                      await dialogContext.read<PointsService>().award(
                            PointType.rateJourney,
                            refId: 'rate:$trainSlug',
                          );
                      Navigator.pop(dialogContext);
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(
                          content: Text(strings.get('rating_saved')),
                        ),
                      );
                    }
                  },
                  child: Text(strings.get('save')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _starPicker(String label, int value, ValueChanged<int> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(width: 110, child: Text(label)),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(
              5,
              (i) => IconButton(
                icon: Icon(
                  i < value ? Icons.star : Icons.star_border,
                  color: Colors.amber.shade700,
                ),
                onPressed: () => onChanged(i + 1),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
