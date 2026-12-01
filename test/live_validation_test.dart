import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/live_report.dart';
import 'package:train_tracker_bd/services/live_validation.dart';

void main() {
  final now = DateTime(2026, 12, 1, 12, 0);

  group('LiveValidation.validateReport', () {
    test('accepts a plausible fresh report inside Bangladesh', () {
      expect(
        LiveValidation.validateReport(
          lat: 23.81,
          lng: 90.41,
          speedKmh: 60,
          reportedAt: now.subtract(const Duration(minutes: 2)),
          now: now,
          trainExists: true,
          trainRunsToday: true,
        ),
        isNull,
      );
    });

    test('rejects unknown trains', () {
      expect(
        LiveValidation.validateReport(
          lat: 23.81,
          lng: 90.41,
          reportedAt: now,
          now: now,
          trainExists: false,
          trainRunsToday: false,
        ),
        'UNKNOWN_TRAIN',
      );
    });

    test('rejects trains not running today', () {
      expect(
        LiveValidation.validateReport(
          lat: 23.81,
          lng: 90.41,
          reportedAt: now,
          now: now,
          trainExists: true,
          trainRunsToday: false,
        ),
        'TRAIN_NOT_RUNNING_TODAY',
      );
    });

    test('rejects locations outside Bangladesh', () {
      expect(
        LiveValidation.validateReport(
          lat: 28.6,
          lng: 77.2, // Delhi
          reportedAt: now,
          now: now,
          trainExists: true,
          trainRunsToday: true,
        ),
        'OUT_OF_RANGE',
      );
    });

    test('rejects implausible speeds', () {
      expect(
        LiveValidation.validateReport(
          lat: 23.81,
          lng: 90.41,
          speedKmh: 250,
          reportedAt: now,
          now: now,
          trainExists: true,
          trainRunsToday: true,
        ),
        'IMPLAUSIBLE_SPEED',
      );
    });

    test('rejects stale reports older than 10 minutes', () {
      expect(
        LiveValidation.validateReport(
          lat: 23.81,
          lng: 90.41,
          reportedAt: now.subtract(const Duration(minutes: 11)),
          now: now,
          trainExists: true,
          trainRunsToday: true,
        ),
        'STALE_REPORT',
      );
    });
  });

  group('LiveValidation.reportsAgree', () {
    LivePosition report(double lat, double lng, DateTime at) => LivePosition(
          lat: lat,
          lng: lng,
          reportedAt: at,
          expiresAt: at.add(const Duration(minutes: 10)),
          isUserReported: true,
        );

    test('two close reports agree', () {
      final a = report(23.81, 90.41, now);
      final b = report(23.815, 90.415, now.add(const Duration(minutes: 2)));
      expect(LiveValidation.reportsAgree(a, b), isTrue);
    });

    test('two far-apart reports do not agree', () {
      final a = report(23.81, 90.41, now);
      final b = report(22.36, 91.78, now); // Chattogram
      expect(LiveValidation.reportsAgree(a, b), isFalse);
    });
  });
}
