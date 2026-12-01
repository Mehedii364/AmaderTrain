/// Journey ratings — community data, never official.
///
/// A user rates one train journey on three dimensions (1–5 stars each):
/// punctuality, crowding, cleanliness. Averages are computed from
/// user ratings only and are always labelled "user-reported".
/// One rating per device per train (rating again replaces the old one).
enum RatingDimension { punctuality, crowding, cleanliness }

extension RatingDimensionKey on RatingDimension {
  String get key => switch (this) {
        RatingDimension.punctuality => 'punctuality',
        RatingDimension.crowding => 'crowding',
        RatingDimension.cleanliness => 'cleanliness',
      };
}

class JourneyRating {
  const JourneyRating({
    required this.trainSlug,
    required this.trainNumber,
    required this.punctuality,
    required this.crowding,
    required this.cleanliness,
    this.comment,
    required this.reporterDeviceId,
    required this.ratedAt,
    this.approved = true,
  });

  final String trainSlug;
  final String trainNumber;

  /// 1–5 stars.
  final int punctuality;

  /// 1–5 stars (1 = empty, 5 = very crowded).
  final int crowding;

  /// 1–5 stars.
  final int cleanliness;

  final String? comment;
  final String reporterDeviceId;
  final DateTime ratedAt;

  /// False when hidden by moderation (admin rejected it).
  final bool approved;

  double get overall => (punctuality + crowding + cleanliness) / 3;

  JourneyRating copyWith({bool? approved}) => JourneyRating(
        trainSlug: trainSlug,
        trainNumber: trainNumber,
        punctuality: punctuality,
        crowding: crowding,
        cleanliness: cleanliness,
        comment: comment,
        reporterDeviceId: reporterDeviceId,
        ratedAt: ratedAt,
        approved: approved ?? this.approved,
      );

  Map<String, dynamic> toJson() => {
        'train_slug': trainSlug,
        'train_number': trainNumber,
        'punctuality': punctuality,
        'crowding': crowding,
        'cleanliness': cleanliness,
        'comment': comment,
        'reporter_device_id': reporterDeviceId,
        'rated_at': ratedAt.toIso8601String(),
        'approved': approved,
      };

  factory JourneyRating.fromJson(Map<String, dynamic> json) =>
      JourneyRating(
        trainSlug: json['train_slug'] as String? ?? '',
        trainNumber: json['train_number'] as String? ?? '',
        punctuality: (json['punctuality'] as num?)?.toInt() ?? 3,
        crowding: (json['crowding'] as num?)?.toInt() ?? 3,
        cleanliness: (json['cleanliness'] as num?)?.toInt() ?? 3,
        comment: json['comment'] as String?,
        reporterDeviceId: json['reporter_device_id'] as String? ?? '',
        ratedAt: DateTime.tryParse(json['rated_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        approved: json['approved'] as bool? ?? true,
      );
}

/// Aggregated averages for one train. Pure logic, unit-tested.
class RatingSummary {
  const RatingSummary({
    required this.trainSlug,
    required this.totalRatings,
    required this.avgPunctuality,
    required this.avgCrowding,
    required this.avgCleanliness,
  });

  final String trainSlug;
  final int totalRatings;
  final double? avgPunctuality;
  final double? avgCrowding;
  final double? avgCleanliness;

  double? get avgOverall {
    if (avgPunctuality == null ||
        avgCrowding == null ||
        avgCleanliness == null) {
      return null;
    }
    return (avgPunctuality! + avgCrowding! + avgCleanliness!) / 3;
  }

  static RatingSummary empty(String trainSlug) => RatingSummary(
        trainSlug: trainSlug,
        totalRatings: 0,
        avgPunctuality: null,
        avgCrowding: null,
        avgCleanliness: null,
      );

  static RatingSummary fromRatings(
    String trainSlug,
    List<JourneyRating> ratings,
  ) {
    final approved = ratings.where((r) => r.approved).toList();
    if (approved.isEmpty) return RatingSummary.empty(trainSlug);
    double sum(List<int> values) =>
        values.fold<double>(0, (a, b) => a + b);
    final n = approved.length.toDouble();
    return RatingSummary(
      trainSlug: trainSlug,
      totalRatings: approved.length,
      avgPunctuality:
          sum(approved.map((r) => r.punctuality).toList()) / n,
      avgCrowding: sum(approved.map((r) => r.crowding).toList()) / n,
      avgCleanliness:
          sum(approved.map((r) => r.cleanliness).toList()) / n,
    );
  }
}
