import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/live_report_store.dart';
import '../services/passenger_gps_service.dart';

/// One-tap "অবস্থান ঠিক আছে?" confirmation on a live train
/// card (Phase গ hardening, after Train Tracker BD's
/// "Position right?" votes).
///
/// Two or more confirmations (with route validation) promote
/// a single passenger report to the verified tier; outnumbering
/// "ভুল" votes demote it again. Votes expire with the report
/// (10 minutes) and travel the dual RTDB + PHP path through
/// [PassengerGpsService.castPositionVote]. Tapping again
/// changes the vote; the tally always shows both sides.
class PositionVoteRow extends StatelessWidget {
  const PositionVoteRow({super.key, required this.trainSlug, this.onDark = false});

  final String trainSlug;

  /// True on dark surfaces (the live-map detail card).
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    LiveReportStore? store;
    try {
      store = context.watch<LiveReportStore>();
    } on ProviderNotFoundException {
      store = null;
    }
    if (store == null) return const SizedBox.shrink();
    PassengerGpsService? session;
    try {
      session = context.watch<PassengerGpsService>();
    } on ProviderNotFoundException {
      session = null;
    }
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final tally = store.voteTallyFor(trainSlug);
    final myVote = store.myVoteFor(trainSlug);
    final textColor = onDark ? Colors.white : null;
    final subtleColor = onDark ? Colors.white70 : null;

    Widget voteButton({
      required bool confirm,
      required String label,
      required IconData icon,
    }) {
      final selected = myVote == confirm;
      final style = selected
          ? FilledButton.styleFrom(
              backgroundColor:
                  confirm ? const Color(0xFF1E8E3E) : const Color(0xFFC62828),
              foregroundColor: Colors.white,
              visualDensity: VisualDensity.compact,
            )
          : OutlinedButton.styleFrom(
              foregroundColor: textColor,
              side: onDark ? const BorderSide(color: Colors.white38) : null,
              visualDensity: VisualDensity.compact,
            );
      void onPressed() {
        final activeSession = session;
        if (activeSession == null) return;
        unawaited(activeSession.castPositionVote(trainSlug, confirm: confirm));
      }

      return selected
          ? FilledButton.icon(
              style: style,
              onPressed: onPressed,
              icon: Icon(icon, size: 16),
              label: Text(label),
            )
          : OutlinedButton.icon(
              style: style,
              onPressed: onPressed,
              icon: Icon(icon, size: 16),
              label: Text(label),
            );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                strings.get('position_right_question'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            voteButton(
              confirm: true,
              label: strings.get('position_right_yes'),
              icon: Icons.check,
            ),
            const SizedBox(width: 6),
            voteButton(
              confirm: false,
              label: strings.get('position_right_no'),
              icon: Icons.close,
            ),
          ],
        ),
        if (tally.confirm + tally.reject > 0) ...[
          const SizedBox(height: 2),
          Text(
            strings.get('position_votes_summary', {
              'yes': appState.formatNumber(tally.confirm),
              'no': appState.formatNumber(tally.reject),
            }),
            style: TextStyle(fontSize: 12, color: subtleColor),
          ),
        ],
        if (myVote != null) ...[
          const SizedBox(height: 2),
          Text(
            strings.get('position_vote_thanks'),
            style: TextStyle(fontSize: 12, color: subtleColor),
          ),
        ],
      ],
    );
  }
}
