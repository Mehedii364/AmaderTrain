import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../providers/app_state.dart';
import '../services/passenger_gps_logic.dart';
import '../services/passenger_gps_service.dart';
import 'live_widgets.dart';

/// Source badges for train positions (Phase গ).
///
/// Reliability tiers, colour + label together (colour alone is
/// never the only signal):
/// * [ReliabilityTier.gpsVerified] — green, pulsing: a
///   route-validated passenger GPS position corroborated by
///   agreeing sharers or "position right" votes
///   ("যাত্রীর GPS (যাচাইকৃত)").
/// * [ReliabilityTier.singleReport] — amber: a real passenger
///   GPS report without that corroboration ("যাত্রীর রিপোর্ট").
/// * [ReliabilityTier.estimate] — violet-grey: computed from
///   the timetable ("আনুমানিক"). No GPS report exists for it.
///
/// [PassengerGpsBadge] (plain green "যাত্রীর GPS") and
/// [EstimatedBadge] remain for surfaces that only distinguish
/// GPS-vs-estimate. A GPS position also always carries its age
/// ([GpsAgeText]) and sharer count ([SharerCountText]), and
/// once a report expires the UI falls back to the estimate —
/// a stale GPS dot is never left on screen.

/// Localized label of a [ReliabilityTier].
String reliabilityTierLabel(AppStrings strings, ReliabilityTier tier) =>
    switch (tier) {
      ReliabilityTier.gpsVerified => strings.get('passenger_gps_verified'),
      ReliabilityTier.singleReport => strings.get('passenger_report'),
      ReliabilityTier.estimate => strings.get('estimated'),
    };

/// Tier badge: colour-coded pill with a text label, so the
/// trust level reads even without colour vision.
class ReliabilityBadge extends StatelessWidget {
  const ReliabilityBadge({super.key, required this.tier, this.onDark = false});

  final ReliabilityTier tier;

  /// True on dark surfaces (the live-map detail card).
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final (background, foreground, pulse) = switch (tier) {
      ReliabilityTier.gpsVerified => (
          const Color(0xFF1E8E3E),
          Colors.white,
          true,
        ),
      ReliabilityTier.singleReport => (
          const Color(0xFFFBC02D),
          const Color(0xFF212121),
          false,
        ),
      ReliabilityTier.estimate => (
          onDark ? Colors.white.withValues(alpha: 0.16) : const Color(0xFF7E6BA8),
          Colors.white,
          false,
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: tier == ReliabilityTier.estimate && onDark
            ? Border.all(color: Colors.white38)
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse) ...[
            LivePulseDot(color: foreground, size: 7),
            const SizedBox(width: 2),
          ],
          Flexible(
            child: Text(
              reliabilityTierLabel(strings, tier),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "৩ জন শেয়ার করছেন" — how many passengers are sharing this
/// train's position. Renders nothing when nobody is sharing.
class SharerCountText extends StatelessWidget {
  const SharerCountText({super.key, required this.count, this.style});

  final int count;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final label = count == 1
        ? strings.get('sharers_count_one')
        : strings.get('sharers_count', {
            'n': appState.formatNumber(count),
          });
    return Text(label, style: style);
  }
}

/// Green live badge for passenger-GPS positions.
class PassengerGpsBadge extends StatelessWidget {
  const PassengerGpsBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF1E8E3E),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LivePulseDot(color: Colors.white, size: 7),
          const SizedBox(width: 2),
          Flexible(
            child: Text(
              strings.get('passenger_gps'),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Grey badge for timetable-estimated positions.
class EstimatedBadge extends StatelessWidget {
  const EstimatedBadge({super.key, this.onDark = false});

  /// True on dark surfaces (the live-map detail card).
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withValues(alpha: 0.12) : Colors.grey.shade200,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: onDark ? Colors.white38 : Colors.grey.shade400,
        ),
      ),
      child: Text(
        strings.get('estimated'),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: onDark ? Colors.white : Colors.grey.shade800,
        ),
      ),
    );
  }
}

/// "এইমাত্র" / "২ মিনিট আগে" label for a GPS report time.
String gpsAgeLabel(
  AppStrings strings,
  String Function(int) formatNumber,
  DateTime? reportedAt,
  DateTime now,
) {
  if (reportedAt == null) return strings.get('gps_age_just_now');
  final parts = gpsAgeParts(reportedAt, now);
  if (parts.justNow) return strings.get('gps_age_just_now');
  return strings.get('gps_age_minutes_ago', {
    'n': formatNumber(parts.minutes),
  });
}

/// Age label that refreshes itself every 15 seconds, so "২ মিনিট
/// আগে" stays true while a card is on screen.
class GpsAgeText extends StatefulWidget {
  const GpsAgeText({super.key, required this.reportedAt, this.style});

  final DateTime? reportedAt;
  final TextStyle? style;

  @override
  State<GpsAgeText> createState() => _GpsAgeTextState();
}

class _GpsAgeTextState extends State<GpsAgeText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    return Text(
      gpsAgeLabel(
        appState.strings,
        appState.formatNumber,
        widget.reportedAt,
        DateTime.now(),
      ),
      style: widget.style,
    );
  }
}

/// Big, unmissable stop control shown wherever a sharing session
/// is active (live map, live list). Renders nothing when the user
/// is not sharing.
class StopSharingBanner extends StatelessWidget {
  const StopSharingBanner({super.key});

  @override
  Widget build(BuildContext context) {
    // Tolerate a missing provider (widget tests pump screens
    // without the full app provider tree).
    PassengerGpsService? session;
    try {
      session = context.watch<PassengerGpsService>();
    } on ProviderNotFoundException {
      session = null;
    }
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final train = session?.train;
    if (session == null || !session.isSharing || train == null) {
      return const SizedBox.shrink();
    }
    final activeSession = session;
    return Card(
      color: const Color(0xFFFFF3E0),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.share_location, color: Color(0xFF1E8E3E)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    strings.get('sharing_session_active'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${train.nameFor(appState.language)} (${train.trainNumber})',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC62828),
                foregroundColor: Colors.white,
              ),
              onPressed: () => unawaited(activeSession.stopSession()),
              icon: const Icon(Icons.stop, size: 18),
              label: Text(strings.get('stop_sharing')),
            ),
          ],
        ),
      ),
    );
  }
}
