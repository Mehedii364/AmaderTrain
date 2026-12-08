import 'train.dart';

/// One train stopping at a station on a given calendar day
/// (station view, v2.18.0).
///
/// Times are the TT-54 scheduled times of the stop on that day.
/// [runsOnDay] is false when the train's weekly off-day falls on
/// the journey's start date, so the UI can mark it "not running
/// today" instead of silently hiding it.
class StationDayEntry {
  const StationDayEntry({
    required this.train,
    required this.arrivalAt,
    required this.departureAt,
    required this.runsOnDay,
    required this.journeyDate,
  });

  final TrainSummary train;

  /// Scheduled arrival at the station, or null when the stop has
  /// no verified arrival time.
  final DateTime? arrivalAt;

  /// Scheduled departure from the station, or null when the stop
  /// has no verified departure time.
  final DateTime? departureAt;

  /// False when the train does not run on this journey date
  /// (weekly off-day).
  final bool runsOnDay;

  /// Date the journey started (may be the previous day for
  /// overnight trains arriving after midnight).
  final DateTime journeyDate;

  /// Sort/display time: departure when known, else arrival.
  DateTime? get sortTime => departureAt ?? arrivalAt;

  /// True when both scheduled times are missing (সময় যাচাই বাকি).
  bool get timeUnverified => arrivalAt == null && departureAt == null;
}

/// A station's full day of trains (TT-54), sorted by time.
class StationDayBoard {
  const StationDayBoard({
    required this.stationId,
    required this.date,
    required this.entries,
  });

  final int stationId;

  /// Calendar day the board covers (date part only).
  final DateTime date;

  /// Trains stopping on [date]: running trains first in time
  /// order, then off-day trains in time order.
  final List<StationDayEntry> entries;

  List<StationDayEntry> get runningEntries =>
      entries.where((e) => e.runsOnDay).toList();

  /// First running train still to come at [now], or null.
  StationDayEntry? nextEntry(DateTime now) {
    for (final entry in runningEntries) {
      final at = entry.sortTime;
      if (at != null && !at.isBefore(now)) return entry;
    }
    return null;
  }
}

const List<String> _weekdayNames = <String>[
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

Duration? _parseTime(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parts = raw.split(':');
  if (parts.length < 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final s = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
  if (h == null || m == null) return null;
  return Duration(hours: h, minutes: m, seconds: s);
}

DateTime? _stopDateTime(
  TrainStop stop,
  DateTime baseDate, {
  required bool useArrival,
}) {
  final raw = useArrival ? stop.arrivalTime : stop.departureTime;
  final time = _parseTime(raw) ??
      _parseTime(useArrival ? stop.departureTime : stop.arrivalTime);
  if (time == null) return null;
  return baseDate.add(time).add(Duration(days: stop.dayOffset));
}

/// Pure builder for a station's day board from bundled TT-54 data.
///
/// A train appears when its stop at [stationId] is scheduled on
/// [date] — including overnight trains whose journey started the
/// previous day (dayOffset stops). Trains whose weekly off-day
/// matches the journey start date are kept with
/// [StationDayEntry.runsOnDay] false so the UI can say so plainly.
/// Stops with no verified times are kept (timeUnverified) and sort
/// last among their group; no time is ever invented.
StationDayBoard buildStationDayBoard({
  required List<TrainSummary> trains,
  required Map<int, List<TrainStop>> stopsByTrain,
  required int stationId,
  required DateTime date,
}) {
  final day = DateTime(date.year, date.month, date.day);
  final entries = <StationDayEntry>[];
  for (final train in trains) {
    final stops = stopsByTrain[train.id] ?? const <TrainStop>[];
    for (final stop in stops) {
      if (stop.station.id != stationId) continue;
      StationDayEntry? match;
      for (final base in <DateTime>[
        day.subtract(const Duration(days: 1)),
        day,
      ]) {
        final arr = _stopDateTime(stop, base, useArrival: true);
        final dep = _stopDateTime(stop, base, useArrival: false);
        final at = dep ?? arr;
        if (at == null) continue;
        if (DateTime(at.year, at.month, at.day) != day) continue;
        final runs = train.offDay == null ||
            train.offDay!.toLowerCase() !=
                _weekdayNames[base.weekday - 1].toLowerCase();
        match = StationDayEntry(
          train: train,
          arrivalAt: arr,
          departureAt: dep,
          runsOnDay: runs,
          journeyDate: base,
        );
        break;
      }
      if (match != null) {
        entries.add(match);
      } else if (stop.arrivalTime == null && stop.departureTime == null) {
        // Stop exists in the timetable but its times are not
        // verified yet: list it without a time rather than hiding
        // the stoppage. Runs-today follows today's off-day check.
        final runs = train.offDay == null ||
            train.offDay!.toLowerCase() !=
                _weekdayNames[day.weekday - 1].toLowerCase();
        entries.add(
          StationDayEntry(
            train: train,
            arrivalAt: null,
            departureAt: null,
            runsOnDay: runs,
            journeyDate: day,
          ),
        );
      }
      break; // one entry per train per station
    }
  }
  int groupOf(StationDayEntry e) => e.runsOnDay ? 0 : 1;
  entries.sort((a, b) {
    final group = groupOf(a).compareTo(groupOf(b));
    if (group != 0) return group;
    final aTime = a.sortTime;
    final bTime = b.sortTime;
    if (aTime == null && bTime == null) {
      return a.train.trainNumber.compareTo(b.train.trainNumber);
    }
    if (aTime == null) return 1;
    if (bTime == null) return -1;
    return aTime.compareTo(bTime);
  });
  return StationDayBoard(stationId: stationId, date: day, entries: entries);
}
