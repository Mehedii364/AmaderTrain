import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/announcement.dart';
import 'package:train_tracker_bd/models/station_facilities.dart';
import 'package:train_tracker_bd/services/eid_special_service.dart';

Announcement _ann({
  String id = '1',
  String body = 'Hello',
  String? kind,
  DateTime? eventDate,
  List<EidTrainInfo> trains = const [],
  bool active = true,
  DateTime? until,
}) =>
    Announcement(
      id: id,
      title: 'Notice $id',
      body: body,
      createdBy: 'admin',
      createdAt: DateTime(2026, 12, 1),
      active: active,
      kind: kind,
      eventDate: eventDate,
      eidTrains: trains,
      until: until,
    );

void main() {
  group('Announcement Eid parsing (v2.0.9 H)', () {
    test('plain announcement is not Eid and round-trips unchanged', () {
      final a = Announcement.fromJson({
        'id': '7',
        'title': 'Hi',
        'body': 'Body',
        'created_by': 'admin',
        'created_at': '2026-12-01T10:00:00.000',
        'active': true,
      });
      expect(a.isEid, isFalse);
      expect(a.eventDate, isNull);
      expect(a.eidTrains, isEmpty);
      expect(a.toJson().containsKey('kind'), isFalse);
    });

    test('PHP feed shape parses (int id, at/until, no active)', () {
      final a = Announcement.fromJson({
        'id': 42,
        'title': 'Eid',
        'body': 'EID_DATE: 2027-03-20\nTRAIN: 701 | Subarna Express | Dhaka-Chattogram | 07:00',
        'until': '2027-03-25T00:00:00.000Z',
        'at': '2027-03-01T08:00:00.000Z',
      });
      expect(a.id, '42');
      expect(a.active, isTrue);
      expect(a.isEid, isTrue);
      expect(a.eventDate, DateTime(2027, 3, 20));
      expect(a.eidTrains.single.number, '701');
      expect(a.eidTrains.single.departure, '07:00');
      expect(a.until, isNotNull);
    });

    test('JSON Eid fields win over body lines', () {
      final a = Announcement.fromJson({
        'id': '9',
        'title': 'Eid',
        'body': 'EID_DATE: 2027-03-20',
        'created_by': 'admin',
        'created_at': '2027-03-01T08:00:00.000',
        'kind': 'EID',
        'event_date': '2027-06-16',
        'eid_trains': [
          {
            'number': '702',
            'name': 'Subarna Express',
            'route': 'Chattogram-Dhaka',
            'departure': '15:30',
            'arrival': '20:50',
            'note': 'Return',
          },
        ],
      });
      expect(a.kind, 'eid');
      expect(a.eventDate, DateTime(2027, 6, 16));
      expect(a.eidTrains.single.arrival, '20:50');
    });

    test('impossible Eid dates are rejected, not rolled over', () {
      expect(parseEidDateOnly('2027-02-30'), isNull);
      expect(parseEidDateOnly('2027-13-01'), isNull);
      expect(parseEidDateOnly('20-03-2027'), isNull);
      expect(parseEidDateOnly('2027-03-20'), DateTime(2027, 3, 20));
    });

    test('displayBody strips structured lines only', () {
      final a = _ann(
        body: 'Advance tickets open soon.\nEID_DATE: 2027-03-20\n'
            'TRAIN: 701 | Subarna Express | Dhaka-Chattogram | 07:00\n'
            'Buy from official counters.',
      );
      expect(a.displayBody, 'Advance tickets open soon.\nBuy from official counters.');
      expect(a.isEid, isTrue);
    });

    test('TRAIN line needs a number or a name', () {
      expect(EidTrainInfo.parseBodyLine(' |  | Dhaka | 07:00'), isNull);
      final t = EidTrainInfo.parseBodyLine(' | Eid Special | Dhaka-Rangpur');
      expect(t!.name, 'Eid Special');
      expect(t.departure, isNull);
    });
  });

  group('EidSpecialService', () {
    test('no Eid announcement returns null (nothing invented)', () {
      const svc = EidSpecialService();
      expect(svc.fromAnnouncements([_ann()]), isNull);
      expect(svc.fromAnnouncements(const []), isNull);
    });

    test('newest dated Eid announcement wins; expired excluded', () {
      const svc = EidSpecialService();
      final now = DateTime(2027, 3, 1, 12);
      final data = svc.fromAnnouncements(
        [
          _ann(id: 'new', kind: 'eid', eventDate: DateTime(2027, 3, 20)),
          _ann(
            id: 'old',
            kind: 'eid',
            eventDate: DateTime(2026, 3, 20),
            until: DateTime(2026, 4, 1),
          ),
        ],
        now: now,
      );
      expect(data!.announcement.id, 'new');
      expect(data.countdown(now: now), const Duration(days: 18, hours: 12));
      expect(data.isEidDayOrPast(now: DateTime(2027, 3, 20)), isTrue);
    });

    test('countdown is null without an announced date', () {
      const svc = EidSpecialService();
      final data = svc.fromAnnouncements([_ann(kind: 'eid')]);
      expect(data, isNotNull);
      expect(data!.countdown(), isNull);
      expect(data.hasTrains, isFalse);
    });
  });

  group('VerifiedStationFacilities (v2.0.9 G)', () {
    test('true/false/null split into verified/unavailable/pending', () {
      final f = VerifiedStationFacilities.fromJson('cumilla', {
        'name_en': 'Cumilla',
        'facilities': {
          'waiting_room': true,
          'toilet': true,
          'parking': false,
          // missing keys must parse as null (pending)
        },
        'sources': [
          {
            'title': 'Example',
            'url': 'https://example.invalid',
            'accessed': '2026-12-03',
            'note': 'n',
          },
        ],
      });
      expect(f.verified, ['waiting_room', 'toilet']);
      expect(f.unavailable, ['parking']);
      expect(f.pending, containsAll(['ticket_counter', 'food', 'prayer_room', 'atm']));
      expect(f.hasVerifiedData, isTrue);
      expect(f.sources.single.title, 'Example');
    });

    test('non-bool facility values never become true', () {
      final f = VerifiedStationFacilities.fromJson('x', {
        'facilities': {'waiting_room': 'yes', 'toilet': 1},
        'sources': const [],
      });
      expect(f['waiting_room'], isNull);
      expect(f['toilet'], isNull);
      expect(f.hasVerifiedData, isFalse);
    });
  });
}
