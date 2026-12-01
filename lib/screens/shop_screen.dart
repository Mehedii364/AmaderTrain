import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../services/shop_service.dart';

/// Shop — travel-gear catalogue ONLY.
///
/// No ordering, no payment, no delivery. Every product is a DEMO
/// placeholder with a clearly labelled demo price until the owner
/// supplies real products with verified names and prices.
class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen> {
  String? _category;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final lang = appState.language;
    const shop = ShopService();
    final categories = shop.categories(lang);
    final products = _category == null
        ? shop.products
        : shop.productsInCategory(_category!, lang);

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('shop'))),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            color: Colors.amber.shade50,
            child: Text(
              '${strings.get('shop_demo_note')}\n'
              '${strings.get('shop_not_available_detail')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text(strings.get('all')),
                  selected: _category == null,
                  onSelected: (_) => setState(() => _category = null),
                ),
                ...categories.map(
                  (category) => Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ChoiceChip(
                      label: Text(category),
                      selected: _category == category,
                      onSelected: (_) =>
                          setState(() => _category = category),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: products.length,
              itemBuilder: (context, index) {
                final product = products[index];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.shopping_bag),
                    title: Text(product.nameFor(lang)),
                    subtitle: Text(
                      '${product.categoryFor(lang)} · '
                      '${strings.get('demo_price')}',
                    ),
                    trailing: Text(
                      '৳${product.priceBdt.toStringAsFixed(0)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: Text(product.nameFor(lang)),
                        content: Text(
                          '${product.blurbFor(lang)}\n\n'
                          '${strings.get('shop_not_available')}: '
                          '${strings.get('shop_not_available_detail')}',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: Text(strings.get('ok')),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
