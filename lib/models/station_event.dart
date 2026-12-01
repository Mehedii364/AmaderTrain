/// A passenger's report that a train arrived at / departed from a
/// station ("স্টেশনে আছি?" — I am at the station).
///
/// Same rules as coach/platform votes: anonymous (one random device
/// id), one report per device per train + station + kind, and nothing
/// is presented as fact from fewer than 3 reports. The server
/// contract for syncing is in docs/live-api.md; until a server
/// exists, tallies are computed from the reports on this device only.
enum StationEventKind { arrived, departed }

extension StationEventKindLabel on StationEventKind {
  String get key => switch (this) {
        StationEventKind.arrived => 'arrived',
        StationEventKind.departed => 'departed',
      };

  static StationEventKind? fromKey(String? key) => switch (key) {
        'arrived' => StationEventKind.arrived,
        'departed' => StationEventKind.departed,
        _ => null,
      };
}

/// One station report cast by one anonymous device.
class StationEvent {
  const StationEvent({
    required this.trainSlug,
    required this.stationSlug,
    required this.kind,
    required this.voterId,
    required this.votedAt,
  });

  final String trainSlug;
  final String stationSlug;
  final StationEventKind kind;
  final String voterId;
  final DateTime votedAt;

  Map<String, dynamic> toJson() => {
        'train_slug': trainSlug,
        'station_slug': stationSlug,
        'kind': kind.key,
        'voter_id': voterId,
        'voted_at': votedAt.toIso8601String(),
      };

  factory StationEvent.fromJson(Map<String, dynamic> json) => StationEvent(
        trainSlug: json['train_slug'] as String? ?? '',
        stationSlug: json['station_slug'] as String? ?? '',
        kind: StationEventKindLabel.fromKey(json['kind'] as String?) ??
            StationEventKind.arrived,
        voterId: json['voter_id'] as String? ?? '',
        votedAt: DateTime.tryParse(json['voted_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

/// Aggregated tally of station reports for one train + station.
/// Pure logic, unit-tested.
class StationEventTally {
  const StationEventTally({
    required this.trainSlug,
    required this.stationSlug,
    required this.arrivedCount,
    required this.departedCount,
  });

  final String trainSlug;
  final String stationSlug;
  final int arrivedCount;
  final int departedCount;

  /// Minimum reports before an event is shown as confirmed.
  /// Same threshold as coach/platform votes.
  static const int minReportsToConfirm = 3;

  int get totalReports => arrivedCount + departedCount;

  /// The confirmed event, or null when neither kind has enough
  /// reports yet. Departure wins when both are confirmed (a train
  /// that left has also arrived).
  StationEventKind? get confirmedKind {
    final arrivedConfirmed = arrivedCount >= minReportsToConfirm;
    final departedConfirmed = departedCount >= minReportsToConfirm;
    if (departedConfirmed) return StationEventKind.departed;
    if (arrivedConfirmed) return StationEventKind.arrived;
    return null;
  }
}
