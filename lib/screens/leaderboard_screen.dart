import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/points.dart';
import '../providers/app_state.dart';
import '../services/points_service.dart';
import '../services/profile_service.dart';

/// Leaderboard — top contributors by points.
///
/// Points are community rewards for contributing (sharing, reporting,
/// voting, rating, helpful posts). In v1 only this device is listed —
/// the server leaderboard (all users) is specified in
/// docs/live-api.md §10. Points are never presented as an official
/// railway score.
class LeaderboardScreen extends StatelessWidget {
  const LeaderboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final points = context.watch<PointsService>();
    final profile = context.watch<ProfileService>().profile;
    final nickname = profile?.displayName.isNotEmpty == true
        ? profile!.displayName
        : strings.get('guest');
    final entries = points.localLeaderboard(nickname);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('leaderboard'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('leaderboard_local_note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          ...entries.asMap().entries.map(
                (entry) => Card(
                  child: ListTile(
                    leading: CircleAvatar(
                        child: Text(context
                            .read<AppState>()
                            .formatNumber(entry.key + 1))),
                    title: Text(entry.value.nickname),
                    trailing: Text(
                      entry.value.unlimited
                          ? '∞ ${strings.get('points_unlimited')}'
                          : '${entry.value.points} ${strings.get('points')}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
          const SizedBox(height: 24),
          Text(
            strings.get('how_to_earn_points'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          _ruleRow(context, strings.get('points_share_live'),
              points.rules.shareLive),
          _ruleRow(context, strings.get('points_report_delay'),
              points.rules.reportDelay),
          _ruleRow(context, strings.get('points_report_crowd'),
              points.rules.reportCrowd),
          _ruleRow(
              context, strings.get('points_vote'), points.rules.vote),
          _ruleRow(context, strings.get('points_rate'),
              points.rules.rateJourney),
          _ruleRow(context, strings.get('points_chat'),
              points.rules.chatPost),
          _ruleRow(context, strings.get('points_lost_found'),
              points.rules.lostFoundPost),
          const SizedBox(height: 8),
          Text(
            strings.get('points_dedupe_note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _ruleRow(BuildContext context, String label, int value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(
            '+$value',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
