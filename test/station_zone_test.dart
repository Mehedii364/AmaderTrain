import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/services/station_zone.dart';

void main() {
  group('zoneForDistrict', () {
    test('East Zone divisions', () {
      expect(zoneForDistrict('Dhaka'), StationZone.east);
      expect(zoneForDistrict('Gazipur'), StationZone.east);
      expect(zoneForDistrict('Chattogram'), StationZone.east);
      expect(zoneForDistrict("Cox's Bazar"), StationZone.east);
      expect(zoneForDistrict('Sylhet'), StationZone.east);
      expect(zoneForDistrict('Mymensingh'), StationZone.east);
    });

    test('West Zone divisions', () {
      expect(zoneForDistrict('Rajshahi'), StationZone.west);
      expect(zoneForDistrict('Gaibandha'), StationZone.west);
      expect(zoneForDistrict('Khulna'), StationZone.west);
      expect(zoneForDistrict('Chapainababganj'), StationZone.west);
    });

    test('Tangail and Faridpur are West Zone exceptions', () {
      // Both sit in Dhaka civil division but under the West
      // Zone (news-sourced; railway-publication confirmation
      // pending — the UI labels the basis as an estimate).
      expect(zoneForDistrict('Tangail'), StationZone.west);
      expect(zoneForDistrict('Faridpur'), StationZone.west);
    });

    test('missing or unknown district stays unknown', () {
      expect(zoneForDistrict(null), StationZone.unknown);
      expect(zoneForDistrict(''), StationZone.unknown);
      expect(zoneForDistrict('Atlantis'), StationZone.unknown);
    });

    test('case and whitespace tolerant', () {
      expect(zoneForDistrict(' dhaka '), StationZone.east);
      expect(zoneForDistrict('TANGAIL'), StationZone.west);
    });
  });
}
