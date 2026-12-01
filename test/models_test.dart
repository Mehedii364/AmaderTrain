import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/live_report.dart';
import 'package:train_tracker_bd/models/station.dart';
import 'package:train_tracker_bd/models/train.dart';

void main() {
  group('Station.fromJson', () {
    test('parses all fields', () {
      final station = Station.fromJson({
        'id': 1,
        'slug': 'dhaka',
        'name_en': 'Dhaka',
        'name_bn': 'ঢাকা',
        'code': 'DA',
      });
      expect(station.id, 1);
      expect(station.slug, 'dhaka');
      expect(station.nameFor('en'), 'Dhaka');
      expect(station.nameFor('bn'), 'ঢাকা');
      expect(station.code, 'DA');
    });

    test('handles a null code', () {
      final station = Station.fromJson({
        'id': 2,
        'slug': 'x',
        'name_en': 'X',
        'name_bn': 'এক্স',
        'code': null,
      });
      expect(station.code, isNull);
    });
  });

  group('TrainSummary.fromJson', () {
    test('parses a train with no schedule and null stations', () {
      final train = TrainSummary.fromJson({
        'id': 10,
        'slug': 'example-express',
        'train_number': '701',
        'name_en': 'Example Express',
        'name_bn': 'উদাহরণ এক্সপ্রেস',
        'train_type': 'intercity',
        'origin': null,
        'destination': null,
        'off_day': null,
        'schedule_available': false,
        'schedule_updated_at': null,
        'source_name': null,
      });

      expect(train.trainNumber, '701');
      expect(train.origin, isNull);
      expect(train.destination, isNull);
      expect(train.offDay, isNull);
      expect(train.scheduleAvailable, isFalse);
      expect(train.scheduleUpdatedAt, isNull);
      expect(train.sourceName, isNull);
    });

    test('parses origin and destination stations', () {
      final train = TrainSummary.fromJson({
        'id': 11,
        'slug': 't',
        'train_number': '702',
        'name_en': 'T',
        'name_bn': 'টি',
        'train_type': null,
        'origin': {
          'id': 1,
          'slug': 'a',
          'name_en': 'A',
          'name_bn': 'এ',
          'code': null,
        },
        'destination': {
          'id': 2,
          'slug': 'b',
          'name_en': 'B',
          'name_bn': 'বি',
          'code': null,
        },
        'off_day': 'Friday',
        'schedule_available': true,
        'schedule_updated_at': '2026-11-01',
        'source_name': 'Bangladesh Railway',
      });

      expect(train.origin!.nameEn, 'A');
      expect(train.destination!.nameEn, 'B');
      expect(train.scheduleAvailable, isTrue);
    });
  });

  group('TrainDetail.fromJson', () {
    test('no schedule means empty stops and fares', () {
      final detail = TrainDetail.fromJson({
        'train': {
          'id': 10,
          'slug': 'example-express',
          'train_number': '701',
          'name_en': 'Example Express',
          'name_bn': 'উদাহরণ এক্সপ্রেস',
          'origin': null,
          'destination': null,
          'schedule_available': false,
        },
        'stops': [],
        'fares': [],
        'schedule_available': false,
      });

      expect(detail.scheduleAvailable, isFalse);
      expect(detail.stops, isEmpty);
      expect(detail.fares, isEmpty);
    });

    test('parses stops and fares when a schedule exists', () {
      final detail = TrainDetail.fromJson({
        'train': {
          'id': 10,
          'slug': 'example-express',
          'train_number': '701',
          'name_en': 'Example Express',
          'name_bn': 'উদাহরণ এক্সপ্রেস',
          'origin': null,
          'destination': null,
          'schedule_available': true,
          'schedule_updated_at': '2026-11-01',
          'source_name': 'Bangladesh Railway',
          'source_url': 'https://www.railway.gov.bd/',
        },
        'stops': [
          {
            'station': {
              'id': 1,
              'slug': 'a',
              'name_en': 'A',
              'name_bn': 'এ',
            },
            'stop_sequence': 1,
            'arrival_time': null,
            'departure_time': '08:00',
            'distance_km': 0,
            'day_offset': 0,
          },
        ],
        'fares': [
          {
            'from_station': {'name_en': 'A', 'slug': 'a'},
            'to_station': {'name_en': 'B', 'slug': 'b'},
            'travel_class': 'shovon',
            'fare_bdt': 150,
            'fare_updated_at': '2026-11-01',
          },
        ],
        'schedule_available': true,
      });

      expect(detail.scheduleAvailable, isTrue);
      expect(detail.sourceUrl, 'https://www.railway.gov.bd/');
      expect(detail.stops.length, 1);
      expect(detail.stops.first.departureTime, '08:00');
      expect(detail.stops.first.arrivalTime, isNull);
      expect(detail.fares.length, 1);
      expect(detail.fares.first.fareBdt, 150);
      expect(detail.fares.first.fromStation, 'A');
    });
  });

  group('LiveReport.fromJson', () {
    test('parses a live report and a null live position', () {
      final report = LiveReport.fromJson({
        'train': {
          'id': 10,
          'slug': 'example-express',
          'train_number': '701',
          'name_en': 'Example Express',
          'name_bn': 'উদাহরণ এক্সপ্রেস',
          'schedule_available': false,
        },
        'lat': 23.8,
        'lng': 90.4,
        'speed_kmh': 45.5,
        'reported_at': '2026-11-16T10:00:00Z',
        'expires_at': '2026-11-16T10:10:00Z',
        'is_user_reported': true,
      });

      expect(report.train.trainNumber, '701');
      expect(report.position.lat, 23.8);
      expect(report.position.speedKmh, 45.5);
      expect(report.position.isUserReported, isTrue);

      final status = TrainLiveStatus.fromJson({
        'train': {
          'id': 10,
          'slug': 'example-express',
          'train_number': '701',
          'name_en': 'Example Express',
          'name_bn': 'উদাহরণ এক্সপ্রেস',
          'schedule_available': false,
        },
        'live': null,
        'next_stop': null,
      });
      expect(status.live, isNull);
      expect(status.nextStop, isNull);
    });
  });
}
