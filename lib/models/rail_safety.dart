/// Rail safety lessons — pure Dart data (no Flutter imports, unit-tested).
///
/// 11 short lessons for passengers. Each lesson has a title, one
/// "do" and one "don't" line. The text lives in [AppStrings] (keys
/// `safety_l{n}_title` / `_do` / `_dont`); this file only holds the
/// lesson order and the Material icon name for the illustration.
///
/// The lessons are general railway safety guidance written for this app
/// in our own words — they are NOT an official Bangladesh Railway
/// publication, and the screen says so.
class RailSafetyLesson {
  const RailSafetyLesson({
    required this.id,
    required this.iconName,
  });

  /// 1..11.
  final int id;

  /// Material icon name; the screen maps it to an [IconData] and falls
  /// back to a shield icon for unknown names.
  final String iconName;

  String get titleKey => 'safety_l${id}_title';
  String get doKey => 'safety_l${id}_do';
  String get dontKey => 'safety_l${id}_dont';
}

/// The 11 lessons, in the order they are shown.
const List<RailSafetyLesson> railSafetyLessons = [
  RailSafetyLesson(id: 1, iconName: 'directions_walk'),
  RailSafetyLesson(id: 2, iconName: 'warning_amber'),
  RailSafetyLesson(id: 3, iconName: 'directions_run'),
  RailSafetyLesson(id: 4, iconName: 'exit_to_app'),
  RailSafetyLesson(id: 5, iconName: 'open_in_new'),
  RailSafetyLesson(id: 6, iconName: 'priority_high'),
  RailSafetyLesson(id: 7, iconName: 'location_on'),
  RailSafetyLesson(id: 8, iconName: 'luggage'),
  RailSafetyLesson(id: 9, iconName: 'child_care'),
  RailSafetyLesson(id: 10, iconName: 'schedule'),
  RailSafetyLesson(id: 11, iconName: 'phone'),
];
