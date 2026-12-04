import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/experience.dart';
import '../providers/app_state.dart';
import '../services/api_service.dart';
import '../services/points_service.dart';
import '../services/profile_service.dart';
import '../theme/app_theme.dart';

/// Leaderboard — top contributors by points (v2.15.0:
/// server-backed across all users, with the on-device list as an
/// honest fallback when the server has no entries yet).
///
/// Points are community rewards for contributing (sharing,
/// reporting, voting, rating, helpful posts). Points are never
/// presented as an official railway score.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  List<ServerLeaderboardEntry>? _serverEntries;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await context.read<ApiService>().getLeaderboard();
      if (mounted) {
        setState(() {
          _serverEntries = entries;
          _loaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final points = context.watch<PointsService>();
    final profile = context.watch<ProfileService>().profile;
    final nickname = profile?.displayName.isNotEmpty == true
        ? profile!.displayName
        : strings.get('guest');
    final server = _serverEntries;
    final useServer = server != null && server.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('leaderboard'))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              useServer
                  ? strings.get('leaderboard_server_note')
                  : strings.get('leaderboard_local_note'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (!_loaded)
              const Center(child: CircularProgressIndicator())
            else if (useServer)
              ...server.asMap().entries.map(
                    (entry) => Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: entry.key == 0
                              ? AppColors.gold500
                              : AppColors.green700,
                          child: Text(
                            appState.formatNumber(entry.key + 1),
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        title: Text(entry.value.name),
                        trailing: Text(
                          '${appState.formatNumber(entry.value.points)} ${strings.get('points')}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  )
            else
              ...points.localLeaderboard(nickname).asMap().entries.map(
                    (entry) => Card(
                      child: ListTile(
                        leading: CircleAvatar(
                            child: Text(appState.formatNumber(entry.key + 1))),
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
