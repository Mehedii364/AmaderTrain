import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/live_report_store.dart';
import '../services/passenger_gps_logic.dart';
import 'passenger_gps_badge.dart';

/// Source badge row for a train position (v2.18.0): reliability
/// tier + report age (GPS) or timetable basis (estimate) + sharer
/// count. Every surface that shows a position uses this row so the
/// source is never ambiguous.
///
/// Tier and sharer count come from the contract APIs on
/// [LiveReportStore] (`tierFor` / `sharerCountFor` /
/// `routeValidatedFor`, passenger-GPS workstream) whenever the
/// store holds the train's merged position. Positions that arrive
/// through the PHP API instead (journey / train-detail live
/// status) fall back to the caller's local evidence: [hasGps] and
/// [routeValidated] (GPS point projected onto the rail route).
class SourceTierBadge extends StatelessWidget {
  const SourceTierBadge({
    super.key,
    required this.slug,
    required this.hasGps,
    required this.routeValidated,
    this.reportedAt,
    this.onDark = false,
  });

  final String slug;

  /// True when a live GPS report backs this position.
  final bool hasGps;

  /// True when the GPS point validates against the rail route
  /// (local projection; the store's own validation also counts).
  final bool routeValidated;

  /// When the GPS report was made (GPS tiers only).
  final DateTime? reportedAt;

  /// True on dark surfaces (the live-map detail card).
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    LiveReportStore? store;
    try {
      store = context.watch<LiveReportStore>();
    } on ProviderNotFoundException {
      store = null;
    }

    final storeTier = store?.tierFor(slug);
    final storeValidated = store?.routeValidatedFor(slug) ?? false;
    final validated = routeValidated || storeValidated;
    final ReliabilityTier tier;
    if (!hasGps) {
      tier = ReliabilityTier.estimate;
    } else if (storeTier != null && storeTier != ReliabilityTier.estimate) {
      tier = storeTier;
    } else {
      tier = validated
          ? ReliabilityTier.gpsVerified
          : ReliabilityTier.singleReport;
    }
    var sharers = store?.sharerCountFor(slug) ?? 0;
    if (hasGps && sharers == 0) sharers = 1;

    final mutedStyle = TextStyle(
      fontSize: 12,
      color: onDark ? Colors.white70 : Colors.grey.shade700,
    );

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ReliabilityBadge(tier: tier, onDark: onDark),
        if (tier == ReliabilityTier.estimate)
          // Estimates carry no age: "টাইমটেবিল অনুমান" is the
          // honest label in its place.
          Text(strings.get('tier_estimated'), style: mutedStyle)
        else
          GpsAgeText(reportedAt: reportedAt, style: mutedStyle),
        SharerCountText(count: sharers, style: mutedStyle),
      ],
    );
  }
}
