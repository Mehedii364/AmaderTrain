/// Onboard food menu — "ট্রেনের খাবার মেনু".
///
/// Typical Bangladesh Railway onboard catering items with ESTIMATED
/// price ranges. These are not official prices; the UI labels them
/// "আনুমানিক দাম — ট্রেনভেদে বদলাতে পারে". Catering is generally
/// available on intercity trains (dining car / trolley service);
/// local trains usually have no onboard catering — vendors at
/// stations are the norm. No per-train catering dataset exists, so
/// availability wording stays general.
library;

class FoodItem {
  const FoodItem({
    required this.nameBn,
    required this.nameEn,
    required this.priceMinBdt,
    required this.priceMaxBdt,
  });

  final String nameBn;
  final String nameEn;

  /// Estimated price range (BDT) — never presented as official.
  final int priceMinBdt;
  final int priceMaxBdt;

  String nameFor(String language) => language == 'bn' ? nameBn : nameEn;
}

const List<FoodItem> onboardFoodMenu = [
  FoodItem(nameBn: 'বিরিয়ানি', nameEn: 'Biryani', priceMinBdt: 180, priceMaxBdt: 250),
  FoodItem(nameBn: 'খিচুড়ি', nameEn: 'Khichuri', priceMinBdt: 120, priceMaxBdt: 180),
  FoodItem(nameBn: 'স্যান্ডউইচ', nameEn: 'Sandwich', priceMinBdt: 60, priceMaxBdt: 100),
  FoodItem(nameBn: 'বার্গার', nameEn: 'Burger', priceMinBdt: 80, priceMaxBdt: 140),
  FoodItem(nameBn: 'সেদ্ধ ডিম', nameEn: 'Boiled egg', priceMinBdt: 20, priceMaxBdt: 30),
  FoodItem(nameBn: 'কলা', nameEn: 'Banana', priceMinBdt: 10, priceMaxBdt: 20),
  FoodItem(nameBn: 'চা', nameEn: 'Tea', priceMinBdt: 20, priceMaxBdt: 30),
  FoodItem(nameBn: 'কফি', nameEn: 'Coffee', priceMinBdt: 50, priceMaxBdt: 80),
  FoodItem(nameBn: 'পানি (৫০০ মিলি)', nameEn: 'Water (500 ml)', priceMinBdt: 20, priceMaxBdt: 25),
  FoodItem(nameBn: 'বিস্কুট', nameEn: 'Biscuits', priceMinBdt: 20, priceMaxBdt: 40),
  FoodItem(nameBn: 'জুস', nameEn: 'Juice', priceMinBdt: 40, priceMaxBdt: 60),
];

/// Whether onboard catering is generally expected for a train type.
/// Intercity trains generally have catering; locals generally do
/// not. Unknown types return null (UI shows generic wording).
bool? cateringGenerallyAvailable(String? trainType) {
  if (trainType == null) return null;
  final t = trainType.toLowerCase();
  if (t.contains('intercity') || t.contains('আন্তঃনগর')) return true;
  if (t.contains('local') ||
      t.contains('mail') ||
      t.contains('লোকাল') ||
      t.contains('মেইল')) {
    return false;
  }
  return null;
}
