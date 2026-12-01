import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/live_report.dart';

void main() {
  group('LivePosition expiry', () {
    test('a report within its 10-minute window is active', () {
      final now = DateTime.utc(2026, 11, 16, 10, 5);
      final position = LivePosition(
        lat: 23.8,
        lng: 90.4,
        reportedAt: DateTime.utc(2026, 11, 16, 10, 0),
        expiresAt: DateTime.utc(2026, 11, 16, 10, 10),
      );

      expect(position.isActiveAt(now), isTrue);
      expect(LivePosition.expiredAt(position.expiresAt, now), isFalse);
    });

    test('a report past its expiry is expired', () {
      final now = DateTime.utc(2026, 11, 16, 10, 11);
      final position = LivePosition(
        lat: 23.8,
        lng: 90.4,
        reportedAt: DateTime.utc(2026, 11, 16, 10, 0),
        expiresAt: DateTime.utc(2026, 11, 16, 10, 10),
      );

      expect(position.isActiveAt(now), isFalse);
      expect(LivePosition.expiredAt(position.expiresAt, now), isTrue);
    });

    test('a report without an expiry is treated as expired', () {
      final now = DateTime.utc(2026, 11, 16, 10, 5);
      final position = LivePosition(
        lat: 23.8,
        lng: 90.4,
        reportedAt: DateTime.utc(2026, 11, 16, 10, 0),
        expiresAt: null,
      );

      expect(position.isActiveAt(now), isFalse);
      expect(LivePosition.expiredAt(null, now), isTrue);
    });

    test('SharedReport counts down to expiry', () {
      final report = SharedReport(
        id: 1,
        trainSlug: 'example-express',
        reportedAt: DateTime.utc(2026, 11, 16, 10, 0),
        expiresAt: DateTime.utc(2026, 11, 16, 10, 10),
        status: 'active',
      );

      expect(
        report.secondsRemainingAt(DateTime.utc(2026, 11, 16, 10, 5)),
        300,
      );
      expect(
        report.secondsRemainingAt(DateTime.utc(2026, 11, 16, 10, 12)),
        0,
      );
    });
  });
}
