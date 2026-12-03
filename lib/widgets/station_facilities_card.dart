import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/station_facilities.dart';
import '../providers/app_state.dart';
import '../services/station_facilities_service.dart';

/// "স্টেশনের সুবিধা" — verified station facilities (v2.0.9, G).
///
/// Integrity rules rendered here:
/// * Verified-present facilities are chips with a check icon.
/// * Verified-absent facilities are chips with a block icon and a
///   "not available" label — shown only when a source states absence.
/// * Unknown categories are grouped under one "verification
///   pending" line; they are never presented as present.
/// * Stations with no verified data show only the pending state.
/// * Sources (title + access date) are listed in small text so any
///   claim can be re-checked.
class StationFacilitiesCard extends StatelessWidget {
  const StationFacilitiesCard({super.key, required this.slug});

  /// Station slug (matches `stations.json` / facilities asset keys).
  final String slug;

  IconData _categoryIcon(String category) => switch (category) {
        'waiting_room' => Icons.chair_outlined,
        'toilet' => Icons.wc_outlined,
        'ticket_counter' => Icons.confirmation_number_outlined,
        'food' => Icons.fastfood_outlined,
        'prayer_room' => Icons.mosque_outlined,
        'atm' => Icons.atm_outlined,
        'parking' => Icons.local_parking_outlined,
        _ => Icons.info_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.meeting_room_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('station_facilities_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Chip(
                  label: Text(strings.get('facilities_verified_badge')),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 10),
            FutureBuilder<VerifiedStationFacilities?>(
              future: StationFacilitiesService.instance.forSlug(slug),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  );
                }
                final data = snapshot.data;
                if (data == null || !data.hasVerifiedData) {
                  return Text(
                    strings.get('facility_unverified'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  );
                }
                return _buildVerified(context, data);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVerified(
    BuildContext context,
    VerifiedStationFacilities data,
  ) {
    final strings = context.watch<AppState>().strings;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (data.verified.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final category in data.verified)
                Chip(
                  avatar: Icon(_categoryIcon(category), size: 16),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(strings.get(facilityLabelKey(category))),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.check_circle,
                        size: 14,
                        color: theme.colorScheme.primary,
                      ),
                    ],
                  ),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        if (data.unavailable.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final category in data.unavailable)
                Chip(
                  avatar: const Icon(Icons.block_outlined, size: 16),
                  label: Text(
                    '${strings.get(facilityLabelKey(category))} — '
                    '${strings.get('facility_not_available')}',
                  ),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
        if (data.pending.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            strings.get('facilities_pending_title'),
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          Text(
            data.pending
                .map((c) => strings.get(facilityLabelKey(c)))
                .join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (data.sources.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            strings.get('facilities_sources_title'),
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          for (final source in data.sources)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '• ${source.title} '
                '(${strings.get('facilities_checked_on', {
                      'date': source.accessed,
                    })})',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
            ),
        ],
      ],
    );
  }
}
