import 'station.dart';

/// Summary of a train, as returned by GET /api/v1/trains.
class TrainSummary {
  const TrainSummary({
    required this.id,
    required this.slug,
    required this.trainNumber,
    required this.nameEn,
    required this.nameBn,
    this.trainType,
    this.origin,
    this.destination,
    this.offDay,
    required this.scheduleAvailable,
    this.scheduleUpdatedAt,
    this.sourceName,
  });

  final int id;
  final String slug;
  final String trainNumber;
  final String nameEn;
  final String nameBn;
  final String? trainType;
  final Station? origin;
  final Station? destination;
  final String? offDay;
  final bool scheduleAvailable;
  final String? scheduleUpdatedAt;
  final String? sourceName;

  factory TrainSummary.fromJson(Map<String, dynamic> json) => TrainSummary(
        id: (json['id'] as num?)?.toInt() ?? 0,
        slug: json['slug'] as String? ?? '',
        trainNumber: json['train_number'] as String? ?? '',
        nameEn: json['name_en'] as String? ?? '',
        nameBn: json['name_bn'] as String? ?? '',
        trainType: json['train_type'] as String?,
        origin: json['origin'] is Map<String, dynamic>
            ? Station.fromJson(json['origin'] as Map<String, dynamic>)
            : null,
        destination: json['destination'] is Map<String, dynamic>
            ? Station.fromJson(json['destination'] as Map<String, dynamic>)
            : null,
        offDay: json['off_day'] as String?,
        scheduleAvailable: json['schedule_available'] as bool? ?? false,
        scheduleUpdatedAt: json['schedule_updated_at'] as String?,
        sourceName: json['source_name'] as String?,
      );

  String nameFor(String language) =>
      language == 'bn' && nameBn.isNotEmpty ? nameBn : nameEn;
}

/// One stop of a train's timetable.
class TrainStop {
  const TrainStop({
    required this.station,
    required this.stopSequence,
    this.arrivalTime,
    this.departureTime,
    this.distanceKm,
    this.dayOffset = 0,
  });

  final Station station;
  final int stopSequence;
  final String? arrivalTime;
  final String? departureTime;
  final double? distanceKm;
  final int dayOffset;

  factory TrainStop.fromJson(Map<String, dynamic> json) => TrainStop(
        station: Station.fromJson(
            (json['station'] as Map<String, dynamic>?) ?? <String, dynamic>{}),
        stopSequence: (json['stop_sequence'] as num?)?.toInt() ?? 0,
        arrivalTime: json['arrival_time'] as String?,
        departureTime: json['departure_time'] as String?,
        distanceKm: (json['distance_km'] as num?)?.toDouble(),
        dayOffset: (json['day_offset'] as num?)?.toInt() ?? 0,
      );
}

/// A fare for one train, one route leg, one travel class.
class Fare {
  const Fare({
    this.fromStation,
    this.toStation,
    this.fromStationBn,
    this.toStationBn,
    required this.travelClass,
    required this.fareBdt,
    this.fareUpdatedAt,
    this.source,
    this.fareDistanceKm,
  });

  /// Display label for the origin station (name if the API sent an object,
  /// slug otherwise, null if absent).
  final String? fromStation;

  /// Display label for the destination station.
  final String? toStation;

  /// Bangla display labels, when known.
  final String? fromStationBn;
  final String? toStationBn;

  String? fromStationFor(String language) =>
      language == 'bn' && (fromStationBn?.isNotEmpty ?? false)
          ? fromStationBn
          : fromStation;

  String? toStationFor(String language) =>
      language == 'bn' && (toStationBn?.isNotEmpty ?? false)
          ? toStationBn
          : toStation;
  final String travelClass;
  final double fareBdt;
  final String? fareUpdatedAt;

  /// Fare provenance: 'published_chart' (copied from an official BR fare
  /// table) or 'computed_official_rate' (official per-km formula applied to
  /// the official fare distance). Null for legacy data without provenance.
  final String? source;

  /// Official fare distance (km) the fare is based on, when known.
  final double? fareDistanceKm;

  bool get isComputed => source == 'computed_official_rate';

  static String? _stationLabel(dynamic value) {
    if (value == null) return null;
    if (value is Map<String, dynamic>) {
      final name = value['name_en'] as String?;
      if (name != null && name.isNotEmpty) return name;
      return value['slug'] as String?;
    }
    return value.toString();
  }

  static String? _stationLabelBn(dynamic value) {
    if (value is Map<String, dynamic>) {
      final name = value['name_bn'] as String?;
      if (name != null && name.isNotEmpty) return name;
    }
    return null;
  }

  factory Fare.fromJson(Map<String, dynamic> json) => Fare(
        fromStation: _stationLabel(json['from_station']),
        toStation: _stationLabel(json['to_station']),
        fromStationBn: _stationLabelBn(json['from_station']),
        toStationBn: _stationLabelBn(json['to_station']),
        travelClass: json['travel_class'] as String? ?? '',
        fareBdt: (json['fare_bdt'] as num?)?.toDouble() ?? 0,
        fareUpdatedAt: json['fare_updated_at'] as String?,
        source: json['source'] as String? ??
            switch ((json['source_code'] as num?)?.toInt()) {
              0 => 'published_chart',
              1 => 'computed_official_rate',
              _ => null,
            },
        fareDistanceKm: (json['fare_distance_km'] as num?)?.toDouble(),
      );
}

/// Full train detail from GET /api/v1/trains/{slug}.
///
/// When [scheduleAvailable] is false, [stops] and [fares] are empty and the
/// UI must show "Schedule not available yet" and no times or fares.
class TrainDetail {
  const TrainDetail({
    required this.train,
    this.sourceUrl,
    required this.stops,
    required this.fares,
    required this.scheduleAvailable,
  });

  final TrainSummary train;
  final String? sourceUrl;
  final List<TrainStop> stops;
  final List<Fare> fares;
  final bool scheduleAvailable;

  factory TrainDetail.fromJson(Map<String, dynamic> json) {
    final trainJson = json['train'] is Map<String, dynamic>
        ? json['train'] as Map<String, dynamic>
        : <String, dynamic>{};
    final train = TrainSummary.fromJson(trainJson);
    final scheduleAvailable =
        (json['schedule_available'] as bool?) ?? train.scheduleAvailable;
    return TrainDetail(
      train: train,
      sourceUrl: trainJson['source_url'] as String?,
      stops: (json['stops'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(TrainStop.fromJson)
          .toList(),
      fares: (json['fares'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(Fare.fromJson)
          .toList(),
      scheduleAvailable: scheduleAvailable,
    );
  }
}

/// One entry on a station board.
class BoardEntry {
  const BoardEntry({
    required this.train,
    this.arrivalTime,
    this.departureTime,
    this.platform,
    required this.status,
  });

  final TrainSummary train;
  final String? arrivalTime;
  final String? departureTime;

  /// Platform is null unless the official source gives it. The UI shows
  /// "Platform unknown" — never a guessed number.
  final String? platform;
  final String status;

  factory BoardEntry.fromJson(Map<String, dynamic> json) => BoardEntry(
        train: TrainSummary.fromJson(
            (json['train'] as Map<String, dynamic>?) ?? <String, dynamic>{}),
        arrivalTime: json['arrival_time'] as String?,
        departureTime: json['departure_time'] as String?,
        platform: json['platform'] as String?,
        status: json['status'] as String? ?? 'scheduled',
      );
}

/// Station board from GET /api/v1/stations/{slug}/board.
class StationBoard {
  const StationBoard({
    required this.station,
    this.generatedAt,
    required this.trainsDue,
    this.note,
  });

  final Station station;
  final String? generatedAt;
  final List<BoardEntry> trainsDue;
  final String? note;

  factory StationBoard.fromJson(Map<String, dynamic> json) => StationBoard(
        station: Station.fromJson(
            (json['station'] as Map<String, dynamic>?) ?? <String, dynamic>{}),
        generatedAt: json['generated_at'] as String?,
        trainsDue: (json['trains_due'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(BoardEntry.fromJson)
            .toList(),
        note: json['note'] as String?,
      );
}
