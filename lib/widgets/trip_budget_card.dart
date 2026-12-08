import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/station_guide.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/trip_budget_service.dart';
import 'fare_label.dart';

/// Trip budget calculator — "যাত্রার বাজেট হিসাব".
///
/// Ticket fare from the bundled dataset (with its date label),
/// adjustable food estimate, station transport estimate from the
/// station-guide ranges, passengers and a total. Saved per trip
/// on-device. Estimates are labelled.
class TripBudgetCard extends StatefulWidget {
  const TripBudgetCard({super.key, required this.detail});

  final TrainDetail detail;

  @override
  State<TripBudgetCard> createState() => _TripBudgetCardState();
}

class _TripBudgetCardState extends State<TripBudgetCard> {
  Fare? _fare;
  int _passengers = 1;
  double _foodPerPerson = 200;
  double _transportTotal = 0;
  bool _transportSeeded = false;

  @override
  void initState() {
    super.initState();
    final fares = widget.detail.fares;
    if (fares.isNotEmpty) _fare = fares.first;
    // Seed transport from the destination station guide rickshaw
    // range midpoint when a curated range exists.
    final destination = widget.detail.train.destination;
    if (destination != null) {
      final guide = guideForStation(
        slug: destination.slug,
        nameEn: destination.nameEn,
      );
      for (final option in guide.onward) {
        final estimate =
            transportEstimateFromRange(option.fareMinBdt, option.fareMaxBdt);
        if (estimate != null) {
          _transportTotal = estimate;
          _transportSeeded = true;
          break;
        }
      }
    }
  }

  String _classLabel(String travelClass, AppStrings strings) {
    final label = strings.get('fare_class_$travelClass');
    return label.startsWith('fare_class_') ? travelClass : label;
  }

  String get _todayIso {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final theme = Theme.of(context);
    final budgetService = context.watch<TripBudgetService>();
    final fares = widget.detail.fares;

    final farePerPerson = _fare?.fareBdt ?? 0;
    final total = computeBudgetTotal(
      farePerPerson: farePerPerson,
      passengers: _passengers,
      foodPerPerson: _foodPerPerson,
      transportTotal: _transportTotal,
    );

    String money(double value) =>
        '৳${appState.formatNumber(value.round())}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.calculate_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('budget_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (fares.isEmpty)
              Text(strings.get('budget_no_fare'))
            else ...[
              DropdownButtonFormField<Fare>(
                value: _fare,
                decoration: InputDecoration(
                  labelText: strings.get('budget_ticket'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final fare in fares)
                    DropdownMenuItem(
                      value: fare,
                      child: Text(
                        '${_classLabel(fare.travelClass, strings)} — ${fareAmountText(fare, strings, appState)}',
                      ),
                    ),
                ],
                onChanged: (fare) => setState(() => _fare = fare),
              ),
              if (_fare != null) ...[
                const SizedBox(height: 4),
                FareChargeLines(fare: _fare!),
              ],
              if (_fare?.fareUpdatedAt != null) ...[
                const SizedBox(height: 4),
                Text(
                  strings.get('budget_fare_date', {
                    'date': _fare!.fareUpdatedAt!,
                  }),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text(strings.get('budget_passengers'))),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: _passengers > 1
                      ? () => setState(() => _passengers--)
                      : null,
                ),
                Text(
                  appState.formatNumber(_passengers),
                  style: theme.textTheme.titleMedium,
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: _passengers < 20
                      ? () => setState(() => _passengers++)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${strings.get('budget_food')} — ${money(_foodPerPerson)}',
            ),
            Slider(
              value: _foodPerPerson,
              min: 0,
              max: 1000,
              divisions: 20,
              label: money(_foodPerPerson),
              onChanged: (value) =>
                  setState(() => _foodPerPerson = value),
            ),
            Text(
              '${strings.get('budget_transport')} — '
              '${money(_transportTotal)}'
              '${_transportSeeded ? ' (${strings.get('station_guide_estimated')})' : ''}',
            ),
            Slider(
              value: _transportTotal.clamp(0, 1000),
              min: 0,
              max: 1000,
              divisions: 20,
              label: money(_transportTotal),
              onChanged: (value) =>
                  setState(() => _transportTotal = value),
            ),
            const Divider(),
            _line(context, strings.get('budget_ticket_total'),
                money(farePerPerson * _passengers)),
            if (_fare != null)
              _line(
                context,
                strings.get('budget_online_total', {
                  'total': money(
                    farePerPerson * _passengers +
                        onlineServiceChargeBdt * _passengers,
                  ),
                }),
                '',
              ),
            _line(context, strings.get('budget_food_total'),
                money(_foodPerPerson * _passengers)),
            _line(context, strings.get('budget_transport'),
                money(_transportTotal)),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.get('budget_total'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  money(total),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('budget_estimate_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.save_outlined),
              label: Text(strings.get('budget_save')),
              onPressed: () async {
                final train = widget.detail.train;
                final budget = TripBudget(
                  id: '${train.slug}-$_todayIso-'
                      '${DateTime.now().millisecondsSinceEpoch}',
                  trainSlug: train.slug,
                  trainLabel:
                      '${train.nameFor(lang)} (${train.trainNumber})',
                  dateIso: _todayIso,
                  travelClass: _fare?.travelClass ?? '',
                  farePerPerson: farePerPerson,
                  passengers: _passengers,
                  foodPerPerson: _foodPerPerson,
                  transportTotal: _transportTotal,
                  fareUpdatedAt: _fare?.fareUpdatedAt,
                );
                await budgetService.save(budget);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(strings.get('budget_saved'))),
                  );
                }
              },
            ),
            ...budgetService.budgetsForTrain(widget.detail.train.slug).map(
                  (budget) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(
                      '${budget.dateIso} · ${_classLabel(budget.travelClass, strings)} · '
                      '${money(budget.total)}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => budgetService.delete(budget.id),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(value),
        ],
      ),
    );
  }
}
