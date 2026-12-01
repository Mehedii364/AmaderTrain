import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/crowding.dart';
import '../models/points.dart';
import '../providers/app_state.dart';
import '../services/crowding_service.dart';
import '../services/points_service.dart';

/// Crowding report card for one train.
///
/// The user picks a coach (ক/খ/গ/ঘ/ঙ/চ/ছ/জ or the whole train) and a
/// level (empty / moderate / crowded / full). The card shows the
/// majority of fresh reports (last 2 hours) for that coach, labelled as
/// a user-reported estimate — never as official data.
class CrowdCard extends StatefulWidget {
  const CrowdCard({super.key, required this.trainSlug});

  final String trainSlug;

  @override
  State<CrowdCard> createState() => _CrowdCardState();
}

class _CrowdCardState extends State<CrowdCard> {
  String _coach = CrowdingService.wholeTrain;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final service = context.watch<CrowdingService>();
    final tally = service.tally(widget.trainSlug, _coach);
    final myReport = service.myReport(widget.trainSlug, _coach);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.get('crowding'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              strings.get('user_reported_estimate'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _coach,
              decoration: InputDecoration(
                labelText: strings.get('coach'),
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem<String>(
                  value: CrowdingService.wholeTrain,
                  child: Text(strings.get('whole_train')),
                ),
                ...CrowdingService.coachLetters.map(
                  (letter) => DropdownMenuItem<String>(
                    value: letter,
                    child: Text('${strings.get('coach')} $letter'),
                  ),
                ),
              ],
              onChanged: (value) =>
                  setState(() => _coach = value ?? CrowdingService.wholeTrain),
            ),
            const SizedBox(height: 12),
            if (tally.majority != null)
              Text(
                '${strings.get('most_voted')}: '
                '${_levelLabel(tally.majority!, strings)} '
                '(${tally.totalReports} ${strings.get('votes')})',
              )
            else
              Text(strings.get('no_crowd_reports')),
            const SizedBox(height: 12),
            Text(strings.get('report_crowding')),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: CrowdLevel.values.map((level) {
                final selected = myReport?.level == level;
                return ChoiceChip(
                  label: Text(_levelLabel(level, strings)),
                  selected: selected,
                  onSelected: (_) async {
                    await service.report(
                      trainSlug: widget.trainSlug,
                      coach: _coach,
                      level: level,
                    );
                    await context.read<PointsService>().award(
                          PointType.reportCrowd,
                          refId:
                              'crowd:${widget.trainSlug}:$_coach:${DateTime.now().year}-${DateTime.now().month}-${DateTime.now().day}',
                        );
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  String _levelLabel(CrowdLevel level, AppStrings strings) {
    return switch (level) {
      CrowdLevel.empty => strings.get('crowd_empty'),
      CrowdLevel.moderate => strings.get('crowd_moderate'),
      CrowdLevel.crowded => strings.get('crowd_crowded'),
      CrowdLevel.full => strings.get('crowd_full'),
    };
  }
}
