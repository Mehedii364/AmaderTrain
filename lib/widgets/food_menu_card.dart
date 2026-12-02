import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/food_menu.dart';
import '../providers/app_state.dart';

/// Onboard food menu — "ট্রেনের খাবার মেনু".
///
/// Typical catering items with estimated price ranges, labelled
/// "আনুমানিক দাম — ট্রেনভেদে বদলাতে পারে". Catering availability
/// wording is general (intercity trains generally have catering).
class FoodMenuCard extends StatelessWidget {
  const FoodMenuCard({super.key, this.trainType});

  final String? trainType;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    final theme = Theme.of(context);
    final catering = cateringGenerallyAvailable(trainType);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.restaurant_outlined,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('food_menu_title'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              catering == true
                  ? strings.get('food_catering_intercity')
                  : catering == false
                      ? strings.get('food_catering_local')
                      : strings.get('food_catering_generic'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            for (final item in onboardFoodMenu)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    const Icon(Icons.fastfood_outlined, size: 18),
                    const SizedBox(width: 10),
                    Expanded(child: Text(item.nameFor(lang))),
                    Text(
                      '৳${appState.formatNumber(item.priceMinBdt)}–'
                      '${appState.formatNumber(item.priceMaxBdt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Text(
              strings.get('food_price_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
