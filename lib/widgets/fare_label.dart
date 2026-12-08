import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_strings.dart';
import '../models/train.dart';
import '../providers/app_state.dart';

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
    final style = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (fare.isComputed)
          Text(strings.get('fare_computed_note'), style: style)
        else if (fare.source == 'published_chart')
          Text(strings.get('fare_published_label'), style: style)
        else
          Text(strings.get('fare_source_unknown'), style: style),
        if (fareIncludesVat(fare))
          Text(strings.get('fare_vat_included'), style: style),
        Text(
          strings.get('fare_service_charge_line', {
            'charge': state.formatNumber(onlineServiceChargeBdt),
            'total': state.formatNumber(fareOnlineTotalBdt(fare)),
          }),
          style: style,
        ),
        Text(strings.get('fare_charge_source_note'), style: style),
      ],
    );
  }
}
