import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/coach_formation.dart';
import 'coach_info_card.dart';

/// "কোন বগি কোথায়" — the coach-order strip.
///
/// Shows the formation locomotive-first with each coach's Bangla
/// letter and class, so a passenger can see where their coach sits
/// (সামনে / মাঝখানে / পেছনে) before the train arrives. Tapping a
/// coach selects it and shows platform guidance for that coach.
///
/// The formation is TYPICAL (see coach_formation.dart) — the strip
/// always carries the "সাধারণ গঠন — ট্রেনভেদে বদলাতে পারে" note.
class CoachStrip extends StatelessWidget {
  const CoachStrip({
    super.key,
    required this.formation,
    required this.strings,
    required this.selectedIndex,
    required this.onSelect,
    this.trainColor,
    this.showGuidance = true,
  });

  final List<CoachUnit> formation;
  final AppStrings strings;

  /// Index into [formation] of the selected coach, or null.
  final int? selectedIndex;

  final ValueChanged<int?> onSelect;

  /// Accent colour for the locomotive and selection highlight.
  final Color? trainColor;

  /// Whether to show the selected-coach guidance line + typical note.
  final bool showGuidance;

  @override
  Widget build(BuildContext context) {
    final accent = trainColor ?? Theme.of(context).colorScheme.primary;
    final selected = selectedIndex;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Direction label: the locomotive end is the front.
        Row(
          children: [
            Icon(Icons.arrow_forward, size: 14, color: accent),
            const SizedBox(width: 4),
            Text(
              strings.get('coach_direction_front'),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < formation.length; i++) ...[
                if (i > 0) _coupler(context),
                _coachBox(context, i, accent),
              ],
            ],
          ),
        ),
        if (showGuidance) ...[
          const SizedBox(height: 8),
          if (selected != null && selected < formation.length)
            _guidance(context, selected, accent)
          else
            Text(
              strings.get('coach_tap_hint'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: 4),
          Text(
            strings.get('coach_typical_note'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Colors.grey.shade600,
                  fontStyle: FontStyle.italic,
                ),
          ),
        ],
      ],
    );
  }

  Widget _coupler(BuildContext context) {
    return Container(
      width: 6,
      height: 3,
      margin: const EdgeInsets.only(bottom: 22),
      color: Colors.grey.shade500,
    );
  }

  Widget _coachBox(BuildContext context, int index, Color accent) {
    final unit = formation[index];
    final isSelected = selectedIndex == index;
    final isLoco = unit.kind == CoachKind.locomotive;
    final gold = const Color(0xFFC9A227);
    final bodyColor = isSelected
        ? gold
        : isLoco
            ? accent
            : accent.withOpacity(0.82);
    final textColor = isSelected ? Colors.black87 : Colors.white;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${unit.letter != null ? '${unit.letter} ' : ''}'
          '${strings.get(unit.classKey)} '
          '${strings.get(coachZoneKey(coachZone(index, formation.length)))}',
      child: GestureDetector(
        onTap: () => onSelect(isSelected ? null : index),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            width: isLoco ? 62 : 54,
            height: isLoco ? 52 : 46,
            decoration: BoxDecoration(
              color: bodyColor,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected ? gold : Colors.black26,
                width: isSelected ? 2.4 : 1,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: gold.withOpacity(0.45),
                        blurRadius: 10,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 3,
                        offset: Offset(0, 2),
                      ),
                    ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isLoco)
                  Icon(Icons.train, size: 18, color: textColor)
                else
                  Text(
                    unit.letter ?? '—',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      height: 1.05,
                    ),
                  ),
                // Window strip.
                Container(
                  margin: const EdgeInsets.only(top: 3),
                  width: isLoco ? 40 : 34,
                  height: 6,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.75),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          SizedBox(
            width: isLoco ? 62 : 54,
            child: Text(
              strings.get(unit.classKey),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 9.5,
                    fontWeight:
                        isSelected ? FontWeight.w800 : FontWeight.w500,
                  ),
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _guidance(BuildContext context, int index, Color accent) {
    final unit = formation[index];
    final zone = coachZone(index, formation.length);
    final ordinal = passengerCoachOrdinal(formation, index);
    final parts = <String>[
      strings.get(coachZoneKey(zone)),
      if (ordinal != null)
        strings.get('coach_from_loco', {
          'n': formatCoachNumber(ordinal, strings.language),
        }),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withOpacity(0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.place, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${unit.letter != null ? '${unit.letter} · ' : ''}'
              '${strings.get(unit.classKey)} — ${parts.join(' · ')}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Card wrapper used on the train detail screen and the 3D ride:
/// title + strip + guidance, in the app's card style.
class CoachPositionCard extends StatelessWidget {
  const CoachPositionCard({
    super.key,
    required this.formation,
    required this.strings,
    required this.selectedIndex,
    required this.onSelect,
    this.trainColor,
  });

  final List<CoachUnit> formation;
  final AppStrings strings;
  final int? selectedIndex;
  final ValueChanged<int?> onSelect;
  final Color? trainColor;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.view_week),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('coach_position_title'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            CoachStrip(
              formation: formation,
              strings: strings,
              selectedIndex: selectedIndex,
              onSelect: onSelect,
              trainColor: trainColor,
            ),
          ],
        ),
      ),
    );
  }
}
