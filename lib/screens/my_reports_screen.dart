import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/crowding.dart';
import '../models/platform_vote.dart';
import '../providers/app_state.dart';
import '../services/crowding_service.dart';
import '../services/local_data_service.dart';
import '../services/live_report_store.dart';
import '../services/lost_found_service.dart';
import '../services/rating_service.dart';
import '../services/vote_service.dart';

/// My reports — everything this device contributed:
/// live shares, delay observations, crowding reports, votes, ratings
/// and Lost & Found posts. All user-reported, labelled as such.
class MyReportsScreen extends StatelessWidget {
  const MyReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final liveStore = context.watch<LiveReportStore>();
    final crowding = context.watch<CrowdingService>();
    final votes = context.watch<VoteService>();
    final ratings = context.watch<RatingService>();
    final lostFound = context.watch<LostFoundService>();
    final local = context.read<LocalDataService>();
    final lang = appState.language;
    String trainLabel(String slug) =>
        local.trainBySlug(slug)?.nameFor(lang) ?? slug;
    String stationLabel(String slug) =>
        local.stationBySlug(slug)?.nameFor(lang) ?? slug;

    final shares = liveStore.myShareEvents;
    final delays = liveStore.recentDelays(limit: 20);
    final myLostFound = lostFound
        .visiblePosts()
        .where((p) => lostFound.isMine(p))
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('my_reports'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            strings.get('user_reported_estimate'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          _section(context, strings.get('live_shares'), shares.isEmpty
              ? [Text(strings.get('no_reports'))]
              : shares
                  .map(
                    (s) => ListTile(
                      leading: const Icon(Icons.share_location),
                      title: Text(s.trainSlug),
                      subtitle: Text(
                        appState.formatTimeOfDay(s.at),
                      ),
                    ),
                  )
                  .toList()),
          _section(context, strings.get('delay_reports'), delays.isEmpty
              ? [Text(strings.get('no_reports'))]
              : delays
                  .map(
                    (d) => ListTile(
                      leading: const Icon(Icons.schedule),
                      title: Text(
                        '${d.stationNameFor(context.read<AppState>().language)} (${d.trainNumber})',
                      ),
                      trailing: Text(
                        d.delayMinutes == 0
                            ? strings.get('on_time')
                            : '+${strings.get('minutes_short', {'n': appState.formatNumber(d.delayMinutes)})}',
                      ),
                    ),
                  )
                  .toList()),
          _section(context, strings.get('crowding'), crowding.myReports.isEmpty
              ? [Text(strings.get('no_reports'))]
              : crowding.myReports
                  .map(
                    (r) => ListTile(
                      leading: const Icon(Icons.people),
                      title: Text(
                        '${trainLabel(r.trainSlug)} · ${strings.get('coach')} ${r.coach}',
                      ),
                      subtitle: Text(_crowdLabel(r.level, context)),
                    ),
                  )
                  .toList()),
          _section(context, strings.get('votes_cast'), votes.myVotes.isEmpty
              ? [Text(strings.get('no_reports'))]
              : votes.myVotes
                  .map(
                    (v) => ListTile(
                      leading: const Icon(Icons.how_to_vote),
                      title: Text('${trainLabel(v.trainSlug)} · ${stationLabel(v.stationSlug)}'),
                      subtitle: Text(
                        [
                          if (v.coachPosition != null)
                            v.coachPosition!.key,
                          if (v.platform != null)
                            '${strings.get('platform')} ${v.platform}',
                        ].join(' · '),
                      ),
                    ),
                  )
                  .toList()),
          _section(context, strings.get('ratings_given'),
              ratings.myRatings().isEmpty
                  ? [Text(strings.get('no_reports'))]
                  : ratings.myRatings().map(
                      (r) => ListTile(
                        leading: const Icon(Icons.star),
                        title: Text('${r.trainNumber}'),
                        subtitle: Text(
                          '${strings.get('rating_punctuality')}: ${r.punctuality} · '
                          '${strings.get('rating_crowding')}: ${r.crowding} · '
                          '${strings.get('rating_cleanliness')}: ${r.cleanliness}',
                        ),
                      ),
                    ).toList()),
          _section(context, strings.get('lost_found'), myLostFound.isEmpty
              ? [Text(strings.get('no_reports'))]
              : myLostFound
                  .map(
                    (p) => ListTile(
                      leading: const Icon(Icons.search),
                      title: Text(p.itemName),
                      subtitle: Text(
                        '${strings.get('lost_found_unverified_short')} · ${p.trainNumber}',
                      ),
                    ),
                  )
                  .toList()),
        ],
      ),
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    List<Widget> children,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        ...children,
        const SizedBox(height: 24),
      ],
    );
  }

  String _crowdLabel(CrowdLevel level, BuildContext context) {
    final strings = context.read<AppState>().strings;
    return switch (level) {
      CrowdLevel.empty => strings.get('crowd_empty'),
      CrowdLevel.moderate => strings.get('crowd_moderate'),
      CrowdLevel.crowded => strings.get('crowd_crowded'),
      CrowdLevel.full => strings.get('crowd_full'),
    };
  }
}
