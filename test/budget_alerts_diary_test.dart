import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/services/diary_service.dart';
import 'package:train_tracker_bd/services/smart_alert_service.dart';
import 'package:train_tracker_bd/services/trip_budget_service.dart';

void main() {
  group('computeBudgetTotal', () {
    test('ticket and food scale with passengers, transport does not', () {
      expect(
        computeBudgetTotal(
          farePerPerson: 500,
          passengers: 2,
          foodPerPerson: 200,
          transportTotal: 150,
        ),
        1550,
      );
    });

    test('passengers clamp to at least 1, negatives clamp to 0', () {
      expect(
        computeBudgetTotal(
          farePerPerson: 300,
          passengers: 0,
          foodPerPerson: -50,
          transportTotal: -10,
        ),
        300,
      );
    });

    test('transport estimate is the range midpoint', () {
      expect(transportEstimateFromRange(100, 200), 150);
      expect(transportEstimateFromRange(null, 200), isNull);
      expect(transportEstimateFromRange(100, null), isNull);
    });

    test('TripBudget total matches the pure computation', () {
      const budget = TripBudget(
        id: 'x',
        trainSlug: 'subarna',
        trainLabel: 'Subarna (701)',
        dateIso: '2026-12-02',
        travelClass: 'Shovon Chair',
        farePerPerson: 450,
        passengers: 3,
        foodPerPerson: 250,
        transportTotal: 120,
      );
      expect(budget.ticketTotal, 1350);
      expect(budget.foodTotal, 750);
      expect(budget.total, 2220);
    });

    test('TripBudget JSON round-trips', () {
      const budget = TripBudget(
        id: 'x',
        trainSlug: 'subarna',
        trainLabel: 'Subarna (701)',
        dateIso: '2026-12-02',
        travelClass: 'Snigdha',
        farePerPerson: 800,
        passengers: 1,
        foodPerPerson: 200,
        transportTotal: 90,
        fareUpdatedAt: '2026-01-01',
      );
      final restored = TripBudget.fromJson(budget.toJson());
      expect(restored.total, budget.total);
      expect(restored.travelClass, 'Snigdha');
      expect(restored.fareUpdatedAt, '2026-01-01');
    });
  });

  group('smart alert decisions', () {
    final now = DateTime(2026, 12, 2, 10, 0);

    test('departure reminder fires inside the 30-minute window', () {
      expect(
        shouldFireDepartureReminder(
          now: now,
          departure: DateTime(2026, 12, 2, 10, 25),
          enabled: true,
          alreadyFiredToday: false,
        ),
        isTrue,
      );
      expect(
        shouldFireDepartureReminder(
          now: now,
          departure: DateTime(2026, 12, 2, 10, 30),
          enabled: true,
          alreadyFiredToday: false,
        ),
        isTrue,
      );
    });

    test('departure reminder stays quiet outside the window', () {
      expect(
        shouldFireDepartureReminder(
          now: now,
          departure: DateTime(2026, 12, 2, 10, 31),
          enabled: true,
          alreadyFiredToday: false,
        ),
        isFalse,
      );
      expect(
        shouldFireDepartureReminder(
          now: now,
          departure: DateTime(2026, 12, 2, 9, 59),
          enabled: true,
          alreadyFiredToday: false,
        ),
        isFalse,
      );
    });

    test('disabled or already-fired alerts never fire', () {
      expect(
        shouldFireDepartureReminder(
          now: now,
          departure: DateTime(2026, 12, 2, 10, 10),
          enabled: false,
          alreadyFiredToday: false,
        ),
        isFalse,
      );
      expect(
        shouldFireDepartureReminder(
          now: now,
          departure: DateTime(2026, 12, 2, 10, 10),
          enabled: true,
          alreadyFiredToday: true,
        ),
        isFalse,
      );
    });

    test('delay alert fires at 15+ minutes only', () {
      expect(
        shouldFireDelayAlert(
          delayMinutes: 15,
          enabled: true,
          alreadyFiredToday: false,
        ),
        isTrue,
      );
      expect(
        shouldFireDelayAlert(
          delayMinutes: 14,
          enabled: true,
          alreadyFiredToday: false,
        ),
        isFalse,
      );
      expect(
        shouldFireDelayAlert(
          delayMinutes: null,
          enabled: true,
          alreadyFiredToday: false,
        ),
        isFalse,
      );
    });

    test('dedupe keys differ by train, kind and day', () {
      final a = smartAlertKey('x', SmartAlertKind.delay, now);
      final b = smartAlertKey('x', SmartAlertKind.departureSoon, now);
      final c = smartAlertKey(
        'x',
        SmartAlertKind.delay,
        now.add(const Duration(days: 1)),
      );
      expect(a, isNot(b));
      expect(a, isNot(c));
    });
  });

  group('diary validation', () {
    test('valid entries pass', () {
      expect(
        isValidDiaryEntry(
          trainLabel: 'Subarna Express (701)',
          dateIso: '2026-12-02',
          fromLabel: 'Dhaka',
          toLabel: 'Chattogram',
        ),
        isTrue,
      );
    });

    test('missing fields or bad dates fail', () {
      expect(
        isValidDiaryEntry(
          trainLabel: ' ',
          dateIso: '2026-12-02',
          fromLabel: 'Dhaka',
          toLabel: 'Chattogram',
        ),
        isFalse,
      );
      expect(
        isValidDiaryEntry(
          trainLabel: 'Subarna',
          dateIso: 'not-a-date',
          fromLabel: 'Dhaka',
          toLabel: 'Chattogram',
        ),
        isFalse,
      );
      expect(
        isValidDiaryEntry(
          trainLabel: 'Subarna',
          dateIso: '2026-12-02',
          fromLabel: '',
          toLabel: 'Chattogram',
        ),
        isFalse,
      );
    });

    test('DiaryEntry JSON round-trips', () {
      final entry = DiaryEntry(
        id: 'd1',
        trainSlug: 'subarna',
        trainLabel: 'Subarna (701)',
        dateIso: '2026-12-02',
        fromLabel: 'Dhaka',
        toLabel: 'Chattogram',
        notes: 'Great trip',
        createdAt: DateTime(2026, 12, 2, 12),
      );
      final restored = DiaryEntry.fromJson(entry.toJson());
      expect(restored.trainLabel, entry.trainLabel);
      expect(restored.notes, 'Great trip');
      expect(restored.trainSlug, 'subarna');
    });
  });
}
