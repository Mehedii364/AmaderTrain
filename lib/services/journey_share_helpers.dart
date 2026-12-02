import 'package:intl/intl.dart';

import '../l10n/app_strings.dart';
import '../models/journey.dart';
import '../models/station.dart';
import '../models/train.dart';

/// Pure helpers shared by the journey share card (feature A) and the
/// offline timetable PDF (feature C). No Flutter imports — unit-tested
/// in test/journey_share_helpers_test.dart.
///
/// Data-integrity rules enforced here:
/// - A missing stop time stays missing (callers show
///   `stop_time_unverified`); it is never replaced by a guess.
/// - A fare is only offered for the exact from→to leg it belongs to.
/// - Fare provenance maps to the existing published/computed labels;
///   unknown provenance is labelled unverified, never upgraded.

/// Everything the share card needs, resolved from a [TrainDetail] and
/// the user's chosen from/to stops. Times are the raw timetable
/// strings of the chosen stops (null = not verified yet).
class JourneyShareData {
  const JourneyShareData({
    required this.trainNumber,
    required this.trainNameEn,
    required this.trainNameBn,
    required this.fromStation,
    required this.toStation,
    required this.journeyDate,
    this.departureTime,
    this.arrivalTime,
    this.arrivalDayOffset = 0,
    this.fare,
  });

  final String trainNumber;
  final String trainNameEn;
  final String trainNameBn;
  final Station fromStation;
  final Station toStation;

  /// Date only (time stripped).
  final DateTime journeyDate;

  /// Raw "HH:mm:ss" departure at [fromStation], or null when the
  /// timetable has no verified time for that stop.
  final String? departureTime;

  /// Raw "HH:mm:ss" arrival at [toStation], or null when unverified.
  final String? arrivalTime;

  /// Whole days after the departure day on which the train arrives
  /// (0 = same day). Derived from the stops' day offsets.
  final int arrivalDayOffset;

  /// The fare the user picked for the card, or null to show no fare.
  final Fare? fare;

  factory JourneyShareData.fromStops({
    required TrainDetail detail,
    required TrainStop fromStop,
    required TrainStop toStop,
    required DateTime journeyDate,
    Fare? fare,
  }) {
    final offset = toStop.dayOffset - fromStop.dayOffset;
    return JourneyShareData(
      trainNumber: detail.train.trainNumber,
      trainNameEn: detail.train.nameEn,
      trainNameBn: detail.train.nameBn,
      fromStation: fromStop.station,
      toStation: toStop.station,
      journeyDate: DateTime(
        journeyDate.year,
        journeyDate.month,
        journeyDate.day,
      ),
      departureTime: fromStop.departureTime ?? fromStop.arrivalTime,
      arrivalTime: toStop.arrivalTime ?? toStop.departureTime,
      arrivalDayOffset: offset < 0 ? 0 : offset,
      fare: fare,
    );
  }

  String trainNameFor(String language) =>
      language == 'bn' && trainNameBn.isNotEmpty ? trainNameBn : trainNameEn;
}

/// Stops of a train in timetable order (defensive copy + sort; the
/// datasets are already ordered, but the UI/PDF must not depend on it).
List<TrainStop> sortedStops(TrainDetail detail) {
  final stops = List<TrainStop>.from(detail.stops)
    ..sort((a, b) => a.stopSequence.compareTo(b.stopSequence));
  return stops;
}

/// "HH:mm" label for a raw timetable time, or null when the time is
/// missing/malformed (callers then show `stop_time_unverified`).
String? stopTimeLabel(String? raw) {
  final parsed = parseTimetableTime(raw);
  if (parsed == null) return null;
  final hours = parsed.inHours % 24;
  final minutes = parsed.inMinutes % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}';
}

/// AppStrings key describing where a fare came from. Unknown
/// provenance is labelled unverified — never presented as official.
String fareSourceKey(Fare fare) => switch (fare.source) {
      'published_chart' => 'fare_published_label',
      'computed_official_rate' => 'fare_computed_label',
      _ => 'fare_unverified',
    };

/// Localised travel-class label, falling back to the raw dataset
/// value for classes without a translation (same rule as the train
/// detail screen).
String fareClassLabel(String travelClass, AppStrings strings) {
  final label = strings.get('fare_class_$travelClass');
  return label.startsWith('fare_class_') ? travelClass : label;
}

/// Fare amount without a currency symbol: whole taka when integral
/// ("450"), otherwise two decimals ("450.50"). Never rounds a real
/// fare up or down beyond its stored value.
String formatFareBdt(double fareBdt) {
  if (fareBdt == fareBdt.roundToDouble()) {
    return fareBdt.toInt().toString();
  }
  return fareBdt.toStringAsFixed(2);
}

/// Date part of an ISO date/datetime string ("2026-12-03"), or null
/// when absent. Used for fare/schedule dates so a stored timestamp
/// is shown as its date — never invented when missing.
String? dateOnlyLabel(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final trimmed = raw.trim();
  final cut = trimmed.indexOf(RegExp(r'[T ]'));
  return cut > 0 ? trimmed.substring(0, cut) : trimmed;
}

/// True when a fare's station label refers to [station]. Fare labels
/// come from the dataset as English names (local data) or slugs
/// (API fallback), so all three identifiers are accepted.
bool stationMatchesLabel(Station station, String? label) {
  if (label == null || label.isEmpty) return false;
  final needle = label.toLowerCase();
  return needle == station.nameEn.toLowerCase() ||
      needle == station.slug.toLowerCase() ||
      label == station.nameBn;
}

/// Fares for exactly the [from]→[to] leg, cheapest first. Empty when
/// the dataset has no fare for that leg (the card then shows no
/// fare) or when [to] does not come after [from].
List<Fare> faresForLeg(TrainDetail detail, TrainStop from, TrainStop to) {
  if (from.stopSequence >= to.stopSequence) return const [];
  final fares = detail.fares
      .where(
        (fare) =>
            stationMatchesLabel(from.station, fare.fromStation) &&
            stationMatchesLabel(to.station, fare.toStation),
      )
      .toList()
    ..sort((a, b) {
      final byFare = a.fareBdt.compareTo(b.fareBdt);
      return byFare != 0
          ? byFare
          : a.travelClass.compareTo(b.travelClass);
    });
  return fares;
}

/// All fares of one from→to leg, for the PDF fares section.
class FareLeg {
  const FareLeg({
    required this.fromLabel,
    required this.toLabel,
    required this.fares,
  });

  final String? fromLabel;
  final String? toLabel;
  final List<Fare> fares;
}

/// Groups fares by leg (insertion order preserved); fares inside a
/// leg are sorted cheapest first.
List<FareLeg> groupFaresByLeg(List<Fare> fares) {
  final byKey = <String, List<Fare>>{};
  final labels = <String, (String?, String?)>{};
  for (final fare in fares) {
    final key = '${fare.fromStation ?? ''}|${fare.toStation ?? ''}';
    (byKey[key] ??= []).add(fare);
    labels[key] = (fare.fromStation, fare.toStation);
  }
  return [
    for (final entry in byKey.entries)
      FareLeg(
        fromLabel: labels[entry.key]!.$1,
        toLabel: labels[entry.key]!.$2,
        fares: List<Fare>.from(entry.value)
          ..sort((a, b) {
            final byFare = a.fareBdt.compareTo(b.fareBdt);
            return byFare != 0
                ? byFare
                : a.travelClass.compareTo(b.travelClass);
          }),
      ),
  ];
}

/// Stop sequence of the station a fare label refers to, or null when
/// the label cannot be resolved against this train's stops.
int? stationSequenceForLabel(String? label, List<TrainStop> stops) {
  for (final stop in stops) {
    if (stationMatchesLabel(stop.station, label)) return stop.stopSequence;
  }
  return null;
}

/// Fare legs ordered along the route (by origin stop, then
/// destination stop); unresolvable legs go last, alphabetically.
List<FareLeg> sortedFareLegs(TrainDetail detail) {
  final stops = sortedStops(detail);
  const unresolved = 1 << 30;
  final legs = groupFaresByLeg(detail.fares)
    ..sort((a, b) {
      final aFrom = stationSequenceForLabel(a.fromLabel, stops) ?? unresolved;
      final bFrom = stationSequenceForLabel(b.fromLabel, stops) ?? unresolved;
      if (aFrom != bFrom) return aFrom.compareTo(bFrom);
      final aTo = stationSequenceForLabel(a.toLabel, stops) ?? unresolved;
      final bTo = stationSequenceForLabel(b.toLabel, stops) ?? unresolved;
      if (aTo != bTo) return aTo.compareTo(bTo);
      return (a.fromLabel ?? '').compareTo(b.fromLabel ?? '');
    });
  return legs;
}

/// Display name for a fare's station label in [language], resolved
/// against the train's stops so Bangla names show in Bangla mode.
/// Falls back to the raw label, then "—".
String resolveFareStationName(
  String? label,
  List<TrainStop> stops,
  String language,
) {
  for (final stop in stops) {
    if (stationMatchesLabel(stop.station, label)) {
      return stop.station.nameFor(language);
    }
  }
  return (label == null || label.isEmpty) ? '—' : label;
}

/// "120 km" style distance, or "—" when the timetable has no
/// verified distance for the stop.
String formatDistanceKm(double? km, AppStrings strings) {
  if (km == null) return '—';
  final value = km == km.roundToDouble()
      ? km.toInt().toString()
      : km.toStringAsFixed(1);
  return '$value ${strings.get('km')}';
}

/// Long date ("3 December 2026" / Bangla equivalent). Falls back to
/// an English month name if locale data is unavailable.
String formatDateLong(DateTime date, String language) {
  try {
    return DateFormat.yMMMMd(language == 'bn' ? 'bn' : 'en_US').format(date);
  } catch (_) {
    return _fallbackDate(date);
  }
}

/// Short date ("3 Dec 2026") for the share card.
String formatDateShort(DateTime date, String language) {
  try {
    return DateFormat('d MMM yyyy', language == 'bn' ? 'bn' : 'en_US')
        .format(date);
  } catch (_) {
    return _fallbackDate(date);
  }
}

String _fallbackDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

/// Filesystem-safe slug for share/PDF file names.
String safeFileSlug(String value) {
  final slug = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-');
  return slug.isEmpty ? 'train' : slug;
}
