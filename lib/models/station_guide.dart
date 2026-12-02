/// Station guide — "স্টেশন থেকে যাতায়াত" (onward travel from a station).
///
/// A small curated set for major stations: well-known nearby
/// landmarks and typical onward transport (রিকশা / সিএনজি / বাস)
/// with ESTIMATED fare ranges. There is no verified per-station
/// fare dataset, so every fare here is a typical range and the UI
/// must label it "আনুমানিক ভাড়া" (estimated fare) and advise
/// agreeing the fare before the trip.
///
/// Stations without a curated entry get generic guidance with NO
/// invented numbers.
library;

/// One onward-travel option from a station.
class OnwardOption {
  const OnwardOption({
    required this.modeKey,
    required this.toBn,
    required this.toEn,
    this.fareMinBdt,
    this.fareMaxBdt,
  });

  /// l10n key for the transport mode (guide_mode_rickshaw etc.).
  final String modeKey;

  /// Where this option typically goes (landmark / area).
  final String toBn;
  final String toEn;

  /// Estimated fare range in BDT; null = no estimate shown.
  final int? fareMinBdt;
  final int? fareMaxBdt;

  bool get hasFareEstimate => fareMinBdt != null && fareMaxBdt != null;

  String toFor(String language) => language == 'bn' ? toBn : toEn;
}

/// Curated guide for one station.
class StationGuide {
  const StationGuide({
    required this.landmarksBn,
    required this.landmarksEn,
    required this.onward,
    required this.curated,
  });

  final List<String> landmarksBn;
  final List<String> landmarksEn;
  final List<OnwardOption> onward;

  /// True when this is a curated major-station entry; false for the
  /// generic fallback (no landmarks, no fare numbers).
  final bool curated;

  List<String> landmarksFor(String language) =>
      language == 'bn' ? landmarksBn : landmarksEn;
}

const _rickshaw = 'guide_mode_rickshaw';
const _cng = 'guide_mode_cng';
const _bus = 'guide_mode_bus';
const _rideShare = 'guide_mode_rideshare';

/// Curated entries keyed by lowercase station-name fragments matched
/// against the station slug/name. Fares are typical ranges for short
/// station-area trips, labelled as estimates in the UI.
const Map<String, StationGuide> _curated = {
  'kamalapur': StationGuide(
    curated: true,
    landmarksBn: ['মতিঝিল', 'গুলিস্তান', 'ঢাকা বিশ্ববিদ্যালয়', 'সদরঘাট'],
    landmarksEn: ['Motijheel', 'Gulistan', 'Dhaka University', 'Sadarghat'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'মতিঝিল / গুলিস্তান', toEn: 'Motijheel / Gulistan', fareMinBdt: 60, fareMaxBdt: 120),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 150, fareMaxBdt: 350),
      OnwardOption(modeKey: _bus, toBn: 'বাসস্ট্যান্ড থেকে সব দিকে', toEn: 'Buses to most areas', fareMinBdt: 20, fareMaxBdt: 60),
      OnwardOption(modeKey: _rideShare, toBn: 'অ্যাপে বাইক/গাড়ি', toEn: 'App bike/car', fareMinBdt: 120, fareMaxBdt: 400),
    ],
  ),
  'dhaka': StationGuide(
    curated: true,
    landmarksBn: ['মতিঝিল', 'গুলিস্তান', 'ঢাকা বিশ্ববিদ্যালয়', 'সদরঘাট'],
    landmarksEn: ['Motijheel', 'Gulistan', 'Dhaka University', 'Sadarghat'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'মতিঝিল / গুলিস্তান', toEn: 'Motijheel / Gulistan', fareMinBdt: 60, fareMaxBdt: 120),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 150, fareMaxBdt: 350),
      OnwardOption(modeKey: _bus, toBn: 'বাসস্ট্যান্ড থেকে সব দিকে', toEn: 'Buses to most areas', fareMinBdt: 20, fareMaxBdt: 60),
    ],
  ),
  'airport': StationGuide(
    curated: true,
    landmarksBn: ['হযরত শাহজালাল বিমানবন্দর', 'উত্তরা', 'বনানী'],
    landmarksEn: ['Hazrat Shahjalal Airport', 'Uttara', 'Banani'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'বিমানবন্দর টার্মিনাল', toEn: 'Airport terminal', fareMinBdt: 40, fareMaxBdt: 80),
      OnwardOption(modeKey: _cng, toBn: 'উত্তরা / বনানী', toEn: 'Uttara / Banani', fareMinBdt: 150, fareMaxBdt: 300),
      OnwardOption(modeKey: _bus, toBn: 'উত্তরা–মতিঝিল রুট', toEn: 'Uttara–Motijheel route', fareMinBdt: 30, fareMaxBdt: 70),
    ],
  ),
  'chattogram': StationGuide(
    curated: true,
    landmarksBn: ['নিউ মার্কেট', 'আগ্রাবাদ', 'পতেঙ্গা সৈকত', 'ফয়েজ লেক'],
    landmarksEn: ['New Market', 'Agrabad', 'Patenga Beach', 'Foy\'s Lake'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'নিউ মার্কেট / আগ্রাবাদ', toEn: 'New Market / Agrabad', fareMinBdt: 50, fareMaxBdt: 100),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 120, fareMaxBdt: 300),
      OnwardOption(modeKey: _bus, toBn: 'পতেঙ্গা / ফয়েজ লেক', toEn: 'Patenga / Foy\'s Lake', fareMinBdt: 30, fareMaxBdt: 80),
    ],
  ),
  'sylhet': StationGuide(
    curated: true,
    landmarksBn: ['জিন্দাবাজার', 'হযরত শাহজালাল মাজার', 'সুরমা নদী'],
    landmarksEn: ['Zindabazar', 'Hazrat Shahjalal Shrine', 'Surma River'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'জিন্দাবাজার / মাজার', toEn: 'Zindabazar / Shrine', fareMinBdt: 40, fareMaxBdt: 80),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 100, fareMaxBdt: 250),
      OnwardOption(modeKey: _bus, toBn: 'বাস টার্মিনাল', toEn: 'Bus terminal', fareMinBdt: 20, fareMaxBdt: 50),
    ],
  ),
  'khulna': StationGuide(
    curated: true,
    landmarksBn: ['সোনাডাঙ্গা বাস টার্মিনাল', 'রূপসা ঘাট', 'খুলনা বিশ্ববিদ্যালয়'],
    landmarksEn: ['Sonadanga Bus Terminal', 'Rupsha Ghat', 'Khulna University'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _cng, toBn: 'সোনাডাঙ্গা টার্মিনাল', toEn: 'Sonadanga Terminal', fareMinBdt: 100, fareMaxBdt: 220),
      OnwardOption(modeKey: _bus, toBn: 'বাস টার্মিনাল', toEn: 'Bus terminal', fareMinBdt: 20, fareMaxBdt: 50),
    ],
  ),
  'rajshahi': StationGuide(
    curated: true,
    landmarksBn: ['রাজশাহী বিশ্ববিদ্যালয়', 'পদ্মা গার্ডেন', 'সাহেব বাজার'],
    landmarksEn: ['Rajshahi University', 'Padma Garden', 'Saheb Bazar'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'সাহেব বাজার / বিশ্ববিদ্যালয়', toEn: 'Saheb Bazar / University', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 100, fareMaxBdt: 250),
      OnwardOption(modeKey: _bus, toBn: 'বাস টার্মিনাল', toEn: 'Bus terminal', fareMinBdt: 20, fareMaxBdt: 50),
    ],
  ),
  'rangpur': StationGuide(
    curated: true,
    landmarksBn: ['কারমাইকেল কলেজ', 'তাজহাট জমিদার বাড়ি', 'বেগম রোকেয়া বিশ্ববিদ্যালয়'],
    landmarksEn: ['Carmichael College', 'Tajhat Palace', 'Begum Rokeya University'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _cng, toBn: 'বাস টার্মিনাল', toEn: 'Bus terminal', fareMinBdt: 80, fareMaxBdt: 200),
    ],
  ),
  'mymensingh': StationGuide(
    curated: true,
    landmarksBn: ['বাংলাদেশ কৃষি বিশ্ববিদ্যালয়', 'ব্রহ্মপুত্র নদ', 'শশী লজ'],
    landmarksEn: ['Bangladesh Agricultural University', 'Brahmaputra River', 'Shashi Lodge'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _cng, toBn: 'বাস টার্মিনাল', toEn: 'Bus terminal', fareMinBdt: 80, fareMaxBdt: 200),
    ],
  ),
  'cox': StationGuide(
    curated: true,
    landmarksBn: ['কক্সবাজার সৈকত', 'কলাতলী', 'সুগন্ধা পয়েন্ট'],
    landmarksEn: ['Cox\'s Bazar Beach', 'Kolatoli', 'Sugandha Point'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'সৈকত / কলাতলী', toEn: 'Beach / Kolatoli', fareMinBdt: 60, fareMaxBdt: 150),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the town', fareMinBdt: 100, fareMaxBdt: 250),
    ],
  ),
  'joydebpur': StationGuide(
    curated: true,
    landmarksBn: ['জয়দেবপুর বাসস্ট্যান্ড', 'ভাওয়াল জাতীয় উদ্যান', 'গাজীপুর চৌরাস্তা'],
    landmarksEn: ['Joydebpur Bus Stand', 'Bhawal National Park', 'Gazipur Chowrasta'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'জয়দেবপুর বাসস্ট্যান্ড', toEn: 'Joydebpur Bus Stand', fareMinBdt: 30, fareMaxBdt: 70),
      OnwardOption(modeKey: _cng, toBn: 'চৌরাস্তা / শিমুলতলী', toEn: 'Chowrasta / Shimultoli', fareMinBdt: 80, fareMaxBdt: 200),
      OnwardOption(modeKey: _bus, toBn: 'ঢাকাগামী বাস', toEn: 'Buses to Dhaka', fareMinBdt: 40, fareMaxBdt: 100),
    ],
  ),
  'narayanganj': StationGuide(
    curated: true,
    landmarksBn: ['চাষাড়া', 'শীতলক্ষ্যা নদী', 'সোনারগাঁও'],
    landmarksEn: ['Chashara', 'Shitalakshya River', 'Sonargaon'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'চাষাড়া', toEn: 'Chashara', fareMinBdt: 30, fareMaxBdt: 70),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 80, fareMaxBdt: 200),
      OnwardOption(modeKey: _bus, toBn: 'ঢাকাগামী বাস', toEn: 'Buses to Dhaka', fareMinBdt: 40, fareMaxBdt: 90),
    ],
  ),
  'cumilla': StationGuide(
    curated: true,
    landmarksBn: ['কান্দিরপাড়', 'শালবন বিহার', 'ধর্মসাগর'],
    landmarksEn: ['Kandirpar', 'Shalban Vihara', 'Dharmasagar'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'কান্দিরপাড়', toEn: 'Kandirpar', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 100, fareMaxBdt: 250),
    ],
  ),
  'comilla': StationGuide(
    curated: true,
    landmarksBn: ['কান্দিরপাড়', 'শালবন বিহার', 'ধর্মসাগর'],
    landmarksEn: ['Kandirpar', 'Shalban Vihara', 'Dharmasagar'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'কান্দিরপাড়', toEn: 'Kandirpar', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _cng, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 100, fareMaxBdt: 250),
    ],
  ),
  'tongi': StationGuide(
    curated: true,
    landmarksBn: ['টঙ্গী বাজার', 'তুরাগ নদ', 'গাজীপুর চৌরাস্তা'],
    landmarksEn: ['Tongi Bazar', 'Turag River', 'Gazipur Chowrasta'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'টঙ্গী বাজার', toEn: 'Tongi Bazar', fareMinBdt: 30, fareMaxBdt: 70),
      OnwardOption(modeKey: _bus, toBn: 'ঢাকা / গাজীপুর', toEn: 'Dhaka / Gazipur', fareMinBdt: 30, fareMaxBdt: 80),
    ],
  ),
  'sreemangal': StationGuide(
    curated: true,
    landmarksBn: ['চা বাগান', 'লাউয়াছড়া জাতীয় উদ্যান', 'মাধবপুর লেক'],
    landmarksEn: ['Tea Gardens', 'Lawachara National Park', 'Madhabpur Lake'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'শহরের ভেতরে', toEn: 'Within the town', fareMinBdt: 40, fareMaxBdt: 100),
      OnwardOption(modeKey: _cng, toBn: 'চা বাগান / লাউয়াছড়া', toEn: 'Tea gardens / Lawachara', fareMinBdt: 150, fareMaxBdt: 350),
    ],
  ),
  'dinajpur': StationGuide(
    curated: true,
    landmarksBn: ['কান্তজিউ মন্দির', 'রামসাগর', 'হাজী মোহাম্মদ দানেশ বিশ্ববিদ্যালয়'],
    landmarksEn: ['Kantajew Temple', 'Ramsagar', 'HSTU'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _cng, toBn: 'বাস টার্মিনাল', toEn: 'Bus terminal', fareMinBdt: 80, fareMaxBdt: 200),
    ],
  ),
  'jashore': StationGuide(
    curated: true,
    landmarksBn: ['যশোর বিমানবন্দর', 'বেনাপোল স্থলবন্দর'],
    landmarksEn: ['Jashore Airport', 'Benapole Land Port'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'শহরের ভেতরে', toEn: 'Within the city', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _bus, toBn: 'বেনাপোল / খুলনা', toEn: 'Benapole / Khulna', fareMinBdt: 50, fareMaxBdt: 120),
    ],
  ),
  'bogura': StationGuide(
    curated: true,
    landmarksBn: ['মহাস্থানগড়', 'সাতমাথা'],
    landmarksEn: ['Mahasthangarh', 'Satmatha'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'সাতমাথা', toEn: 'Satmatha', fareMinBdt: 40, fareMaxBdt: 90),
      OnwardOption(modeKey: _cng, toBn: 'মহাস্থানগড়', toEn: 'Mahasthangarh', fareMinBdt: 150, fareMaxBdt: 300),
    ],
  ),
  'bhairab': StationGuide(
    curated: true,
    landmarksBn: ['মেঘনা নদী', 'ভৈরব বাজার'],
    landmarksEn: ['Meghna River', 'Bhairab Bazar'],
    onward: [
      OnwardOption(modeKey: _rickshaw, toBn: 'ভৈরব বাজার', toEn: 'Bhairab Bazar', fareMinBdt: 30, fareMaxBdt: 70),
      OnwardOption(modeKey: _bus, toBn: 'বাসস্ট্যান্ড', toEn: 'Bus stand', fareMinBdt: 20, fareMaxBdt: 60),
    ],
  ),
};

/// Generic fallback: transport exists at most stations, but no
/// numbers are invented for stations we have not curated.
const StationGuide genericStationGuide = StationGuide(
  curated: false,
  landmarksBn: [],
  landmarksEn: [],
  onward: [
    OnwardOption(modeKey: _rickshaw, toBn: 'স্টেশন এলাকা', toEn: 'Station area'),
    OnwardOption(modeKey: _cng, toBn: 'শহর/বাজারের দিকে', toEn: 'Towards town/bazar'),
    OnwardOption(modeKey: _bus, toBn: 'কাছের বাসস্ট্যান্ড', toEn: 'Nearest bus stand'),
  ],
);

/// Returns the curated guide for a station when one exists
/// (matched on slug/name fragments), otherwise the generic guide.
StationGuide guideForStation({required String slug, required String nameEn}) {
  final haystack = '${slug.toLowerCase()} ${nameEn.toLowerCase()}';
  for (final entry in _curated.entries) {
    if (haystack.contains(entry.key)) return entry.value;
  }
  return genericStationGuide;
}

/// Station facilities — "স্টেশনের সুবিধা".
///
/// ONLY well-known, common-knowledge facilities at major stations
/// are listed (large divisional/terminal stations where waiting
/// rooms, toilets, food stalls and ticket counters are standard,
/// publicly known features). Everywhere else the UI shows
/// "তথ্য যাচাই বাকি" (verification pending) — facilities are never
/// invented. Basis: Bangladesh Railway's major-station facilities
/// as commonly published/known; no per-station survey exists in our
/// dataset, so the list stays small and conservative.
class StationFacilities {
  const StationFacilities({
    required this.waitingRoom,
    required this.toilet,
    required this.foodStalls,
    required this.ticketCounterNoteKey,
  });

  final bool waitingRoom;
  final bool toilet;
  final bool foodStalls;

  /// l10n key for ticket-counter guidance (hours vary; no exact
  /// hours are claimed).
  final String ticketCounterNoteKey;
}

const StationFacilities _majorFacilities = StationFacilities(
  waitingRoom: true,
  toilet: true,
  foodStalls: true,
  ticketCounterNoteKey: 'facility_ticket_counter_major',
);

/// Major stations with well-known standard facilities.
const Map<String, StationFacilities> _facilities = {
  'kamalapur': _majorFacilities,
  'dhaka': _majorFacilities,
  'airport': _majorFacilities,
  'chattogram': _majorFacilities,
  'sylhet': _majorFacilities,
  'khulna': _majorFacilities,
  'rajshahi': _majorFacilities,
  'rangpur': _majorFacilities,
  'mymensingh': _majorFacilities,
  'cox': _majorFacilities,
  'joydebpur': _majorFacilities,
  'narayanganj': _majorFacilities,
  'cumilla': _majorFacilities,
  'comilla': _majorFacilities,
  'tongi': _majorFacilities,
  'dinajpur': _majorFacilities,
  'jashore': _majorFacilities,
  'bogura': _majorFacilities,
  'bhairab': _majorFacilities,
  'sreemangal': _majorFacilities,
  'ishwardi': _majorFacilities,
  'panchagarh': _majorFacilities,
  'lalmonirhat': _majorFacilities,
  'parbatipur': _majorFacilities,
  'santahar': _majorFacilities,
  'akhaura': _majorFacilities,
  'feni': _majorFacilities,
  'laksham': _majorFacilities,
};

/// Facilities for a station, or null when unverified (UI shows
/// "তথ্য যাচাই বাকি").
StationFacilities? facilitiesForStation({
  required String slug,
  required String nameEn,
}) {
  final haystack = '${slug.toLowerCase()} ${nameEn.toLowerCase()}';
  for (final entry in _facilities.entries) {
    if (haystack.contains(entry.key)) return entry.value;
  }
  return null;
}
