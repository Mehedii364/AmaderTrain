import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/platform_vote.dart';
import '../models/points.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/points_service.dart';
import '../services/vote_service.dart';

/// Coach-stop + platform voting for one train.
///
/// The user picks a station from the train's stops, then votes where the
/// ক coach stops (front / middle / rear) and/or which platform. The
/// majority answer is shown only when at least 3 votes exist; below that
/// the card says "not enough votes yet". Platform numbers come only from
/// votes — the app never invents one.
class VoteCard extends StatefulWidget {
  const VoteCard({
    super.key,
    required this.trainSlug,
    required this.stops,
  });

  final String trainSlug;
  final List<TrainStop> stops;

  @override
  State<VoteCard> createState() => _VoteCardState();
}

class _VoteCardState extends State<VoteCard> {
  String? _stationSlug;
  final _platformController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _stationSlug =
        widget.stops.isNotEmpty ? widget.stops.first.station.slug : null;
  }

  @override
  void dispose() {
    _platformController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final votes = context.watch<VoteService>();
    final slug = _stationSlug;
    if (slug == null) return const SizedBox.shrink();
    final tally = votes.tally(widget.trainSlug, slug);
    final myVote = votes.myVote(widget.trainSlug, slug);
    final station = widget.stops
        .firstWhere((s) => s.station.slug == slug)
        .station;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${strings.get('coach_position')} / ${strings.get('platform')}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: slug,
              decoration: InputDecoration(
                labelText: strings.get('stations'),
                border: const OutlineInputBorder(),
              ),
              items: widget.stops
                  .map(
                    (stop) => DropdownMenuItem<String>(
                      value: stop.station.slug,
                      child: Text(stop.station.nameFor(lang)),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _stationSlug = value),
            ),
            const SizedBox(height: 12),
            if (tally.hasEnoughVotes) ...[
              if (tally.majorityCoach != null)
                Text(
                  '${strings.get('most_voted')}: '
                  '${_coachLabel(tally.majorityCoach!, strings)} '
                  '(${tally.coachCounts[tally.majorityCoach]} '
                  '${strings.get('votes')})',
                ),
              if (tally.majorityPlatform != null)
                Text(
                  '${strings.get('most_voted')}: '
                  '${strings.get('platform')} ${tally.majorityPlatform} '
                  '(${tally.platformCounts[tally.majorityPlatform]} '
                  '${strings.get('votes')})',
                ),
            ] else
              Text(strings.get('not_enough_votes')),
            const SizedBox(height: 12),
            Text(strings.get('vote_coach')),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: CoachPosition.values.map((position) {
                final selected = myVote?.coachPosition == position;
                final count = tally.coachCounts[position] ?? 0;
                return ChoiceChip(
                  label: Text(
                    '${_coachLabel(position, strings)} ($count)',
                  ),
                  selected: selected,
                  onSelected: (_) async {
                    await votes.vote(
                      trainSlug: widget.trainSlug,
                      stationSlug: slug,
                      coachPosition: position,
                      platform: myVote?.platform,
                    );
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(strings.get('vote_thanks'))),
                      );
                    }
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            Text(strings.get('vote_platform')),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _platformController,
                    keyboardType: TextInputType.text,
                    decoration: InputDecoration(
                      hintText: station.nameFor(lang),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    final platform = _platformController.text.trim();
                    if (platform.isEmpty) return;
                    await votes.vote(
                      trainSlug: widget.trainSlug,
                      stationSlug: slug,
                      coachPosition: myVote?.coachPosition,
                      platform: platform,
                    );
                    await context.read<PointsService>().award(
                          PointType.vote,
                          refId:
                              'vote:${widget.trainSlug}:$slug:${DateTime.now().year}-${DateTime.now().month}-${DateTime.now().day}',
                        );
                    _platformController.clear();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(strings.get('vote_thanks'))),
                      );
                    }
                  },
                  child: Text(strings.get('vote')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _coachLabel(CoachPosition position, AppStrings strings) {
    return switch (position) {
      CoachPosition.front => strings.get('coach_front'),
      CoachPosition.middle => strings.get('coach_middle'),
      CoachPosition.rear => strings.get('coach_rear'),
    };
  }
}
