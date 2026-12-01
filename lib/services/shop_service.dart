import '../models/shop_product.dart';

/// Travel-gear catalogue (BD Train Tracking "Shop" idea).
///
/// CATALOGUE ONLY — no ordering, no payment, no delivery. Every product
/// below is a DEMO placeholder: the names are generic categories and the
/// prices are demo values, clearly labelled in the UI as
/// "Demo price — not verified". Replace this list with real products
/// (verified names + prices from the owner's shop) before enabling any
/// ordering. See README.md.
class ShopService {
  const ShopService();

  static const List<ShopProduct> demoProducts = [
    ShopProduct(
      id: 'demo-backpack',
      nameEn: 'Travel Backpack 30L',
      nameBn: 'ভ্রমণ ব্যাকপ্যাক ৩০ লিটার',
      categoryEn: 'Bags',
      categoryBn: 'ব্যাগ',
      priceBdt: 1450,
      blurbEn: 'Demo item — water-resistant day pack.',
      blurbBn: 'ডেমো পণ্য — পানি-নিরোধক ডে প্যাক।',
    ),
    ShopProduct(
      id: 'demo-neck-pillow',
      nameEn: 'Neck Pillow (Memory Foam)',
      nameBn: 'ঘাড় বালিশ (মেমরি ফোম)',
      categoryEn: 'Comfort',
      categoryBn: 'আরাম',
      priceBdt: 450,
      blurbEn: 'Demo item — for long journeys.',
      blurbBn: 'ডেমো পণ্য — দীর্ঘ যাত্রার জন্য।',
    ),
    ShopProduct(
      id: 'demo-powerbank',
      nameEn: 'Power Bank 10000 mAh',
      nameBn: 'পাওয়ার ব্যাংক ১০০০০ mAh',
      categoryEn: 'Electronics',
      categoryBn: 'ইলেকট্রনিক্স',
      priceBdt: 1250,
      blurbEn: 'Demo item — USB-C fast charging.',
      blurbBn: 'ডেমো পণ্য — USB-C ফাস্ট চার্জিং।',
    ),
    ShopProduct(
      id: 'demo-bottle',
      nameEn: 'Steel Water Bottle 1L',
      nameBn: 'স্টিল পানির বোতল ১ লিটার',
      categoryEn: 'Travel',
      categoryBn: 'ভ্রমণ',
      priceBdt: 550,
      blurbEn: 'Demo item — keeps water cool for hours.',
      blurbBn: 'ডেমো পণ্য — ঘণ্টার পর ঘণ্টা পানি ঠান্ডা রাখে।',
    ),
    ShopProduct(
      id: 'demo-earphones',
      nameEn: 'Wired Earphones',
      nameBn: 'তারযুক্ত ইয়ারফোন',
      categoryEn: 'Electronics',
      categoryBn: 'ইলেকট্রনিক্স',
      priceBdt: 350,
      blurbEn: 'Demo item — in-ear, with mic.',
      blurbBn: 'ডেমো পণ্য — ইন-ইয়ার, মাইকসহ।',
    ),
    ShopProduct(
      id: 'demo-blanket',
      nameEn: 'Travel Blanket',
      nameBn: 'ভ্রমণ কম্বল',
      categoryEn: 'Comfort',
      categoryBn: 'আরাম',
      priceBdt: 650,
      blurbEn: 'Demo item — light and foldable.',
      blurbBn: 'ডেমো পণ্য — হালকা ও ভাঁজ করা যায়।',
    ),
    ShopProduct(
      id: 'demo-lock',
      nameEn: 'Luggage Lock (TSA)',
      nameBn: 'লাগেজ তালা (TSA)',
      categoryEn: 'Travel',
      categoryBn: 'ভ্রমণ',
      priceBdt: 280,
      blurbEn: 'Demo item — 3-digit combination.',
      blurbBn: 'ডেমো পণ্য — ৩ সংখ্যার কম্বিনেশন।',
    ),
    ShopProduct(
      id: 'demo-first-aid',
      nameEn: 'First-Aid Kit (Small)',
      nameBn: 'ফার্স্ট এইড কিট (ছোট)',
      categoryEn: 'Health',
      categoryBn: 'স্বাস্থ্য',
      priceBdt: 380,
      blurbEn: 'Demo item — bandages, antiseptic, basic medicines.',
      blurbBn: 'ডেমো পণ্য — ব্যান্ডেজ, অ্যান্টিসেপটিক, প্রাথমিক ওষুধ।',
    ),
  ];

  List<ShopProduct> get products =>
      List<ShopProduct>.unmodifiable(demoProducts);

  List<String> categories(String language) {
    final seen = <String>{};
    for (final product in demoProducts) {
      seen.add(product.categoryFor(language));
    }
    return seen.toList();
  }

  List<ShopProduct> productsInCategory(String category, String language) =>
      demoProducts
          .where((p) => p.categoryFor(language) == category)
          .toList();
}
