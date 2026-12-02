import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/coach_formation.dart';
import '../models/seat_layout.dart';

/// Shared selected-coach info surface for the coach position guide
/// and the 3D ride (v2.0.9).
///
/// Shows the coach letter, class, platform zone guidance and the
/// passenger-coach ordinal ("engine থেকে N নম্বর বগি"). Seat
/// information comes only from seat_layout.dart and is always
/// labelled typical — no seat count is ever invented here.
///
/// HONESTY: formations are TYPICAL (see coach_formation.dart), so
/// the card always carries the typical-formation note, and platform
/// guidance is formation-based, not a verified stopping position.

/// Gold used for the selected coach across the app.
const Color coachGold = Color(0xFFC9A227);

/// Formats [value] with Bangla digits in Bangla mode, mirroring
/// AppState.formatNumber for widgets that receive only [AppStrings].
String formatCoachNumber(int value, String language) {
  final text = '$value';
  if (language != 'bn') return text;
  const banglaDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
  return text.replaceAllMapped(
    RegExp(r'[0-9]'),
    (m) => banglaDigits[int.parse(m.group(0)!)],
  );
}

/// Typical seat layout for a formation coach kind, or null for
/// vehicles with no passenger seating (locomotive, power car,
/// dining car, guard brake). Mapping follows the classes named in
/// coach_formation.dart; counts stay labelled typical in the UI.
SeatLayout? seatLayoutForCoachKind(CoachKind kind) => switch (kind) {
      CoachKind.shovonChair => seatLayouts[SeatClass.shovonChair],
      CoachKind.snigdha => seatLayouts[SeatClass.snigdha],
      CoachKind.acBerth => seatLayouts[SeatClass.acBerth],
      CoachKind.locomotive ||
      CoachKind.powerCar ||
      CoachKind.diningCar ||
      CoachKind.guardBrake =>
        null,
    };

/// Info card for the coach at [index] in [formation].
///
/// Renders nothing when [index] is out of range, so callers can
/// place it unconditionally behind a selection check. Pass
/// [onClose] to show a close button that clears the selection.
class CoachInfoCard extends StatelessWidget {
  const CoachInfoCard({
    super.key,
    required this.formation,
    required this.index,
    required this.strings,
    this.trainColor,
    this.onClose,
    this.showPlatformGuidance = true,
    this.showSeatInfo = true,
  });

  final List<CoachUnit> formation;
  final int index;
  final AppStrings strings;
  final Color? trainColor;
  final VoidCallback? onClose;

  /// Whether to include the "where to stand" platform line.
  final bool showPlatformGuidance;

  /// Whether to include typical seat count + charging guidance
  /// (only shown when seat_layout.dart supports the coach class).
  final bool showSeatInfo;

  @override
  Widget build(BuildContext context) {
    if (index < 0 || index >= formation.length) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final accent = trainColor ?? theme.colorScheme.primary;
    final unit = formation[index];
    final zone = coachZone(index, formation.length);
    final ordinal = passengerCoachOrdinal(formation, index);
    final layout = showSeatInfo ? seatLayoutForCoachKind(unit.kind) : null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withOpacity(0.35)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              // Letter badge (gold = selected, as in the strip/3D).
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: coachGold,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: unit.letter != null
                    ? Text(
                        unit.letter!,
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          height: 1.05,
                        ),
                      )
                    : const Icon(Icons.train, size: 20, color: Colors.black87),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.get('ride_3d_coach_selected'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${unit.letter != null ? '${unit.letter} · ' : ''}'
                      '${strings.get(unit.classKey)}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              if (onClose != null)
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  tooltip: strings.get('close'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onClose,
                ),
            ],
          ),
          const SizedBox(height: 8),
          _infoLine(
            context,
            Icons.place_outlined,
            '${strings.get(coachZoneKey(zone))}'
            '${ordinal != null ? ' · ${strings.get('coach_from_loco', {
                'n': formatCoachNumber(ordinal, strings.language),
              })}' : ''}',
          ),
          if (showPlatformGuidance)
            _infoLine(
              context,
              Icons.person_pin_circle,
              strings.get(platformGuidanceKey(zone)),
            ),
          if (layout != null) ...[
            _infoLine(
              context,
              Icons.event_seat_outlined,
              strings.get('coach_typical_seats', {
                'n': formatCoachNumber(layout.totalSeats, strings.language),
              }),
            ),
            _infoLine(
              context,
              Icons.bolt_outlined,
              strings.get(layout.chargingNoteKey),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            strings.get('coach_typical_note'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
            ),
          ),
          if (layout != null)
            Text(
              strings.get('seat_typical_note'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
    );
  }

  Widget _infoLine(BuildContext context, IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
