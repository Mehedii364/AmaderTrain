/// Scenic spots — "রুটের সুন্দর জায়গা" (beautiful places on the route).
///
/// Curated, well-known route features tied to station segments. A
/// spot is shown when the train's stop list contains both segment
/// stations (either direction) or the named station itself. Wording
/// is honest — "এই পথে দেখা যায়" (can be seen on this route) — with
/// no invented kilometre markers.
library;

class ScenicSpot {
  const ScenicSpot({
    required this.id,
    required this.nameBn,
    required this.nameEn,
    required this.descBn,
    required this.descEn,
    required this.segmentFragments,
  });

  final String id;
  final String nameBn;
  final String nameEn;
  final String descBn;
  final String descEn;

  /// Station name/slug fragments that define the segment. One
  /// fragment = the spot is at/near that station; two fragments =
  /// the spot lies between those stations. Matching is
  /// case-insensitive "contains" against stop station names/slugs.
  final List<String> segmentFragments;

  String nameFor(String language) => language == 'bn' ? nameBn : nameEn;
  String descFor(String language) => language == 'bn' ? descBn : descEn;
}

const List<ScenicSpot> scenicSpots = [
  ScenicSpot(
    id: 'jamuna_bridge',
    nameBn: 'যমুনা সেতু',
    nameEn: 'Jamuna Bridge',
    descBn: 'টাঙ্গাইল ও সিরাজগঞ্জের মাঝে যমুনা নদীর ওপর বিশাল সেতু — জানালা দিয়ে নদীর বিস্তার দেখা যায়।',
    descEn: 'The great bridge over the Jamuna between Tangail and Sirajganj — wide river views from the window.',
    segmentFragments: ['ibrahimabad', 'sirajganj'],
  ),
  ScenicSpot(
    id: 'hardinge_bridge',
    nameBn: 'হার্ডিঞ্জ ব্রিজ',
    nameEn: 'Hardinge Bridge',
    descBn: 'পাকশী ও ভেড়ামারার মাঝে পদ্মা নদীর ওপর ঐতিহাসিক রেল সেতু।',
    descEn: 'The historic rail bridge over the Padma between Paksey and Bheramara.',
    segmentFragments: ['paksey', 'bheramara'],
  ),
  ScenicSpot(
    id: 'lawachara',
    nameBn: 'লাউয়াছড়া বন',
    nameEn: 'Lawachara Forest',
    descBn: 'শ্রীমঙ্গল থেকে ভানুগাছের পথে ঘন সবুজ বন — হুলুক গিবনের আবাস।',
    descEn: 'Dense green forest between Sreemangal and Bhanugach — home of the hoolock gibbon.',
    segmentFragments: ['sreemangal', 'bhanugach'],
  ),
  ScenicSpot(
    id: 'sreemangal_tea',
    nameBn: 'শ্রীমঙ্গলের চা-বাগান',
    nameEn: 'Sreemangal Tea Gardens',
    descBn: 'শ্রীমঙ্গল এলাকায় দুই পাশে ঢেউখেলানো সবুজ চা-বাগান।',
    descEn: 'Rolling green tea gardens on both sides around Sreemangal.',
    segmentFragments: ['sreemangal'],
  ),
  ScenicSpot(
    id: 'sitakunda_hills',
    nameBn: 'সীতাকুণ্ড পাহাড়',
    nameEn: 'Sitakunda Hills',
    descBn: 'সীতাকুণ্ডের কাছে পাহাড় আর সমুদ্রের মাঝ দিয়ে ট্রেন যায়।',
    descEn: 'Near Sitakunda the train runs between hills and the sea.',
    segmentFragments: ['sitakunda'],
  ),
  ScenicSpot(
    id: 'bhairab_bridge',
    nameBn: 'ভৈরব সেতু ও মেঘনা',
    nameEn: 'Bhairab Bridge & Meghna',
    descBn: 'ভৈরব ও আশুগঞ্জের মাঝে মেঘনা নদীর ওপর সেতু — সূর্যাস্তে অপূর্ব।',
    descEn: 'The bridge over the Meghna between Bhairab and Ashuganj — lovely at sunset.',
    segmentFragments: ['bhairab', 'ashuganj'],
  ),
  ScenicSpot(
    id: 'coxsbazar_hills',
    nameBn: 'কক্সবাজার পথে পাহাড়',
    nameEn: 'Hills towards Cox\'s Bazar',
    descBn: 'দোহাজারী থেকে রামু-কক্সবাজারের পথে সবুজ পাহাড়ের সারি।',
    descEn: 'Green hill ranges on the way from Dohazari to Ramu–Cox\'s Bazar.',
    segmentFragments: ['dohazari', 'ramu'],
  ),
  ScenicSpot(
    id: 'padma_bridge',
    nameBn: 'পদ্মা সেতু',
    nameEn: 'Padma Bridge',
    descBn: 'পদ্মা নদীর ওপর দেশের সবচেয়ে বড় সেতু পার হয় ট্রেন।',
    descEn: 'The train crosses the country\'s largest bridge over the Padma.',
    segmentFragments: ['padma', 'bhanga'],
  ),
  ScenicSpot(
    id: 'tista_bridge',
    nameBn: 'তিস্তা সেতু',
    nameEn: 'Teesta Bridge',
    descBn: 'কাউনিয়া ও তিস্তা জংশনের মাঝে তিস্তা নদীর ওপর সেতু।',
    descEn: 'The bridge over the Teesta between Kaunia and Teesta Junction.',
    segmentFragments: ['kaunia', 'tista'],
  ),
];

/// Scenic spots visible on a route, given the stop station
/// names/slugs in order. Two-fragment spots need both stations on
/// the route (either direction); one-fragment spots need that
/// station. Pure and unit-tested.
List<ScenicSpot> scenicSpotsForRoute(List<String> stationNamesAndSlugs) {
  final haystacks =
      stationNamesAndSlugs.map((s) => s.toLowerCase()).toList();
  bool hasFragment(String fragment) =>
      haystacks.any((h) => h.contains(fragment));
  return scenicSpots
      .where((spot) => spot.segmentFragments.every(hasFragment))
      .toList();
}
