import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/crowding.dart';
import 'package:train_tracker_bd/models/journey.dart';
import 'package:train_tracker_bd/services/chat_service.dart';
import 'package:train_tracker_bd/widgets/delay_chart.dart';

void main() {
  group('CrowdTally', () {
    final now = DateTime(2026, 12, 1, 12, 0);

    CrowdReport report(CrowdLevel level, String voter, DateTime at) {
      return CrowdReport(
        trainSlug: 'subarna-express',
        coach: 'ক',
        level: level,
        reporterDeviceId: voter,
        reportedAt: at,
      );
    }

    test('majority of fresh reports wins', () {
      final tally = CrowdTally.fromReports(
        'subarna-express',
        'ক',
        [
          report(CrowdLevel.crowded, 'a', now),
          report(CrowdLevel.crowded, 'b', now),
          report(CrowdLevel.empty, 'c', now),
        ],
        now: now,
      );
      expect(tally.totalReports, 3);
      expect(tally.majority, CrowdLevel.crowded);
    });

    test('reports older than 2 hours are excluded', () {
      final tally = CrowdTally.fromReports(
        'subarna-express',
        'ক',
        [
          report(CrowdLevel.full, 'a', now.subtract(const Duration(hours: 3))),
          report(CrowdLevel.empty, 'b', now),
        ],
        now: now,
      );
      expect(tally.totalReports, 1);
      expect(tally.majority, CrowdLevel.empty);
    });

    test('tie gives no majority', () {
      final tally = CrowdTally.fromReports(
        'subarna-express',
        'ক',
        [
          report(CrowdLevel.crowded, 'a', now),
          report(CrowdLevel.empty, 'b', now),
        ],
        now: now,
      );
      expect(tally.majority, isNull);
    });

    test('no reports: no majority', () {
      final tally = CrowdTally.empty('subarna-express', 'ক');
      expect(tally.totalReports, 0);
      expect(tally.majority, isNull);
    });
  });

  group('DelayChart.averageByWeekday', () {
    test('averages delay per weekday, null when no data', () {
      final observations = [
        DelayObservation(
          trainSlug: 'subarna-express',
          trainNumber: '701',
          stationSlug: 'dhaka',
          stationNameEn: 'Dhaka',
          delayMinutes: 30,
          // Monday 2026-11-30
          observedAt: DateTime(2026, 11, 30, 9),
        ),
        DelayObservation(
          trainSlug: 'subarna-express',
          trainNumber: '701',
          stationSlug: 'dhaka',
          stationNameEn: 'Dhaka',
          delayMinutes: 60,
          observedAt: DateTime(2026, 11, 30, 9),
        ),
        DelayObservation(
          trainSlug: 'subarna-express',
          trainNumber: '701',
          stationSlug: 'dhaka',
          stationNameEn: 'Dhaka',
          delayMinutes: 0,
          // Tuesday 2026-12-01
          observedAt: DateTime(2026, 12, 1, 9),
        ),
      ];
      final averages = DelayChart.averageByWeekday(observations);
      expect(averages[0], 45); // Monday
      expect(averages[1], 0); // Tuesday
      expect(averages[2], isNull); // Wednesday
      expect(averages[6], isNull); // Sunday
    });
  });

  group('ChatService.validateText', () {
    test('rejects empty text', () {
      expect(ChatService.validateText('   '), 'EMPTY');
    });

    test('rejects text over 500 characters', () {
      expect(ChatService.validateText('a' * 501), 'TOO_LONG');
    });

    test('rejects blocked words', () {
      expect(ChatService.validateText('this is shit'), 'BLOCKED_WORD');
    });

    test('rejects phone-number-like text', () {
      expect(
        ChatService.validateText('call me 01712345678'),
        'NO_PHONE_NUMBERS',
      );
    });

    test('accepts normal messages', () {
      expect(
        ChatService.validateText('ট্রেনটি কি সময়মতো ছাড়বে?'),
        isNull,
      );
    });
  });
}
