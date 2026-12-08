import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/live_report_store.dart';
import '../services/passenger_gps_logic.dart';
import '../theme/app_theme.dart';
import 'live_widgets.dart';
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
///
/// Premium presentation (v2.18.0): one pill per fact — the tier
/// pill carries icon + label + age, the sharer pill carries a
/// people icon + count. Tier colours keep one meaning in every
/// theme: green = verified GPS, amber = single report, violet =
/// timetable estimate. Colour is never the only signal: every
/// pill also has an icon and text, and the pill text wraps so
/// large font sizes cannot overflow the row.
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

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TierPill(tier: tier, reportedAt: reportedAt, onDark: onDark),
        if (sharers > 0) _SharerPill(count: sharers, onDark: onDark),
      ],
    );
  }
}

/// Premium tier pill: icon + tier label + report age (GPS
/// tiers) in one pill. Estimates show the timetable basis
/// instead of an age — an estimate has no report to age.
///
/// Reusable on its own (e.g. inside `EtaRangeCard.sourceBadge`)
/// when the caller already knows the [tier].
class TierPill extends StatelessWidget {
  const TierPill({
    super.key,
    required this.tier,
    this.reportedAt,
    this.onDark = false,
  });

  final ReliabilityTier tier;

  /// When the GPS report was made (GPS tiers only); the age
  /// refreshes itself via [GpsAgeText].
  final DateTime? reportedAt;

  /// True on dark surfaces (the live-map detail card).
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final maxWidth = MediaQuery.sizeOf(context).width - 48;
    final (gradient, foreground, icon, label) = switch (tier) {
      ReliabilityTier.gpsVerified => (
          const LinearGradient(
            colors: [AppColors.tierVerified, AppColors.tierVerifiedDeep],
          ),
          Colors.white,
          Icons.gps_fixed,
          reliabilityTierLabel(strings, tier),
        ),
      ReliabilityTier.singleReport => (
          const LinearGradient(
            colors: [Color(0xFFFFC94D), AppColors.tierSingle],
          ),
          AppColors.tierSingleInk,
          Icons.person_pin_circle_outlined,
          reliabilityTierLabel(strings, tier),
        ),
      ReliabilityTier.estimate => (
          const LinearGradient(
            colors: [AppColors.tierEstimate, AppColors.tierEstimateDeep],
          ),
          Colors.white,
          Icons.schedule,
          // The basis IS the label for estimates:
          // "টাইমটেবিল অনুমান" / "Timetable estimate".
          strings.get('tier_estimated'),
        ),
    };
    final ageStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: foreground.withValues(alpha: 0.9),
    );
    return Semantics(
      label: label,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth > 0 ? maxWidth : 320),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: onDark
                ? Colors.white.withValues(alpha: 0.35)
                : foreground.withValues(alpha: 0.25),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: onDark ? 0.35 : 0.15),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (tier == ReliabilityTier.gpsVerified)
              LivePulseDot(color: foreground, size: 7)
            else
              Icon(icon, size: 15, color: foreground),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                softWrap: true,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ),
            if (tier != ReliabilityTier.estimate) ...[
              Text(' · ', style: ageStyle),
              Flexible(
                child: GpsAgeText(reportedAt: reportedAt, style: ageStyle),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Sharer-count pill ("৩ জন শেয়ার করছেন") with a people icon.
/// Renders nothing when nobody is sharing (the caller also
/// guards, so this stays safe to drop in directly).
class _SharerPill extends StatelessWidget {
  const _SharerPill({required this.count, required this.onDark});

  final int count;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final fg = onDark ? Colors.white : scheme.onSurfaceVariant;
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: fg,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: onDark
            ? Colors.white.withValues(alpha: 0.14)
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: onDark ? Colors.white38 : scheme.outlineVariant,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.people_outline, size: 14, color: fg),
          const SizedBox(width: 5),
          Flexible(child: SharerCountText(count: count, style: style)),
        ],
      ),
    );
  }
}
