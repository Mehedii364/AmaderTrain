import 'package:flutter_test/flutter_test.dart';

import 'package:train_tracker_bd/models/train_rating.dart';

JourneyRating rating({
  int punctuality = 5,
  int crowding = 3,
  int cleanliness = 4,
  bool approved = true,
}) =>
    JourneyRating(
      trainSlug: 'subarna-express',
      trainNumber: '701',
      punctuality: punctuality,
      crowding: crowding,
      cleanliness: cleanliness,
      reporterDeviceId: 'device-1',
      ratedAt: DateTime(2026, 12, 1, 10),
      approved: approved,
    );

void main() {
  group('RatingSummary', () {
    test('empty list gives an empty summary with null averages', () {
      final summary = RatingSummary.fromRatings('subarna-express', []);
      expect(summary.totalRatings, 0);
      expect(summary.avgPunctuality, isNull);
      expect(summary.avgOverall, isNull);
    });

    test('averages across ratings', () {
      final summary = RatingSummary.fromRatings('subarna-express', [
        rating(punctuality: 5, crowding: 3, cleanliness: 4),
        rating(punctuality: 3, crowding: 5, cleanliness: 2),
      ]);
      expect(summary.totalRatings, 2);
      expect(summary.avgPunctuality, 4.0);
      expect(summary.avgCrowding, 4.0);
      expect(summary.avgCleanliness, 3.0);
      expect(summary.avgOverall, closeTo(3.666, 0.001));
    });

    test('moderation-rejected ratings are excluded from averages', () {
      final summary = RatingSummary.fromRatings('subarna-express', [
        rating(punctuality: 5),
        rating(punctuality: 1, approved: false),
      ]);
      expect(summary.totalRatings, 1);
      expect(summary.avgPunctuality, 5.0);
    });

    test('a single all-hidden set is empty', () {
      final summary = RatingSummary.fromRatings('subarna-express', [
        rating(approved: false),
      ]);
      expect(summary.totalRatings, 0);
      expect(summary.avgPunctuality, isNull);
    });
  });

  group('JourneyRating', () {
    test('overall is the mean of the three dimensions', () {
      expect(rating(punctuality: 5, crowding: 3, cleanliness: 4).overall, 4.0);
    });

    test('JSON round-trips', () {
      final original = rating();
      final restored = JourneyRating.fromJson(original.toJson());
      expect(restored.trainSlug, original.trainSlug);
      expect(restored.punctuality, original.punctuality);
      expect(restored.approved, isTrue);
    });
  });
}
