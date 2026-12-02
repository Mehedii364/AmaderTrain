import 'package:flutter_test/flutter_test.dart';
import 'package:train_tracker_bd/l10n/app_strings.dart';
import 'package:train_tracker_bd/models/rail_safety.dart';

void main() {
  group('Rail safety lessons', () {
    test('exactly 17 lessons, ids 1..17, unique', () {
      expect(railSafetyLessons.length, 17);
      expect(
        railSafetyLessons.map((l) => l.id).toList(),
        List.generate(17, (i) => i + 1),
      );
    });

    test('every lesson has an icon name', () {
      for (final lesson in railSafetyLessons) {
        expect(lesson.iconName, isNotEmpty);
      }
    });

    test('every lesson has title/do/don\'t strings in both languages', () {
      const en = AppStrings('en');
      const bn = AppStrings('bn');
      for (final lesson in railSafetyLessons) {
        for (final key in [lesson.titleKey, lesson.doKey, lesson.dontKey]) {
          expect(en.get(key), isNot(key), reason: 'missing en: $key');
          expect(bn.get(key), isNot(key), reason: 'missing bn: $key');
          expect(en.get(key), isNotEmpty);
          expect(bn.get(key), isNotEmpty);
        }
      }
    });

    test('screen strings exist in both languages', () {
      const en = AppStrings('en');
      const bn = AppStrings('bn');
      for (final key in [
        'rail_safety',
        'rail_safety_subtitle',
        'rail_safety_note',
        'rail_safety_do',
        'rail_safety_dont',
        'rail_safety_prev',
        'rail_safety_next',
        'rail_safety_done',
        'rail_safety_lesson_of',
        'rail_safety_listen',
        'rail_safety_stop',
        'route_tab',
        'progress_tab',
        'distance_to_next',
        'remaining_distance',
        'current_speed',
        'not_verified',
        'minutes_late',
        'ride_3d_day',
        'ride_3d_night',
        'ride_3d_chase',
        'ride_3d_side',
        'ride_3d_zoom_in',
        'ride_3d_zoom_out',
        'ride_3d_sound',
        'ride_3d_sound_on',
        'ride_3d_sound_off',
        'ride_3d_sound_note',
        'ride_3d_details',
        'ride_3d_chat',
        'alert_sound',
      ]) {
        expect(en.get(key), isNot(key), reason: 'missing en: $key');
        expect(bn.get(key), isNot(key), reason: 'missing bn: $key');
      }
      // Placeholder substitution works for the lesson counter.
      expect(
        en.get('rail_safety_lesson_of', {'n': '3', 'total': '11'}),
        'Lesson 3 of 11',
      );
    });
  });
}
