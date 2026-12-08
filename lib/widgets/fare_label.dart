import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/train.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import 'premium.dart';

/// Fare honesty labels (v2.18.0).
///
/// - Computed fares (source_code 1, official per-km formula)
///   carry a "~" prefix and the "approximate (distance-based)"
///   note; published-chart fares carry no "~".
/// - AC fares already include 15% VAT (the fare dataset and the
///   e-ticket display are VAT-inclusive), so VAT is never added
///   again here — it is labelled "VAT included" instead.
/// - The online service charge (Tk 20/seat) is news-verified
///   (TBS, March 2022, minister's press conference) but is not
///   stated on the official portal page, so the total with the
///   charge is shown with "~" and a source note; counter tickets
///   carry no online charge (per guides). The official site's
///   total at payment time is always final.
///
/// Premium presentation (v2.18.0): [FareApproxBadge] marks
/// computed fares with a "~ আনুমানিক" pill, [FareChargeLines]
/// renders provenance/charges as icon rows, and
/// [FareBreakdownCard] shows fare / VAT / service charge /
/// online total as separate premium lines. Existing function
/// and widget APIs are unchanged.

/// Online service charge per seat (BDT), news-verified — see
/// the file doc comment.
const int onlineServiceChargeBdt = 20;

/// Travel classes whose published fares include 15% VAT.
const Set<String> _vatIncludedClasses = {'snigdha', 'ac_seat', 'ac_berth'};

/// True when [fare]'s amount already includes 15% VAT.
bool fareIncludesVat(Fare fare) =>
    _vatIncludedClasses.contains(fare.travelClass);

/// Amount text for [fare]: "~৳595" for computed fares, "৳595"
/// for published ones, with Bangla digits in Bangla mode.
String fareAmountText(Fare fare, AppStrings strings, AppState state) {
  final prefix = fare.isComputed ? '~' : '';
  return '$prefix${strings.get('taka')}'
      '${state.formatNumber(fare.fareBdt.round())}';
}

/// Total for one seat bought online: fare + service charge.
/// VAT is not added again for AC classes (already included).
int fareOnlineTotalBdt(Fare fare) =>
    fare.fareBdt.round() + onlineServiceChargeBdt;

/// "~ আনুমানিক" pill for computed (distance-based) fares.
/// Renders nothing for published-chart fares, so it can sit
/// next to any fare amount unconditionally.
class FareApproxBadge extends StatelessWidget {
  const FareApproxBadge({super.key, required this.fare});

  final Fare fare;

  @override
  Widget build(BuildContext context) {
    if (!fare.isComputed) return const SizedBox.shrink();
    final strings = context.watch<AppState>().strings;
    return InfoPill(
      icon: Icons.calculate_outlined,
      label: '~ ${strings.get('estimated')}',
      gradient: const LinearGradient(
        colors: [Color(0xFFFFC94D), AppColors.tierSingle],
      ),
      foregroundColor: AppColors.tierSingleInk,
      borderColor: Colors.transparent,
    );
  }
}

/// Provenance + charges lines shown under a fare amount:
/// computed/published/unknown source, VAT-included label for AC
/// classes, the online service-charge total, and the source
/// note. Published fares never get the "~" treatment on the
/// fare itself; the online total keeps "~" because the charge
/// is news-verified, not portal-stated.
class FareChargeLines extends StatelessWidget {
  const FareChargeLines({super.key, required this.fare});

  final Fare fare;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final strings = state.strings;
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        if (fare.isComputed)
          _line(
            context,
            icon: Icons.calculate_outlined,
            iconColor: AppColors.tierSingleDeep,
            text: strings.get('fare_computed_note'),
            style: style,
          )
        else if (fare.source == 'published_chart')
          _line(
            context,
            icon: Icons.verified_outlined,
            iconColor: AppColors.tierVerified,
            text: strings.get('fare_published_label'),
            style: style,
          )
        else
          _line(
            context,
            icon: Icons.help_outline,
            iconColor: theme.colorScheme.onSurfaceVariant,
            text: strings.get('fare_source_unknown'),
            style: style,
          ),
        if (fareIncludesVat(fare))
          _line(
            context,
            icon: Icons.receipt_long_outlined,
            iconColor: theme.colorScheme.primary,
            text: strings.get('fare_vat_included'),
            style: style,
          ),
        _line(
          context,
          icon: Icons.confirmation_number_outlined,
          iconColor: theme.colorScheme.primary,
          text: strings.get('fare_service_charge_line', {
            'charge': state.formatNumber(onlineServiceChargeBdt),
            'total': state.formatNumber(fareOnlineTotalBdt(fare)),
          }),
          style: style,
        ),
        _line(
          context,
          icon: Icons.info_outline,
          iconColor: theme.colorScheme.onSurfaceVariant,
          text: strings.get('fare_charge_source_note'),
          style: style,
        ),
      ],
    );
  }

  Widget _line(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required String text,
    required TextStyle? style,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: iconColor),
          const SizedBox(width: 6),
          Expanded(child: Text(text, softWrap: true, style: style)),
        ],
      ),
    );
  }
}

/// Premium fare breakdown card: class + big amount, the
/// "~ আনুমানিক" badge for computed fares, then separate lines
/// for the fare, VAT (AC classes: included, never re-added),
/// the online service charge and the online total, with the
/// provenance notes underneath. The official site's total at
/// payment time stays final — the card says so via the source
/// note line.
class FareBreakdownCard extends StatelessWidget {
  const FareBreakdownCard({
    super.key,
    required this.fare,
    this.classLabel,
    this.routeLabel,
    this.onTap,
  });

  final Fare fare;

  /// Localised class name (e.g. "শোভন চেয়ার"); falls back to
  /// the raw travel-class key when omitted.
  final String? classLabel;

  /// Optional "ঢাকা → গাইবান্ধা" line under the class.
  final String? routeLabel;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final strings = state.strings;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = scheme.brightness == Brightness.light;
    final amountColor = isLight ? scheme.primary : AppColors.gold400;
    final total = fareOnlineTotalBdt(fare);
    return PremiumCard(
      accentStrip: true,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      classLabel ?? fare.travelClass,
                      softWrap: true,
                      style: theme.textTheme.titleMedium,
                    ),
                    if (routeLabel != null)
                      Text(
                        routeLabel!,
                        softWrap: true,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      fareAmountText(fare, strings, state),
                      maxLines: 1,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: amountColor,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FareApproxBadge(fare: fare),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(color: scheme.outlineVariant, height: 1),
          const SizedBox(height: 6),
          _row(
            context,
            label: strings.get('fare'),
            value: fareAmountText(fare, strings, state),
          ),
          if (fareIncludesVat(fare))
            _row(
              context,
              label: 'VAT',
              value: strings.get('fare_vat_included'),
              valueIcon: Icons.check_circle_outline,
            ),
          _row(
            context,
            label: strings.language == 'bn'
                ? 'অনলাইন সার্ভিস চার্জ (প্রতি আসন)'
                : 'Online service charge (per seat)',
            value:
                '+${strings.get('taka')}${state.formatNumber(onlineServiceChargeBdt)}',
          ),
          const SizedBox(height: 6),
          Divider(color: scheme.outlineVariant, height: 1),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.language == 'bn'
                          ? 'অনলাইন মোট (আনুমানিক)'
                          : 'Online total (approx.)',
                      softWrap: true,
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      strings.get('fare_charge_source_note'),
                      softWrap: true,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '~${strings.get('taka')}${state.formatNumber(total)}',
                  maxLines: 1,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: amountColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (fare.isComputed)
                InfoPill(
                  icon: Icons.calculate_outlined,
                  label: strings.get('fare_computed_note'),
                )
              else if (fare.source == 'published_chart')
                InfoPill(
                  icon: Icons.verified_outlined,
                  label: strings.get('fare_published_label'),
                  foregroundColor: AppColors.tierVerified,
                )
              else
                InfoPill(
                  icon: Icons.help_outline,
                  label: strings.get('fare_source_unknown'),
                ),
              if (fare.fareDistanceKm != null)
                InfoPill(
                  icon: Icons.straighten,
                  label: strings.get('fare_distance', {
                    'km': state.formatNumber(fare.fareDistanceKm!.round()),
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required String label,
    required String value,
    IconData? valueIcon,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              softWrap: true,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (valueIcon != null) ...[
                  Icon(
                    valueIcon,
                    size: 15,
                    color: AppColors.tierVerified,
                  ),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    softWrap: true,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
