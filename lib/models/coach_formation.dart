/// Coach (bogie) formation model — "কোন বগি কোথায়" (which coach is where).
///
/// Bangladesh Railway intercity trains carry Bangla coach letters
/// (ক, খ, গ, ঘ, ঙ, চ, ছ, জ, ঝ, ঞ, ট, ঠ, ড, ঢ, ণ…) painted on each
/// coach, with classes such as শোভন চেয়ার (Shovon Chair), স্নিগ্ধা
/// (Snigdha, AC chair) and এসি বার্থ (AC Berth).
///
/// HONESTY: the bundled timetable dataset has no verified per-train
/// coach compositions, so this file defines a TYPICAL intercity
/// formation only. Every UI surface that shows it must carry the
/// "সাধারণ গঠন — ট্রেনভেদে বদলাতে পারে" (typical formation, may vary
/// by train) label. Nothing here is presented as a verified rake for
/// a specific train.
library;

/// What a unit in the formation is.
enum CoachKind {
  locomotive,
  powerCar,
  shovonChair,
  snigdha,
  acBerth,
  diningCar,
  guardBrake,
}

/// One vehicle in the train formation, front (locomotive end) first.
class CoachUnit {
  const CoachUnit({
    required this.kind,
    this.letter,
  });

  final CoachKind kind;

  /// Bangla coach letter painted on the coach (e.g. 'ক'), or null for
  /// vehicles that carry no passenger coach letter (locomotive, power
  /// car, dining car, guard brake).
  final String? letter;

  /// l10n key for the class/vehicle name.
  String get classKey => switch (kind) {
        CoachKind.locomotive => 'coach_locomotive',
        CoachKind.powerCar => 'coach_power_car',
        CoachKind.shovonChair => 'coach_shovon_chair',
        CoachKind.snigdha => 'coach_snigdha',
        CoachKind.acBerth => 'coach_ac_berth',
        CoachKind.diningCar => 'coach_dining_car',
        CoachKind.guardBrake => 'coach_guard_brake',
      };

  /// True for coaches passengers board by letter.
  bool get isPassengerCoach => letter != null;
}

/// Where a coach sits in the formation, for platform guidance.
enum CoachZone { front, middle, rear }

/// Zone of the unit at [index] in a formation of [total] units.
/// Front third = সামনে (near the locomotive), middle third =
/// মাঝখানে, rear third = পেছনে.
CoachZone coachZone(int index, int total) {
  if (total <= 0) return CoachZone.middle;
  final third = total / 3;
  if (index < third) return CoachZone.front;
  if (index < third * 2) return CoachZone.middle;
  return CoachZone.rear;
}

/// l10n key for a [CoachZone] guidance label.
String coachZoneKey(CoachZone zone) => switch (zone) {
      CoachZone.front => 'coach_zone_front',
      CoachZone.middle => 'coach_zone_middle',
      CoachZone.rear => 'coach_zone_rear',
    };

/// Typical intercity formation (locomotive first), labelled as
/// typical wherever shown. Letters follow the Bangladesh Railway
/// sequence; classes reflect a common intercity rake.
const List<CoachUnit> typicalIntercityFormation = [
  CoachUnit(kind: CoachKind.locomotive),
  CoachUnit(kind: CoachKind.powerCar),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'ক'),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'খ'),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'গ'),
  CoachUnit(kind: CoachKind.snigdha, letter: 'ঘ'),
  CoachUnit(kind: CoachKind.snigdha, letter: 'ঙ'),
  CoachUnit(kind: CoachKind.acBerth, letter: 'চ'),
  CoachUnit(kind: CoachKind.diningCar),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'ছ'),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'জ'),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'ঝ'),
  CoachUnit(kind: CoachKind.guardBrake),
];

/// Typical shorter formation for local/commuter trains.
const List<CoachUnit> typicalLocalFormation = [
  CoachUnit(kind: CoachKind.locomotive),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'ক'),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'খ'),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'গ'),
  CoachUnit(kind: CoachKind.shovonChair, letter: 'ঘ'),
  CoachUnit(kind: CoachKind.guardBrake),
];

/// Picks the typical formation for a train type string. Anything that
/// looks like a local/commuter service gets the shorter rake; every
/// other train gets the intercity rake. Both are typical formations,
/// never a verified per-train rake.
List<CoachUnit> formationForTrainType(String? trainType) {
  final type = (trainType ?? '').toLowerCase();
  final isLocal = type.contains('local') ||
      type.contains('commuter') ||
      type.contains('লোকাল') ||
      type.contains('কমিউটার');
  return isLocal ? typicalLocalFormation : typicalIntercityFormation;
}

/// Index of the coach with [letter] in [formation], or -1.
int coachIndexForLetter(List<CoachUnit> formation, String letter) {
  for (var i = 0; i < formation.length; i++) {
    if (formation[i].letter == letter) return i;
  }
  return -1;
}

/// Passenger-facing ordinal: "locomotive থেকে N নম্বর বগি" counts only
/// passenger coaches (letters), starting at 1. Returns null for
/// non-passenger vehicles.
int? passengerCoachOrdinal(List<CoachUnit> formation, int index) {
  if (index < 0 || index >= formation.length) return null;
  if (!formation[index].isPassengerCoach) return null;
  var ordinal = 0;
  for (var i = 0; i <= index; i++) {
    if (formation[i].isPassengerCoach) ordinal++;
  }
  return ordinal;
}

/// Where a coach typically stops along the platform, as a fraction
/// 0..1 measured from the locomotive (front) end of the platform to
/// the rear end. The train fills the platform in formation order, so
/// coach [index] of [total] units centres at (index + 0.5) / total.
///
/// This is formation-based guidance only — real stopping positions
/// vary by station and train length, which the UI states.
double platformFraction(int index, int total) {
  if (total <= 0) return 0.5;
  return ((index + 0.5) / total).clamp(0.0, 1.0);
}

/// l10n key for the "stand here" platform guidance of a zone.
String platformGuidanceKey(CoachZone zone) => switch (zone) {
      CoachZone.front => 'platform_stand_front',
      CoachZone.middle => 'platform_stand_middle',
      CoachZone.rear => 'platform_stand_rear',
    };
