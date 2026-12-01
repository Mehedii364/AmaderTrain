import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/models/platform_vote.dart';

StationVote _vote(CoachPosition? coach, String? platform, String voter) {
  return StationVote(
    trainSlug: 'subarna-express',
    stationSlug: 'dhaka',
    coachPosition: coach,
    platform: platform,
    voterId: voter,
    votedAt: DateTime(2026, 12, 1, 12),
  );
}

void main() {
  group('VoteTally', () {
    test('fewer than 3 votes: no majority shown', () {
      final tally = VoteTally.fromVotes(
        'subarna-express',
        'dhaka',
        [_vote(CoachPosition.front, '1', 'a'), _vote(CoachPosition.front, '1', 'b')],
      );
      expect(tally.hasEnoughVotes, isFalse);
      expect(tally.majorityCoach, isNull);
      expect(tally.majorityPlatform, isNull);
    });

    test('majority coach and platform with 3+ votes', () {
      final tally = VoteTally.fromVotes(
        'subarna-express',
        'dhaka',
        [
          _vote(CoachPosition.front, '1', 'a'),
          _vote(CoachPosition.front, '1', 'b'),
          _vote(CoachPosition.middle, '2', 'c'),
        ],
      );
      expect(tally.hasEnoughVotes, isTrue);
      expect(tally.majorityCoach, CoachPosition.front);
      expect(tally.majorityPlatform, '1');
    });

    test('tie: no majority', () {
      final tally = VoteTally.fromVotes(
        'subarna-express',
        'dhaka',
        [
          _vote(CoachPosition.front, null, 'a'),
          _vote(CoachPosition.front, null, 'b'),
          _vote(CoachPosition.rear, null, 'c'),
          _vote(CoachPosition.rear, null, 'd'),
        ],
      );
      expect(tally.majorityCoach, isNull);
    });

    test('empty tally has no majority', () {
      final tally = VoteTally.empty('subarna-express', 'dhaka');
      expect(tally.totalVotes, 0);
      expect(tally.majorityCoach, isNull);
      expect(tally.majorityPlatform, isNull);
    });
  });
}
