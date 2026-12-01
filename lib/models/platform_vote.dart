/// Coach-stop position + platform voting (TrainJatra-style).
///
/// Passengers vote where the ক coach stops (front / middle / rear) and
/// which platform a train uses at a station. Votes are anonymous and
/// stored locally first; the server contract is in docs/live-api.md.
///
/// Nothing is ever presented as fact from fewer than [minVotesForMajority]
/// votes — below that the UI says "not enough votes yet". Platform
/// numbers come ONLY from votes; the app never invents a platform.
enum CoachPosition { front, middle, rear }

extension CoachPositionLabel on CoachPosition {
  String get key => switch (this) {
        CoachPosition.front => 'front',
        CoachPosition.middle => 'middle',
        CoachPosition.rear => 'rear',
      };

  static CoachPosition? fromKey(String? key) => switch (key) {
        'front' => CoachPosition.front,
        'middle' => CoachPosition.middle,
        'rear' => CoachPosition.rear,
        _ => null,
      };
}

/// One vote cast by one anonymous device.
class StationVote {
  const StationVote({
    required this.trainSlug,
    required this.stationSlug,
    this.coachPosition,
    this.platform,
    required this.voterId,
    required this.votedAt,
  });

  final String trainSlug;
  final String stationSlug;
  final CoachPosition? coachPosition;

  /// Free-form platform label as voted (e.g. "1", "2"). Never generated
  /// by the app itself.
  final String? platform;

  final String voterId;
  final DateTime votedAt;

  Map<String, dynamic> toJson() => {
        'train_slug': trainSlug,
        'station_slug': stationSlug,
        'coach_position': coachPosition?.key,
        'platform': platform,
        'voter_id': voterId,
        'voted_at': votedAt.toIso8601String(),
      };

  factory StationVote.fromJson(Map<String, dynamic> json) => StationVote(
        trainSlug: json['train_slug'] as String? ?? '',
        stationSlug: json['station_slug'] as String? ?? '',
        coachPosition:
            CoachPositionLabel.fromKey(json['coach_position'] as String?),
        platform: json['platform'] as String?,
        voterId: json['voter_id'] as String? ?? '',
        votedAt: DateTime.tryParse(json['voted_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// Aggregated tally for one train + station. Pure logic, unit-tested.
class VoteTally {
  const VoteTally({
    required this.trainSlug,
    required this.stationSlug,
    required this.coachCounts,
    required this.platformCounts,
    required this.totalVotes,
  });

  /// Minimum votes before a majority is shown as the answer.
  static const int minVotesForMajority = 3;

  final String trainSlug;
  final String stationSlug;
  final Map<CoachPosition, int> coachCounts;
  final Map<String, int> platformCounts;
  final int totalVotes;

  static VoteTally empty(String trainSlug, String stationSlug) => VoteTally(
        trainSlug: trainSlug,
        stationSlug: stationSlug,
        coachCounts: {
          CoachPosition.front: 0,
          CoachPosition.middle: 0,
          CoachPosition.rear: 0,
        },
        platformCounts: {},
        totalVotes: 0,
      );

  static VoteTally fromVotes(
    String trainSlug,
    String stationSlug,
    List<StationVote> votes,
  ) {
    final coach = <CoachPosition, int>{
      CoachPosition.front: 0,
      CoachPosition.middle: 0,
      CoachPosition.rear: 0,
    };
    final platforms = <String, int>{};
    for (final vote in votes) {
      if (vote.coachPosition != null) {
        coach[vote.coachPosition!] = (coach[vote.coachPosition] ?? 0) + 1;
      }
      final platform = vote.platform?.trim();
      if (platform != null && platform.isNotEmpty) {
        platforms[platform] = (platforms[platform] ?? 0) + 1;
      }
    }
    return VoteTally(
      trainSlug: trainSlug,
      stationSlug: stationSlug,
      coachCounts: coach,
      platformCounts: platforms,
      totalVotes: votes.length,
    );
  }

  bool get hasEnoughVotes => totalVotes >= minVotesForMajority;

  /// Majority coach position, or null when there are not enough votes
  /// or no clear leader.
  CoachPosition? get majorityCoach {
    if (!hasEnoughVotes) return null;
    CoachPosition? best;
    var bestCount = 0;
    var tie = false;
    for (final entry in coachCounts.entries) {
      if (entry.value > bestCount) {
        best = entry.key;
        bestCount = entry.value;
        tie = false;
      } else if (entry.value == bestCount && entry.value > 0) {
        tie = true;
      }
    }
    return tie ? null : best;
  }

  /// Majority platform label, or null when there are not enough votes
  /// or no clear leader.
  String? get majorityPlatform {
    if (!hasEnoughVotes) return null;
    String? best;
    var bestCount = 0;
    var tie = false;
    for (final entry in platformCounts.entries) {
      if (entry.value > bestCount) {
        best = entry.key;
        bestCount = entry.value;
        tie = false;
      } else if (entry.value == bestCount && entry.value > 0) {
        tie = true;
      }
    }
    return tie ? null : best;
  }
}
