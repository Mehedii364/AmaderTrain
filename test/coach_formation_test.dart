import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/l10n/app_strings.dart';
import 'package:train_tracker_bd/models/coach_formation.dart';

void main() {
  group('typical intercity formation', () {
    test('locomotive first, guard brake last', () {
      expect(typicalIntercityFormation.first.kind, CoachKind.locomotive);
      expect(typicalIntercityFormation.last.kind, CoachKind.guardBrake);
    });

    test('passenger coaches carry unique Bangla letters in order', () {
      final letters = typicalIntercityFormation
          .where((c) => c.isPassengerCoach)
          .map((c) => c.letter)
          .toList();
      expect(letters, ['ক', 'খ', 'গ', 'ঘ', 'ঙ', 'চ', 'ছ', 'জ', 'ঝ']);
      expect(letters.toSet().length, letters.length);
    });

    test('non-passenger vehicles have no letter', () {
      for (final unit in typicalIntercityFormation) {
        if (unit.kind == CoachKind.locomotive ||
            unit.kind == CoachKind.powerCar ||
            unit.kind == CoachKind.diningCar ||
            unit.kind == CoachKind.guardBrake) {
          expect(unit.letter, isNull);
          expect(unit.isPassengerCoach, isFalse);
        }
      }
    });
  });

  group('formationForTrainType', () {
    test('local and commuter types get the short rake', () {
      expect(formationForTrainType('Local'), typicalLocalFormation);
      expect(formationForTrainType('Commuter'), typicalLocalFormation);
      expect(formationForTrainType('লোকাল'), typicalLocalFormation);
    });

    test('intercity and unknown types get the intercity rake', () {
      expect(formationForTrainType('Intercity'), typicalIntercityFormation);
      expect(formationForTrainType(null), typicalIntercityFormation);
      expect(formationForTrainType(''), typicalIntercityFormation);
    });
  });

  group('coachZone', () {
    test('front, middle and rear thirds of a 13-unit formation', () {
      expect(coachZone(0, 13), CoachZone.front);
      expect(coachZone(2, 13), CoachZone.front);
      expect(coachZone(5, 13), CoachZone.middle);
      expect(coachZone(8, 13), CoachZone.middle);
      expect(coachZone(10, 13), CoachZone.rear);
      expect(coachZone(12, 13), CoachZone.rear);
    });

    test('degenerate totals stay safe', () {
      expect(coachZone(0, 0), CoachZone.middle);
      expect(coachZone(0, 1), CoachZone.front);
    });
  });

  group('coach lookup helpers', () {
    test('coachIndexForLetter finds coaches and misses cleanly', () {
      expect(coachIndexForLetter(typicalIntercityFormation, 'ক'), 2);
      expect(coachIndexForLetter(typicalIntercityFormation, 'চ'), 7);
      expect(coachIndexForLetter(typicalIntercityFormation, 'ট'), -1);
    });

    test('passengerCoachOrdinal counts only lettered coaches', () {
      expect(passengerCoachOrdinal(typicalIntercityFormation, 2), 1);
      expect(passengerCoachOrdinal(typicalIntercityFormation, 7), 6);
      expect(passengerCoachOrdinal(typicalIntercityFormation, 11), 9);
      expect(passengerCoachOrdinal(typicalIntercityFormation, 0), isNull);
      expect(passengerCoachOrdinal(typicalIntercityFormation, 8), isNull);
      expect(passengerCoachOrdinal(typicalIntercityFormation, 99), isNull);
    });
  });

  group('platform position', () {
    test('platformFraction runs loco-end to rear-end', () {
      expect(platformFraction(0, 13), closeTo(0.5 / 13, 1e-9));
      expect(platformFraction(12, 13), closeTo(12.5 / 13, 1e-9));
      expect(platformFraction(6, 13), closeTo(0.5, 1e-9));
    });

    test('platformFraction is monotonic and safe on degenerate input', () {
      var previous = -1.0;
      for (var i = 0; i < 13; i++) {
        final fraction = platformFraction(i, 13);
        expect(fraction, greaterThan(previous));
        previous = fraction;
      }
      expect(platformFraction(0, 0), 0.5);
    });

    test('platform guidance keys follow the zone', () {
      expect(platformGuidanceKey(CoachZone.front), 'platform_stand_front');
      expect(platformGuidanceKey(CoachZone.middle), 'platform_stand_middle');
      expect(platformGuidanceKey(CoachZone.rear), 'platform_stand_rear');
    });
  });

  group('l10n parity for coach strings', () {
    test('every coach class and zone key exists in both languages', () {
      const en = AppStrings('en');
      const bn = AppStrings('bn');
      final keys = <String>{
        for (final unit in typicalIntercityFormation) unit.classKey,
        for (final zone in CoachZone.values) coachZoneKey(zone),
        'coach_position_title',
        'coach_typical_note',
        'coach_tap_hint',
        'coach_my_coach',
        'coach_from_loco',
        'coach_direction_front',
        'ride_3d_driver',
        'ride_3d_coach_selected',
        'points_unlimited',
        'points_unlimited_note',
        'platform_title',
        'platform_rear_end',
        'platform_you_stand',
        'platform_pick_coach',
        'platform_typical_note',
        'platform_stand_front',
        'platform_stand_middle',
        'platform_stand_rear',
        'platform_where_coach',
      };
      for (final key in keys) {
        expect(en.get(key), isNot(key), reason: 'missing en: $key');
        expect(bn.get(key), isNot(key), reason: 'missing bn: $key');
        expect(en.get(key), isNotEmpty);
        expect(bn.get(key), isNotEmpty);
      }
    });
  });
}
