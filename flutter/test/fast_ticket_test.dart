import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/fast_ticket.dart';
import 'package:train_tracker_bd/services/fast_ticket_service.dart';

/// Fast Ticket (v2.16.1) logic tests: sale-window maths, input
/// validation, official search-link building and JSON round-trips.
void main() {
  group('SaleWindow', () {
    test('opens 10 days before the journey at 08:00', () {
      final window = SaleWindow.forJourney(
        DateTime(2026, 12, 24),
        now: DateTime(2026, 12, 1, 10),
      );
      expect(window.releaseAt, DateTime(2026, 12, 14, 8));
      expect(window.status, SaleStatus.notYetOpen);
    });

    test('is open on release morning and after', () {
      final atRelease = SaleWindow.forJourney(
        DateTime(2026, 12, 24),
        now: DateTime(2026, 12, 14, 8),
      );
      expect(atRelease.status, SaleStatus.open);
      final later = SaleWindow.forJourney(
        DateTime(2026, 12, 24),
        now: DateTime(2026, 12, 20, 15),
      );
      expect(later.status, SaleStatus.open);
    });

    test('is passed after the journey day', () {
      final window = SaleWindow.forJourney(
        DateTime(2026, 12, 24),
        now: DateTime(2026, 12, 26),
      );
      expect(window.status, SaleStatus.journeyPassed);
    });
  });

  group('PassengerProfile validation', () {
    test('accepts 10, 13 and 17 digit NIDs only', () {
      expect(PassengerProfile.isValidNid('1234567890'), isTrue);
      expect(PassengerProfile.isValidNid('1234567890123'), isTrue);
      expect(PassengerProfile.isValidNid('12345678901234567'), isTrue);
      expect(PassengerProfile.isValidNid('12345'), isFalse);
      expect(PassengerProfile.isValidNid(''), isFalse);
    });

    test('accepts Bangladeshi mobiles only', () {
      expect(PassengerProfile.isValidMobile('01712345678'), isTrue);
      expect(PassengerProfile.isValidMobile('01912345678'), isTrue);
      expect(PassengerProfile.isValidMobile('01212345678'), isFalse);
      expect(PassengerProfile.isValidMobile('0171234567'), isFalse);
    });

    test('masks all but the last 4 NID digits', () {
      const profile = PassengerProfile(
        id: 'x',
        nameEn: 'TEST USER',
        nid: '1234567890',
        mobile: '01712345678',
      );
      expect(profile.nidMasked, '••••••7890');
    });

    test('JSON round-trips', () {
      const profile = PassengerProfile(
        id: 'abc',
        nameEn: 'TEST USER',
        nid: '1234567890',
        mobile: '01712345678',
        dateOfBirth: '1990-05-01',
        isSelf: true,
      );
      final restored = PassengerProfile.fromJson(profile.toJson());
      expect(restored.id, 'abc');
      expect(restored.nameEn, 'TEST USER');
      expect(restored.nid, '1234567890');
      expect(restored.mobile, '01712345678');
      expect(restored.dateOfBirth, '1990-05-01');
      expect(restored.isSelf, isTrue);
    });
  });

  group('RoutePreset + official search link', () {
    const preset = RoutePreset(
      id: 'p1',
      fromStationId: 123,
      fromNameEn: 'Dhaka',
      fromNameBn: 'ঢাকা',
      toStationId: 97,
      toNameEn: 'Chatmohar',
      toNameBn: 'চাটমোহর',
      ticketClass: TicketClass.shovanChair,
      journeyDate: '2026-12-24',
    );

    test('builds the official search URL with parameters', () {
      final uri = FastTicketService.searchUri(preset, DateTime(2026, 12, 24));
      expect(uri.scheme, 'https');
      expect(uri.host, 'eticket.railway.gov.bd');
      expect(uri.path, '/booking/train/search');
      expect(uri.queryParameters['fromcity'], 'DHAKA');
      expect(uri.queryParameters['tocity'], 'CHATMOHAR');
      expect(uri.queryParameters['doj'], '24-Dec-2026');
      expect(uri.queryParameters['class'], 'S_CHAIR');
    });

    test('uses DD-Mon-YYYY and the eTicket station alias', () {
      const gaibandhaPreset = RoutePreset(
        id: 'p2',
        fromStationId: 123,
        fromNameEn: 'Dhaka',
        fromNameBn: 'ঢাকা',
        toStationId: 148,
        toNameEn: 'Gaibandha',
        toNameBn: 'গাইবান্ধা',
        ticketClass: TicketClass.shovanChair,
        journeyDate: '2026-12-10',
      );
      final uri =
          FastTicketService.searchUri(gaibandhaPreset, DateTime(2026, 12, 10));
      expect(
        uri.toString(),
        'https://eticket.railway.gov.bd/booking/train/search?'
        'fromcity=DHAKA&tocity=GAIBANDHA&doj=10-Dec-2026&class=S_CHAIR',
      );
      expect(FastTicketService.eticketStationName('Dhaka Airport'), 'AIRPORT');
    });

    test('JSON round-trips', () {
      final restored = RoutePreset.fromJson(preset.toJson());
      expect(restored.fromStationId, 123);
      expect(restored.toNameEn, 'Chatmohar');
      expect(restored.ticketClass, TicketClass.shovanChair);
      expect(restored.journeyDate, '2026-12-24');
      expect(restored.passengerCount, 1);
    });

    test('class codes match the official list', () {
      expect(TicketClass.shovanChair.code, 'S_CHAIR');
      expect(TicketClass.snigdha.code, 'SNIGDHA');
      expect(TicketClass.acSeat.code, 'AC_S');
      expect(TicketClass.acBerth.code, 'AC_B');
      expect(TicketClass.fromCode('AC_B'), TicketClass.acBerth);
      expect(TicketClass.fromCode(null), TicketClass.shovanChair);
    });
  });
}
