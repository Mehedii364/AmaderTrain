/// Travel-gear catalogue product (BD Train Tracking "Shop" idea).
///
/// CATALOGUE ONLY: no ordering, no payment, no delivery. Every product
/// is a DEMO placeholder with a clearly labelled demo price until the
/// owner supplies real products with verified names and prices. The UI
/// must always show the demo banner next to these items.
class ShopProduct {
  const ShopProduct({
    required this.id,
    required this.nameEn,
    required this.nameBn,
    required this.categoryEn,
    required this.categoryBn,
    required this.priceBdt,
    this.blurbEn,
    this.blurbBn,
  });

  final String id;
  final String nameEn;
  final String nameBn;
  final String categoryEn;
  final String categoryBn;

  /// Demo price in BDT. NOT a verified real price — see [isDemo].
  final double priceBdt;

  final String? blurbEn;
  final String? blurbBn;

  /// Always true until real products replace the demo catalogue.
  bool get isDemo => true;

  String nameFor(String language) =>
      language == 'bn' && nameBn.isNotEmpty ? nameBn : nameEn;

  String categoryFor(String language) =>
      language == 'bn' && categoryBn.isNotEmpty ? categoryBn : categoryEn;

  String blurbFor(String language) {
    final blurb = language == 'bn' ? blurbBn : blurbEn;
    if (blurb != null && blurb.isNotEmpty) return blurb;
    return (language == 'bn' ? blurbEn : blurbBn) ?? '';
  }
}
