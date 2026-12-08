/// Bangladesh Railway zone (East / West) for a station, derived
/// from its district.
///
/// Bangladesh Railway runs two zones split by the Jamuna river:
/// East Zone (Dhaka + Chattogram railway divisions) and West Zone
/// (Paksey + Lalmonirhat divisions) — Bangladesh Railway
/// Information Book 2024. In civil-division terms the East covers
/// the Dhaka, Chattogram, Sylhet and Mymensingh divisions and the
/// West covers Rajshahi, Rangpur, Khulna and Barishal (Barishal
/// division has no railway). Two border districts are exceptions:
/// Tangail and Faridpur (both in Dhaka civil division) are under
/// the West Zone (news-sourced from the 2024 railway report;
/// verbatim confirmation in a railway publication is still
/// pending, so the UI labels the zone basis as a district-based
/// estimate with border districts pending verification).
///
/// The district comes from the bundled map dataset (COD-AB
/// boundaries). Stations without a verified district stay
/// [StationZone.unknown] — never guessed.
enum StationZone { east, west, unknown }

/// Civil division (lowercase English) → zone, before the two
/// border-district exceptions below.
const Map<String, StationZone> _divisionZone = {
  'dhaka': StationZone.east,
  'chattogram': StationZone.east,
  'sylhet': StationZone.east,
  'mymensingh': StationZone.east,
  'rajshahi': StationZone.west,
  'rangpur': StationZone.west,
  'khulna': StationZone.west,
  'barishal': StationZone.west,
};

/// District (lowercase English, COD-AB naming) → civil division.
/// All 64 districts are listed so future dataset districts resolve
/// without a code change.
const Map<String, String> _districtDivision = {
  // Dhaka division
  'dhaka': 'dhaka',
  'faridpur': 'dhaka',
  'gazipur': 'dhaka',
  'gopalganj': 'dhaka',
  'kishoreganj': 'dhaka',
  'madaripur': 'dhaka',
  'manikganj': 'dhaka',
  'munshiganj': 'dhaka',
  'narayanganj': 'dhaka',
  'narsingdi': 'dhaka',
  'rajbari': 'dhaka',
  'shariatpur': 'dhaka',
  'tangail': 'dhaka',
  // Chattogram division
  'bandarban': 'chattogram',
  'brahmanbaria': 'chattogram',
  'chandpur': 'chattogram',
  'chattogram': 'chattogram',
  "cox's bazar": 'chattogram',
  'cumilla': 'chattogram',
  'feni': 'chattogram',
  'khagrachhari': 'chattogram',
  'lakshmipur': 'chattogram',
  'noakhali': 'chattogram',
  'rangamati': 'chattogram',
  // Sylhet division
  'habiganj': 'sylhet',
  'moulvibazar': 'sylhet',
  'sunamganj': 'sylhet',
  'sylhet': 'sylhet',
  // Mymensingh division
  'jamalpur': 'mymensingh',
  'mymensingh': 'mymensingh',
  'netrakona': 'mymensingh',
  'sherpur': 'mymensingh',
  // Rajshahi division
  'bogura': 'rajshahi',
  'chapainababganj': 'rajshahi',
  'joypurhat': 'rajshahi',
  'naogaon': 'rajshahi',
  'natore': 'rajshahi',
  'pabna': 'rajshahi',
  'rajshahi': 'rajshahi',
  'sirajganj': 'rajshahi',
  // Rangpur division
  'dinajpur': 'rangpur',
  'gaibandha': 'rangpur',
  'kurigram': 'rangpur',
  'lalmonirhat': 'rangpur',
  'nilphamari': 'rangpur',
  'panchagarh': 'rangpur',
  'rangpur': 'rangpur',
  'thakurgaon': 'rangpur',
  // Khulna division
  'bagerhat': 'khulna',
  'chuadanga': 'khulna',
  'jashore': 'khulna',
  'jhenaidah': 'khulna',
  'khulna': 'khulna',
  'kushtia': 'khulna',
  'magura': 'khulna',
  'meherpur': 'khulna',
  'narail': 'khulna',
  'satkhira': 'khulna',
  // Barishal division (no railway, listed for completeness)
  'barguna': 'barishal',
  'barishal': 'barishal',
  'bhola': 'barishal',
  'jhalokati': 'barishal',
  'patuakhali': 'barishal',
  'pirojpur': 'barishal',
};

/// Border districts that sit in Dhaka civil division but under
/// the West Zone (news-sourced; railway-publication confirmation
/// pending — see the file doc comment).
const Set<String> _westExceptions = {'tangail', 'faridpur'};

/// Zone for an English district name from the map dataset, or
/// [StationZone.unknown] when the district is missing or not a
/// known Bangladesh district.
StationZone zoneForDistrict(String? districtEn) {
  if (districtEn == null) return StationZone.unknown;
  final district = districtEn.trim().toLowerCase();
  if (district.isEmpty) return StationZone.unknown;
  if (_westExceptions.contains(district)) return StationZone.west;
  final division = _districtDivision[district];
  if (division == null) return StationZone.unknown;
  return _divisionZone[division] ?? StationZone.unknown;
}
