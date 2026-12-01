/// Crowding reports — user-reported, per coach.
///
/// A passenger reports how crowded their coach is. Levels are subjective
/// ("খালি / মোটামুটি / ভিড় / ঠাসাঠাসি") and the tally is a majority of
/// recent reports (last 2 hours), labelled "যাত্রীর রিপোর্ট — অনুমান".
/// Never presented as official or measured data.
///
/// Coaches use Bangladesh Railway coach letters: ক খ গ ঘ ঙ চ ছ জ.
/// A report may also target the whole train ("পুরো ট্রেন").
enum CrowdLevel { empty, moderate, crowded, full }

extension CrowdLevelKey on CrowdLevel {
  String get key => switch (this) {
        CrowdLevel.empty => 'empty',
        CrowdLevel.moderate => 'moderate',
        CrowdLevel.crowded => 'crowded',
        CrowdLevel.full => 'full',
      };

  int get rank => switch (this) {
        CrowdLevel.empty => 0,
        CrowdLevel.moderate => 1,
        CrowdLevel.crowded => 2,
        CrowdLevel.full => 3,
      };

  static CrowdLevel? fromKey(String? key) => switch (key) {
        'empty' => CrowdLevel.empty,
        'moderate' => CrowdLevel.moderate,
        'crowded' => CrowdLevel.crowded,
        'full' => CrowdLevel.full,
        _ => null,
      };
}

class CrowdReport {
  const CrowdReport({
    required this.trainSlug,
    required this.coach,
    required this.level,
    required this.reporterDeviceId,
    required this.reportedAt,
  });

  final String trainSlug;

  /// Coach letter (ক/খ/গ/ঘ/ঙ/চ/ছ/জ) or 'all' for the whole train.
  final String coach;

  final CrowdLevel level;
  final String reporterDeviceId;
  final DateTime reportedAt;

  bool isFreshAt(DateTime now) =>
      now.difference(reportedAt) <= const Duration(hours: 2);

  Map<String, dynamic> toJson() => {
        'train_slug': trainSlug,
        'coach': coach,
        'level': level.key,
        'reporter_device_id': reporterDeviceId,
        'reported_at': reportedAt.toIso8601String(),
      };

  factory CrowdReport.fromJson(Map<String, dynamic> json) => CrowdReport(
        trainSlug: json['train_slug'] as String? ?? '',
        coach: json['coach'] as String? ?? 'all',
        level: CrowdLevelKey.fromKey(json['level'] as String?) ??
            CrowdLevel.moderate,
        reporterDeviceId: json['reporter_device_id'] as String? ?? '',
        reportedAt:
            DateTime.tryParse(json['reported_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// Majority crowding level for one train + coach, from fresh reports.
/// Pure logic, unit-tested.
class CrowdTally {
  const CrowdTally({
    required this.trainSlug,
    required this.coach,
    required this.counts,
    required this.totalReports,
  });

  final String trainSlug;
  final String coach;
  final Map<CrowdLevel, int> counts;
  final int totalReports;

  static CrowdTally empty(String trainSlug, String coach) => CrowdTally(
        trainSlug: trainSlug,
        coach: coach,
        counts: {
          CrowdLevel.empty: 0,
          CrowdLevel.moderate: 0,
          CrowdLevel.crowded: 0,
          CrowdLevel.full: 0,
        },
        totalReports: 0,
      );

  static CrowdTally fromReports(
    String trainSlug,
    String coach,
    List<CrowdReport> reports, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final counts = <CrowdLevel, int>{
      CrowdLevel.empty: 0,
      CrowdLevel.moderate: 0,
      CrowdLevel.crowded: 0,
      CrowdLevel.full: 0,
    };
    var total = 0;
    for (final report in reports) {
      if (!report.isFreshAt(at)) continue;
      counts[report.level] = (counts[report.level] ?? 0) + 1;
      total++;
    }
    return CrowdTally(
      trainSlug: trainSlug,
      coach: coach,
      counts: counts,
      totalReports: total,
    );
  }

  /// Majority level, or null when there are no fresh reports or a tie.
  CrowdLevel? get majority {
    if (totalReports == 0) return null;
    CrowdLevel? best;
    var bestCount = 0;
    var tie = false;
    for (final entry in counts.entries) {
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
