/// Crowding reports — user-reported, per coach.
///
/// A passenger reports how crowded their coach is. Levels are subjective
/// ("খালি / মোটামুটি / ভিড় / ঠাসাঠাসি") and the tally is a majority of
/// recent reports (last 2 hours), labelled "যাত্রীর রিপোর্ট — অনুমান".
/// Never presented as official or measured data.
///
/// Coaches use Bangladesh Railway coach letters: ক খ গ ঘ ঙ চ ছ জ.
/// A report may also target the whole train ("পুরো ট্রেন").

import 'coach_formation.dart';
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

  /// l10n key for this level's label (shared by the crowding card
  /// and the photo-report card so both always agree).
  String get labelKey => switch (this) {
        CrowdLevel.empty => 'crowd_empty',
        CrowdLevel.moderate => 'crowd_moderate',
        CrowdLevel.crowded => 'crowd_crowded',
        CrowdLevel.full => 'crowd_full',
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

/// Coach crowd hint — "বগির ভিড়ের ধারণা".
///
/// Aggregates fresh per-coach reports into formation zones
/// (front/middle/rear) and hints which zone is usually less crowded.
/// Computed ONLY from real reports: with fewer than [minReports]
/// fresh per-coach reports (or data in fewer than two zones) the
/// result is "insufficient" and the UI says "পর্যাপ্ত রিপোর্ট নেই" —
/// crowd levels are never fabricated. Pure and unit-tested.
class CrowdZoneHint {
  const CrowdZoneHint({
    required this.sufficient,
    required this.reportCount,
    this.leastCrowdedZone,
    this.zoneAverages = const {},
  });

  final bool sufficient;
  final int reportCount;

  /// Zone with the lowest average crowding rank, when sufficient.
  final CoachZone? leastCrowdedZone;

  /// Average rank (0 empty … 3 full) per zone with data.
  final Map<CoachZone, double> zoneAverages;

  /// l10n key for the hint line.
  String get hintKey {
    if (!sufficient || leastCrowdedZone == null) {
      return 'crowd_hint_insufficient';
    }
    return switch (leastCrowdedZone!) {
      CoachZone.front => 'crowd_hint_front',
      CoachZone.middle => 'crowd_hint_middle',
      CoachZone.rear => 'crowd_hint_rear',
    };
  }
}

CrowdZoneHint aggregateCrowdByZone({
  required List<CrowdReport> reports,
  required List<CoachUnit> formation,
  DateTime? now,
  int minReports = 3,
}) {
  final at = now ?? DateTime.now();
  final sums = <CoachZone, double>{};
  final counts = <CoachZone, int>{};
  var total = 0;
  for (final report in reports) {
    if (!report.isFreshAt(at)) continue;
    if (report.coach == 'all') continue; // whole-train: no zone
    final index = coachIndexForLetter(formation, report.coach);
    if (index < 0) continue;
    final zone = coachZone(index, formation.length);
    sums[zone] = (sums[zone] ?? 0) + report.level.rank;
    counts[zone] = (counts[zone] ?? 0) + 1;
    total++;
  }
  final averages = <CoachZone, double>{
    for (final zone in sums.keys) zone: sums[zone]! / counts[zone]!,
  };
  if (total < minReports || averages.length < 2) {
    return CrowdZoneHint(
      sufficient: false,
      reportCount: total,
      zoneAverages: averages,
    );
  }
  CoachZone? best;
  var bestAvg = double.infinity;
  for (final entry in averages.entries) {
    if (entry.value < bestAvg) {
      bestAvg = entry.value;
      best = entry.key;
    }
  }
  return CrowdZoneHint(
    sufficient: true,
    reportCount: total,
    leastCrowdedZone: best,
    zoneAverages: averages,
  );
}
