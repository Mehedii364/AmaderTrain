import '../models/announcement.dart';
import 'announcement_service.dart';

/// Eid special section logic (v2.0.9, feature H).
///
/// Everything here is derived ONLY from admin announcements. The
/// app never invents an Eid date or an Eid train: with no Eid
/// announcement, [EidSpecialService.current] returns null and the
/// UI shows "ঈদ স্পেশাল ট্রেনের ঘোষণা এখনো আসেনি".
class EidSpecialData {
  const EidSpecialData({
    required this.announcement,
    required this.eventDate,
    required this.trains,
  });

  /// The Eid announcement this data came from (newest active one).
  final Announcement announcement;

  /// Announced Eid day at local midnight, or null when the
  /// announcement carries trains/text but no date yet.
  final DateTime? eventDate;

  /// Announced Eid trains (may be empty when only a date/notice
  /// has been announced so far).
  final List<EidTrainInfo> trains;

  bool get hasDate => eventDate != null;
  bool get hasTrains => trains.isNotEmpty;

  /// Time remaining until [eventDate] at local midnight, computed
  /// against [now] (defaults to the current time). Null when no
  /// date is announced. Negative once Eid day has begun/passed —
  /// callers use [isEidDayOrPast] to switch copy.
  Duration? countdown({DateTime? now}) {
    final date = eventDate;
    if (date == null) return null;
    final midnight = DateTime(date.year, date.month, date.day);
    return midnight.difference(now ?? DateTime.now());
  }

  /// True from Eid-day local midnight onwards.
  bool isEidDayOrPast({DateTime? now}) {
    final remaining = countdown(now: now);
    return remaining != null && remaining <= Duration.zero;
  }
}

/// Finds Eid data among active announcements.
class EidSpecialService {
  const EidSpecialService();

  /// Eid announcements among [announcements], newest first.
  /// Input order is preserved (services keep newest first); expired
  /// announcements (`until` in the past) are excluded.
  List<Announcement> eidAnnouncements(
    List<Announcement> announcements, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return announcements.where((a) {
      if (!a.active) return false;
      final until = a.until;
      if (until != null && !until.isAfter(at)) return false;
      return a.isEid;
    }).toList();
  }

  /// Current Eid special data from [announcements], or null when no
  /// Eid announcement exists.
  ///
  /// Selection: the newest Eid announcement that carries a date or
  /// trains wins; a bare `kind: eid` notice with neither still
  /// counts (date/trains simply stay empty) so its text can be
  /// shown as the latest notice.
  EidSpecialData? fromAnnouncements(
    List<Announcement> announcements, {
    DateTime? now,
  }) {
    final eid = eidAnnouncements(announcements, now: now);
    if (eid.isEmpty) return null;
    final chosen = eid.firstWhere(
      (a) => a.eventDate != null || a.eidTrains.isNotEmpty,
      orElse: () => eid.first,
    );
    return EidSpecialData(
      announcement: chosen,
      eventDate: chosen.eventDate,
      trains: chosen.eidTrains,
    );
  }

  /// Convenience for widgets watching [AnnouncementService].
  /// Dismissed announcements still count for the Eid section:
  /// dismissing a home banner must not hide announced Eid trains,
  /// so this reads [AnnouncementService.all], not the
  /// dismissal-filtered list.
  EidSpecialData? current(AnnouncementService service, {DateTime? now}) =>
      fromAnnouncements(service.all, now: now);
}
