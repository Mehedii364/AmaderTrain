import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/station_guide.dart';
import '../providers/app_state.dart';

/// "স্টেশন থেকে যাতায়াত" — onward travel from a station.
///
/// Curated stations show landmarks and transport options with
/// estimated fare ranges (labelled "আনুমানিক ভাড়া"). Other stations
/// show generic guidance without invented numbers. The note always
/// advises agreeing the fare before the trip.
class StationGuideCard extends StatelessWidget {
  const StationGuideCard({
    super.key,
    required this.guide,
  });

  final StationGuide guide;

  IconData _modeIcon(String modeKey) => switch (modeKey) {
        'guide_mode_rickshaw' => Icons.pedal_bike_outlined,
        'guide_mode_cng' => Icons.directions_car_outlined,
        'guide_mode_bus' => Icons.directions_bus_outlined,
        'guide_mode_rideshare' => Icons.two_wheeler_outlined,
        _ => Icons.directions_transit_outlined,
      };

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
                Icon(Icons.signpost_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('station_guide_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (guide.landmarksFor(lang).isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                strings.get('station_guide_landmarks'),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final landmark in guide.landmarksFor(lang))
                    Chip(
                      avatar: const Icon(Icons.place_outlined, size: 16),
                      label: Text(landmark),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            for (final option in guide.onward)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(_modeIcon(option.modeKey), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${strings.get(option.modeKey)} — '
                        '${option.toFor(lang)}',
                      ),
                    ),
                    if (option.hasFareEstimate)
                      Text(
                        '${strings.get('station_guide_estimated')} '
                        '৳${appState.formatNumber(option.fareMinBdt!)}–'
                        '${appState.formatNumber(option.fareMaxBdt!)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Text(
              guide.curated
                  ? strings.get('station_guide_note')
                  : strings.get('station_guide_generic'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
