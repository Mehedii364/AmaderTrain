/// Station alerts (TrainJatra-style).
///
/// Four alarm types:
/// 1. Distance — 10 km / 5 km before arrival, or a custom distance.
/// 2. Arrival — when the train reaches the station.
/// 3. Departure — when the train leaves the station.
/// 4. Pre-departure reminder — some minutes before the train departs
///    the chosen station (i.e. before the journey starts).
///
/// Distance triggers need verified station coordinates — stations
/// without them (122 of 527 in the 2026-12-03 dataset) cannot use
/// distance alerts; those are created only when the station actually
/// has coordinates, otherwise the UI explains that the option is
/// unavailable ("যাচাই বাকি") instead of guessing.
///
/// All four types are evaluated in-app (see AlertService): the app checks
/// due alerts while it is open (journey screen / live map refresh).
/// True background alarms need a notifications plugin and are a later
/// step — see docs/live-api.md.
enum AlertTrigger { onArrival, onDeparture, distanceBefore, preDeparture }

extension AlertTriggerLabel on AlertTrigger {
  String get key => switch (this) {
        AlertTrigger.onArrival => 'arrival',
        AlertTrigger.onDeparture => 'departure',
        AlertTrigger.distanceBefore => 'distance',
        AlertTrigger.preDeparture => 'pre_departure',
      };

  static AlertTrigger fromKey(String key) => switch (key) {
        'departure' => AlertTrigger.onDeparture,
        'distance' => AlertTrigger.distanceBefore,
        'pre_departure' => AlertTrigger.preDeparture,
        _ => AlertTrigger.onArrival,
      };
}

class StationAlert {
  const StationAlert({
    required this.id,
    required this.trainSlug,
    required this.trainNumber,
    required this.trainNameEn,
    this.trainNameBn,
    required this.stationSlug,
    required this.stationNameEn,
    this.stationNameBn,
    required this.trigger,
    this.distanceKm,
    this.minutesBefore,
    required this.createdAt,
    this.enabled = true,
    this.firedAt,
  });

  final String id;
  final String trainSlug;
  final String trainNumber;
  final String trainNameEn;
  final String? trainNameBn;
  final String stationSlug;
  final String stationNameEn;
  final String? stationNameBn;
  final AlertTrigger trigger;

  /// Only used when [trigger] == distanceBefore.
  final double? distanceKm;

  /// Only used when [trigger] == preDeparture: how many minutes before
  /// the train's scheduled departure from [stationSlug] the reminder
  /// should fire.
  final int? minutesBefore;

  final DateTime createdAt;
  final bool enabled;

  /// Set once the alert has fired, so it never fires twice.
  final DateTime? firedAt;

  bool get hasFired => firedAt != null;

  String stationNameFor(String language) =>
      language == 'bn' && (stationNameBn?.isNotEmpty ?? false)
          ? stationNameBn!
          : stationNameEn;

  String trainNameFor(String language) =>
      language == 'bn' && (trainNameBn?.isNotEmpty ?? false)
          ? trainNameBn!
          : trainNameEn;

  StationAlert copyWith({bool? enabled, DateTime? firedAt}) => StationAlert(
        id: id,
        trainSlug: trainSlug,
        trainNumber: trainNumber,
        trainNameEn: trainNameEn,
        trainNameBn: trainNameBn,
        stationSlug: stationSlug,
        stationNameEn: stationNameEn,
        stationNameBn: stationNameBn,
        trigger: trigger,
        distanceKm: distanceKm,
        minutesBefore: minutesBefore,
        createdAt: createdAt,
        enabled: enabled ?? this.enabled,
        firedAt: firedAt ?? this.firedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'train_slug': trainSlug,
        'train_number': trainNumber,
        'train_name_en': trainNameEn,
        'train_name_bn': trainNameBn,
        'station_slug': stationSlug,
        'station_name_en': stationNameEn,
        'station_name_bn': stationNameBn,
        'trigger': trigger.key,
        'distance_km': distanceKm,
        'minutes_before': minutesBefore,
        'created_at': createdAt.toIso8601String(),
        'enabled': enabled,
        'fired_at': firedAt?.toIso8601String(),
      };

  factory StationAlert.fromJson(Map<String, dynamic> json) => StationAlert(
        id: json['id'] as String? ?? '',
        trainSlug: json['train_slug'] as String? ?? '',
        trainNumber: json['train_number'] as String? ?? '',
        trainNameEn: json['train_name_en'] as String? ?? '',
        trainNameBn: json['train_name_bn'] as String?,
        stationSlug: json['station_slug'] as String? ?? '',
        stationNameEn: json['station_name_en'] as String? ?? '',
        stationNameBn: json['station_name_bn'] as String?,
        trigger:
            AlertTriggerLabel.fromKey(json['trigger'] as String? ?? 'arrival'),
        distanceKm: (json['distance_km'] as num?)?.toDouble(),
        minutesBefore: (json['minutes_before'] as num?)?.toInt(),
        createdAt:
            DateTime.tryParse(json['created_at'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
        enabled: json['enabled'] as bool? ?? true,
        firedAt: json['fired_at'] == null
            ? null
            : DateTime.tryParse(json['fired_at'] as String),
      );
}

/// One fired alert, shown in the alerts inbox.
class AlertEvent {
  const AlertEvent({
    required this.id,
    required this.alertId,
    required this.trainSlug,
    required this.trainNumber,
    required this.stationSlug,
    required this.stationNameEn,
    this.stationNameBn,
    required this.trigger,
    this.distanceKm,
    this.minutesBefore,
    required this.firedAt,
    this.read = false,
  });

  final String id;
  final String alertId;
  final String trainSlug;
  final String trainNumber;
  final String stationSlug;
  final String stationNameEn;
  final String? stationNameBn;
  final AlertTrigger trigger;
  final double? distanceKm;

  /// Only for pre-departure events: the reminder lead time in minutes.
  final int? minutesBefore;
  final DateTime firedAt;
  final bool read;

  String stationNameFor(String language) =>
      language == 'bn' && (stationNameBn?.isNotEmpty ?? false)
          ? stationNameBn!
          : stationNameEn;

  AlertEvent copyWith({bool? read}) => AlertEvent(
        id: id,
        alertId: alertId,
        trainSlug: trainSlug,
        trainNumber: trainNumber,
        stationSlug: stationSlug,
        stationNameEn: stationNameEn,
        stationNameBn: stationNameBn,
        trigger: trigger,
        distanceKm: distanceKm,
        minutesBefore: minutesBefore,
        firedAt: firedAt,
        read: read ?? this.read,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'alert_id': alertId,
        'train_slug': trainSlug,
        'train_number': trainNumber,
        'station_slug': stationSlug,
        'station_name_en': stationNameEn,
        'station_name_bn': stationNameBn,
        'trigger': trigger.key,
        'distance_km': distanceKm,
        'minutes_before': minutesBefore,
        'fired_at': firedAt.toIso8601String(),
        'read': read,
      };

  factory AlertEvent.fromJson(Map<String, dynamic> json) => AlertEvent(
        id: json['id'] as String? ?? '',
        alertId: json['alert_id'] as String? ?? '',
        trainSlug: json['train_slug'] as String? ?? '',
        trainNumber: json['train_number'] as String? ?? '',
        stationSlug: json['station_slug'] as String? ?? '',
        stationNameEn: json['station_name_en'] as String? ?? '',
        stationNameBn: json['station_name_bn'] as String?,
        trigger:
            AlertTriggerLabel.fromKey(json['trigger'] as String? ?? 'arrival'),
        distanceKm: (json['distance_km'] as num?)?.toDouble(),
        minutesBefore: (json['minutes_before'] as num?)?.toInt(),
        firedAt: DateTime.tryParse(json['fired_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        read: json['read'] as bool? ?? false,
      );
}
