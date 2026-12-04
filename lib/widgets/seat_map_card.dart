import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/seat_layout.dart';
import '../providers/app_state.dart';

/// Seat map — "সিট ম্যাপ".
///
/// Typical coach seat layout per class: window vs aisle seats, seat
/// numbering, toilet ends and charging guidance. Labelled
/// "সাধারণ লেআউট — কোচভেদে বদলাতে পারে". Tapping a seat shows its
/// position and nearest-facility guidance.
class SeatMapCard extends StatefulWidget {
  const SeatMapCard({super.key});

  @override
  State<SeatMapCard> createState() => _SeatMapCardState();
}

class _SeatMapCardState extends State<SeatMapCard> {
  SeatClass _seatClass = SeatClass.shovonChair;
  int? _selectedSeat;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final theme = Theme.of(context);
    final layout = seatLayouts[_seatClass]!;
    final position = _selectedSeat == null
        ? null
        : seatPositionFor(layout, _selectedSeat!);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event_seat_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('seat_map_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in seatLayouts.entries)
                  ChoiceChip(
                    label: Text(strings.get(entry.value.nameKey)),
                    selected: _seatClass == entry.key,
                    onSelected: (_) => setState(() {
                      _seatClass = entry.key;
                      _selectedSeat = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            // Seat Map 2.0 (v2.15.0): travel direction + legend.
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.arrow_upward_rounded, size: 16),
                const SizedBox(width: 4),
                Text(strings.get('seat_travel_direction'),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _legendDot(context, theme.colorScheme.primaryContainer,
                    strings.get('seat_window')),
                _legendDot(context, theme.colorScheme.secondaryContainer,
                    strings.get('seat_aisle')),
                _legendDot(context, theme.colorScheme.surfaceContainerHighest,
                    strings.get('seat_middle')),
                _legendDot(context, const Color(0xFFC9A227),
                    strings.get('seat_selected')),
              ],
            ),
            const SizedBox(height: 12),
            // Coach ends: toilets typically at both ends.
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _endLabel(context, Icons.wc_outlined,
                    strings.get('seat_toilet_front')),
                _endLabel(context, Icons.wc_outlined,
                    strings.get('seat_toilet_rear')),
              ],
            ),
            const SizedBox(height: 8),
            // Seat grid: front at top, aisle gap in the middle.
            ...List.generate(layout.rows, (row) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var col = 0; col < layout.seatsPerRow; col++) ...[
                      if (col == layout.seatsPerRow ~/ 2)
                        const SizedBox(width: 22),
                      _seatCell(
                        context,
                        layout,
                        row * layout.seatsPerRow + col + 1,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              );
            }),
            const SizedBox(height: 10),
            if (_selectedSeat != null && position != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  strings.get('seat_selected_info', {
                    'seat': appState.formatNumber(_selectedSeat!),
                    'position': strings.get(seatPositionKey(position)),
                    'toilet': nearestToiletEnd(layout, _selectedSeat!) ==
                            'front'
                        ? strings.get('seat_toilet_front')
                        : strings.get('seat_toilet_rear'),
                  }),
                ),
              )
            else
              Text(
                strings.get('seat_tap_hint'),
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.bolt_outlined, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    strings.get(layout.chargingNoteKey),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('seat_typical_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendDot(BuildContext context, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _endLabel(BuildContext context, IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _seatCell(BuildContext context, SeatLayout layout, int seat) {
    final appState = context.read<AppState>();
    final theme = Theme.of(context);
    final position = seatPositionFor(layout, seat)!;
    final isWindow = position == SeatPosition.window ||
        position == SeatPosition.lowerBerth;
    final selected = _selectedSeat == seat;
    return GestureDetector(
      onTap: () => setState(() => _selectedSeat = seat),
      child: Container(
        width: 40,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFC9A227)
              : isWindow
                  ? theme.colorScheme.primaryContainer
                  : position == SeatPosition.aisle
                      ? theme.colorScheme.secondaryContainer
                      : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? const Color(0xFFC9A227)
                : theme.colorScheme.outlineVariant,
          ),
        ),
        child: Text(
          appState.formatNumber(seat),
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            color: selected ? Colors.black : null,
          ),
        ),
      ),
    );
  }
}
