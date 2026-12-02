import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/scenic_spots.dart';
import '../providers/app_state.dart';

/// Scenic spots card — "রুটের সুন্দর জায়গা".
///
/// Curated route features visible on this train's route, with
/// honest "এই পথে দেখা যায়" wording and no invented markers.
class ScenicSpotsCard extends StatelessWidget {
  const ScenicSpotsCard({super.key, required this.spots});

  final List<ScenicSpot> spots;

  @override
  Widget build(BuildContext context) {
    if (spots.isEmpty) return const SizedBox.shrink();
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
                Icon(Icons.landscape_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('scenic_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final spot in spots)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.photo_camera_outlined, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            spot.nameFor(lang),
                            style: theme.textTheme.titleSmall,
                          ),
                          Text(
                            spot.descFor(lang),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Text(
              strings.get('scenic_note'),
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
