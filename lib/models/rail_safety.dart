/// Rail safety lessons — pure Dart data (no Flutter imports, unit-tested).
///
/// 17 short lessons for passengers. Each lesson has a title, one
/// "do" and one "don't" line, an illustration and a Bangla voice
/// clip. The text lives in [AppStrings] (keys
/// `safety_l{n}_title` / `_do` / `_dont`); this file only holds the
/// lesson order and the Material icon name kept as a fallback.
///
/// The lessons are general railway safety guidance written for this app
/// in our own words — they are NOT an official Bangladesh Railway
/// publication, and the screen says so.
class RailSafetyLesson {
  const RailSafetyLesson({
    required this.id,
    required this.iconName,
  });

  /// 1..17.
  final int id;

  /// Material icon name; the screen maps it to an [IconData] and falls
  /// back to a shield icon for unknown names.
  final String iconName;

  String get titleKey => 'safety_l${id}_title';
  String get doKey => 'safety_l${id}_do';
  String get dontKey => 'safety_l${id}_dont';

  /// Two-panel illustration (green = do, red = don't) for this lesson.
  String get imageAsset => 'assets/images/safety/l$id.jpg';

  /// Bangla voice narration (title + do + don't) for this lesson.
  /// Path is relative to the assets folder, as audioplayers expects.
  String get audioAsset => 'audio/safety/l$id.mp3';
}

/// The 17 lessons, in the order they are shown.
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
  RailSafetyLesson(id: 12, iconName: 'roofing'),
  RailSafetyLesson(id: 13, iconName: 'swap_horiz'),
  RailSafetyLesson(id: 14, iconName: 'block'),
  RailSafetyLesson(id: 15, iconName: 'headphones'),
  RailSafetyLesson(id: 16, iconName: 'fastfood'),
  RailSafetyLesson(id: 17, iconName: 'photo_camera'),
];
