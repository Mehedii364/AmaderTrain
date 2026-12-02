/// Seat-map layouts — "সিট ম্যাপ" (typical coach seat arrangements).
///
/// Bangladesh Railway coach interiors vary by coach series, so every
/// layout here is TYPICAL and the UI labels it
/// "সাধারণ লেআউট — কোচভেদে বদলাতে পারে". Seat numbering follows the
/// common row-major pattern from the front (locomotive end) of the
/// coach. Toilets are typically at both ends of intercity coaches;
/// charging points are typically at seat rows in AC/Snigdha coaches
/// and near the ends in Shovon Chair — guidance, not a guarantee.
///
/// Pure logic, unit-tested.
library;

enum SeatClass {
  shovonChair,
  snigdha,
  acSeat,
  acBerth,
  shovon,
  firstClass,
}

enum SeatPosition { window, aisle, middle, lowerBerth, upperBerth }

class SeatLayout {
  const SeatLayout({
    required this.seatClass,
    required this.nameKey,
    required this.seatsPerRow,
    required this.rowPattern,
    required this.rows,
    required this.isBerth,
    required this.chargingNoteKey,
  });

  final SeatClass seatClass;

  /// l10n key for the class name.
  final String nameKey;

  /// Seats across one row (left→right facing travel direction).
  final int seatsPerRow;

  /// Position of each seat across a row, e.g. [window, aisle, aisle,
  /// window] for a 2+2 layout.
  final List<SeatPosition> rowPattern;

  /// Typical number of rows (or berth bays).
  final int rows;

  final bool isBerth;

  /// l10n key describing where charging points typically are.
  final String chargingNoteKey;

  int get totalSeats => seatsPerRow * rows;
}

const Map<SeatClass, SeatLayout> seatLayouts = {
  SeatClass.shovonChair: SeatLayout(
    seatClass: SeatClass.shovonChair,
    nameKey: 'seat_class_shovon_chair',
    seatsPerRow: 4,
    rowPattern: [
      SeatPosition.window,
      SeatPosition.aisle,
      SeatPosition.aisle,
      SeatPosition.window,
    ],
    rows: 15,
    isBerth: false,
    chargingNoteKey: 'seat_charging_ends',
  ),
  SeatClass.snigdha: SeatLayout(
    seatClass: SeatClass.snigdha,
    nameKey: 'seat_class_snigdha',
    seatsPerRow: 4,
    rowPattern: [
      SeatPosition.window,
      SeatPosition.aisle,
      SeatPosition.aisle,
      SeatPosition.window,
    ],
    rows: 13,
    isBerth: false,
    chargingNoteKey: 'seat_charging_seat',
  ),
  SeatClass.acSeat: SeatLayout(
    seatClass: SeatClass.acSeat,
    nameKey: 'seat_class_ac_seat',
    seatsPerRow: 4,
    rowPattern: [
      SeatPosition.window,
      SeatPosition.aisle,
      SeatPosition.aisle,
      SeatPosition.window,
    ],
    rows: 14,
    isBerth: false,
    chargingNoteKey: 'seat_charging_seat',
  ),
  SeatClass.acBerth: SeatLayout(
    seatClass: SeatClass.acBerth,
    nameKey: 'seat_class_ac_berth',
    // Berth bays: each "row" is a bay of 4 berths (2 lower, 2 upper)
    // plus side berths; modelled as 4 across for guidance.
    seatsPerRow: 4,
    rowPattern: [
      SeatPosition.lowerBerth,
      SeatPosition.upperBerth,
      SeatPosition.lowerBerth,
      SeatPosition.upperBerth,
    ],
    rows: 8,
    isBerth: true,
    chargingNoteKey: 'seat_charging_seat',
  ),
  SeatClass.shovon: SeatLayout(
    seatClass: SeatClass.shovon,
    nameKey: 'seat_class_shovon',
    seatsPerRow: 5,
    rowPattern: [
      SeatPosition.window,
      SeatPosition.middle,
      SeatPosition.aisle,
      SeatPosition.aisle,
      SeatPosition.window,
    ],
    rows: 14,
    isBerth: false,
    chargingNoteKey: 'seat_charging_none',
  ),
  SeatClass.firstClass: SeatLayout(
    seatClass: SeatClass.firstClass,
    nameKey: 'seat_class_first',
    seatsPerRow: 4,
    rowPattern: [
      SeatPosition.window,
      SeatPosition.aisle,
      SeatPosition.aisle,
      SeatPosition.window,
    ],
    rows: 11,
    isBerth: false,
    chargingNoteKey: 'seat_charging_seat',
  ),
};

/// Row index (0-based from the front) of a 1-based seat number.
int seatRow(SeatLayout layout, int seatNumber) =>
    (seatNumber - 1) ~/ layout.seatsPerRow;

/// Position (window/aisle/…) of a 1-based seat number, or null when
/// the number is outside the typical layout.
SeatPosition? seatPositionFor(SeatLayout layout, int seatNumber) {
  if (seatNumber < 1 || seatNumber > layout.totalSeats) return null;
  return layout.rowPattern[(seatNumber - 1) % layout.seatsPerRow];
}

/// Which coach end (front/rear) is nearer for toilets: toilets are
/// typically at both ends, so the nearer end wins. Returns
/// 'front' or 'rear'.
String nearestToiletEnd(SeatLayout layout, int seatNumber) {
  final row = seatRow(layout, seatNumber);
  return row * 2 < layout.rows ? 'front' : 'rear';
}

/// l10n key for a seat position.
String seatPositionKey(SeatPosition position) => switch (position) {
      SeatPosition.window => 'seat_window',
      SeatPosition.aisle => 'seat_aisle',
      SeatPosition.middle => 'seat_middle',
      SeatPosition.lowerBerth => 'seat_lower_berth',
      SeatPosition.upperBerth => 'seat_upper_berth',
    };

/// Maps a fare travel-class string (dataset wording varies) to a
/// seat layout, or null when unknown.
SeatLayout? layoutForTravelClass(String travelClass) {
  final t = travelClass.toLowerCase();
  if (t.contains('berth') || t.contains('বার্থ')) {
    return seatLayouts[SeatClass.acBerth];
  }
  if (t.contains('snigdha') || t.contains('স্নিগ্ধা')) {
    return seatLayouts[SeatClass.snigdha];
  }
  if (t.contains('ac') || t.contains('এসি')) {
    return seatLayouts[SeatClass.acSeat];
  }
  if (t.contains('first') || t.contains('প্রথম')) {
    return seatLayouts[SeatClass.firstClass];
  }
  if (t.contains('shovon') && t.contains('chair') ||
      t.contains('শোভন চেয়ার')) {
    return seatLayouts[SeatClass.shovonChair];
  }
  if (t.contains('shovon') || t.contains('শোভন')) {
    return seatLayouts[SeatClass.shovon];
  }
  return null;
}
