import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/seat_layout.dart';

void main() {
  group('seatPositionFor', () {
    final shovonChair = seatLayouts[SeatClass.shovonChair]!;

    test('2+2 layout: seats 1 and 4 are windows, 2 and 3 aisle', () {
      expect(seatPositionFor(shovonChair, 1), SeatPosition.window);
      expect(seatPositionFor(shovonChair, 2), SeatPosition.aisle);
      expect(seatPositionFor(shovonChair, 3), SeatPosition.aisle);
      expect(seatPositionFor(shovonChair, 4), SeatPosition.window);
      expect(seatPositionFor(shovonChair, 5), SeatPosition.window);
    });

    test('out-of-range seats return null', () {
      expect(seatPositionFor(shovonChair, 0), isNull);
      expect(seatPositionFor(shovonChair, shovonChair.totalSeats + 1), isNull);
      expect(seatPositionFor(shovonChair, -3), isNull);
    });

    test('shovon 2+3 layout has a middle seat', () {
      final shovon = seatLayouts[SeatClass.shovon]!;
      expect(seatPositionFor(shovon, 1), SeatPosition.window);
      expect(seatPositionFor(shovon, 2), SeatPosition.middle);
      expect(seatPositionFor(shovon, 3), SeatPosition.aisle);
      expect(seatPositionFor(shovon, 5), SeatPosition.window);
    });

    test('AC berth alternates lower and upper', () {
      final berth = seatLayouts[SeatClass.acBerth]!;
      expect(seatPositionFor(berth, 1), SeatPosition.lowerBerth);
      expect(seatPositionFor(berth, 2), SeatPosition.upperBerth);
      expect(berth.isBerth, isTrue);
    });
  });

  group('nearestToiletEnd', () {
    final layout = seatLayouts[SeatClass.shovonChair]!; // 15 rows

    test('front rows point to the front toilet', () {
      expect(nearestToiletEnd(layout, 1), 'front');
      expect(nearestToiletEnd(layout, 20), 'front');
    });

    test('rear rows point to the rear toilet', () {
      expect(nearestToiletEnd(layout, layout.totalSeats), 'rear');
      expect(nearestToiletEnd(layout, 40), 'rear');
    });
  });

  group('layoutForTravelClass', () {
    test('maps dataset class names', () {
      expect(layoutForTravelClass('AC Berth')?.seatClass, SeatClass.acBerth);
      expect(layoutForTravelClass('Snigdha')?.seatClass, SeatClass.snigdha);
      expect(layoutForTravelClass('AC Seat')?.seatClass, SeatClass.acSeat);
      expect(layoutForTravelClass('First Class')?.seatClass,
          SeatClass.firstClass);
      expect(layoutForTravelClass('Shovon Chair')?.seatClass,
          SeatClass.shovonChair);
      expect(layoutForTravelClass('Shovon')?.seatClass, SeatClass.shovon);
    });

    test('unknown classes return null', () {
      expect(layoutForTravelClass(''), isNull);
      expect(layoutForTravelClass('Mystery'), isNull);
    });
  });

  group('layout sanity', () {
    test('every layout pattern matches seatsPerRow', () {
      for (final layout in seatLayouts.values) {
        expect(layout.rowPattern.length, layout.seatsPerRow,
            reason: layout.nameKey);
        expect(layout.totalSeats, greaterThan(0));
      }
    });
  });
}
