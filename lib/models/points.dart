/// Points system — community rewards, never official.
///
/// Users earn points for contributing: sharing live location, reporting
/// delays/crowding, voting, rating journeys, helpful chat and Lost &
/// Found posts. Points are community data (shown on the profile and a
/// leaderboard) and are never presented as an official railway score.
/// In v1 the ledger is local; when a server exists it becomes the
/// source of truth and the local ledger syncs to the account.
enum PointType {
  shareLive,
  reportDelay,
  reportCrowd,
  vote,
  rateJourney,
  chatPost,
  lostFoundPost,
}

/// Default points per action. Admins can change these (PointsRules,
/// configured in the admin panel — see docs/live-api.md §9).
class PointsRules {
  const PointsRules({
    this.shareLive = 10,
    this.reportDelay = 5,
    this.reportCrowd = 5,
    this.vote = 2,
    this.rateJourney = 3,
    this.chatPost = 3,
    this.lostFoundPost = 5,
  });

  final int shareLive;
  final int reportDelay;
  final int reportCrowd;
  final int vote;
  final int rateJourney;
  final int chatPost;
  final int lostFoundPost;

  int pointsFor(PointType type) => switch (type) {
        PointType.shareLive => shareLive,
        PointType.reportDelay => reportDelay,
        PointType.reportCrowd => reportCrowd,
        PointType.vote => vote,
        PointType.rateJourney => rateJourney,
        PointType.chatPost => chatPost,
        PointType.lostFoundPost => lostFoundPost,
      };

  PointsRules copyWith({
    int? shareLive,
    int? reportDelay,
    int? reportCrowd,
    int? vote,
    int? rateJourney,
    int? chatPost,
    int? lostFoundPost,
  }) =>
      PointsRules(
        shareLive: shareLive ?? this.shareLive,
        reportDelay: reportDelay ?? this.reportDelay,
        reportCrowd: reportCrowd ?? this.reportCrowd,
        vote: vote ?? this.vote,
        rateJourney: rateJourney ?? this.rateJourney,
        chatPost: chatPost ?? this.chatPost,
        lostFoundPost: lostFoundPost ?? this.lostFoundPost,
      );

  Map<String, dynamic> toJson() => {
        'share_live': shareLive,
        'report_delay': reportDelay,
        'report_crowd': reportCrowd,
        'vote': vote,
        'rate_journey': rateJourney,
        'chat_post': chatPost,
        'lost_found_post': lostFoundPost,
      };

  factory PointsRules.fromJson(Map<String, dynamic> json) => PointsRules(
        shareLive: (json['share_live'] as num?)?.toInt() ?? 10,
        reportDelay: (json['report_delay'] as num?)?.toInt() ?? 5,
        reportCrowd: (json['report_crowd'] as num?)?.toInt() ?? 5,
        vote: (json['vote'] as num?)?.toInt() ?? 2,
        rateJourney: (json['rate_journey'] as num?)?.toInt() ?? 3,
        chatPost: (json['chat_post'] as num?)?.toInt() ?? 3,
        lostFoundPost: (json['lost_found_post'] as num?)?.toInt() ?? 5,
      );
}

class PointEvent {
  const PointEvent({
    required this.type,
    required this.points,
    required this.at,
    this.refId,
  });

  final PointType type;
  final int points;
  final DateTime at;

  /// Dedupe key, e.g. "vote:subarna-express:dhaka" or
  /// "share:701:2026-12-01". Same type + refId + day awards once.
  final String? refId;

  String get typeKey => switch (type) {
        PointType.shareLive => 'share_live',
        PointType.reportDelay => 'report_delay',
        PointType.reportCrowd => 'report_crowd',
        PointType.vote => 'vote',
        PointType.rateJourney => 'rate_journey',
        PointType.chatPost => 'chat_post',
        PointType.lostFoundPost => 'lost_found_post',
      };

  static PointType? typeFromKey(String key) => switch (key) {
        'share_live' => PointType.shareLive,
        'report_delay' => PointType.reportDelay,
        'report_crowd' => PointType.reportCrowd,
        'vote' => PointType.vote,
        'rate_journey' => PointType.rateJourney,
        'chat_post' => PointType.chatPost,
        'lost_found_post' => PointType.lostFoundPost,
        _ => null,
      };

  Map<String, dynamic> toJson() => {
        'type': typeKey,
        'points': points,
        'at': at.toIso8601String(),
        'ref_id': refId,
      };

  factory PointEvent.fromJson(Map<String, dynamic> json) => PointEvent(
        type: typeFromKey(json['type'] as String? ?? '') ??
            PointType.vote,
        points: (json['points'] as num?)?.toInt() ?? 0,
        at: DateTime.tryParse(json['at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        refId: json['ref_id'] as String?,
      );
}

/// One leaderboard row. In v1 only this device is listed; the server
/// leaderboard (all users) is specified in docs/live-api.md §10.
class LeaderboardEntry {
  const LeaderboardEntry({
    required this.nickname,
    required this.points,
    required this.isMe,
    this.unlimited = false,
  });

  final String nickname;
  final int points;
  final bool isMe;

  /// Admin entries display ∞ instead of a number.
  final bool unlimited;

  String get pointsLabel => unlimited ? '∞' : '$points';
}
