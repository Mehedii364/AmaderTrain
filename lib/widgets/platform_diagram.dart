import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/coach_formation.dart';
import 'coach_info_card.dart';
import 'coach_strip.dart';

/// "প্ল্যাটফর্মে কোথায় দাঁড়াবে" — where to stand on the platform.
///
/// Draws the platform as a horizontal bar with the train formation
/// laid along it (locomotive end on the right, matching the coach
/// strip's front direction). The selected coach is marked with a
/// "you stand here" pin, and guidance text says সামনের দিকে /
/// মাঝখানে / পেছনের দিকে দাঁড়ান.
///
/// Based on the typical formation — always labelled "সাধারণ গঠন
/// অনুযায়ী — স্টেশনভেদে বদলাতে পারে".
class PlatformDiagram extends StatelessWidget {
  const PlatformDiagram({
    super.key,
    required this.formation,
    required this.strings,
    required this.selectedIndex,
    this.trainColor,
  });

  final List<CoachUnit> formation;
  final AppStrings strings;
  final int? selectedIndex;
  final Color? trainColor;

  @override
  Widget build(BuildContext context) {
    final accent = trainColor ?? Theme.of(context).colorScheme.primary;
    final selected = selectedIndex;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 92,
          child: CustomPaint(
            painter: _PlatformPainter(
              formation: formation,
              selectedIndex: selected,
              accent: accent,
              frontLabel: strings.get('coach_direction_front'),
              rearLabel: strings.get('platform_rear_end'),
              standLabel: strings.get('platform_you_stand'),
            ),
            size: Size.infinite,
          ),
        ),
        const SizedBox(height: 8),
        if (selected != null && selected < formation.length)
          _guidance(context, selected, accent)
        else
          Text(
            strings.get('platform_pick_coach'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        const SizedBox(height: 4),
        Text(
          strings.get('platform_typical_note'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Colors.grey.shade600,
                fontStyle: FontStyle.italic,
              ),
        ),
      ],
    );
  }

  Widget _guidance(BuildContext context, int index, Color accent) {
    final unit = formation[index];
    final zone = coachZone(index, formation.length);
    final ordinal = passengerCoachOrdinal(formation, index);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withOpacity(0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.person_pin_circle, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${unit.letter != null ? '${unit.letter} · ' : ''}'
              '${strings.get(unit.classKey)}'
              '${ordinal != null ? ' (${strings.get('coach_from_loco', {
                  'n': formatCoachNumber(ordinal, strings.language),
                })})' : ''}'
              ' — ${strings.get(platformGuidanceKey(zone))}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Card wrapper: coach strip (pick your coach) + platform diagram.
class PlatformPositionCard extends StatelessWidget {
  const PlatformPositionCard({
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
                const Icon(Icons.signpost),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.get('platform_title'),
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
              showGuidance: false,
            ),
            const SizedBox(height: 12),
            PlatformDiagram(
              formation: formation,
              strings: strings,
              selectedIndex: selectedIndex,
              trainColor: trainColor,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlatformPainter extends CustomPainter {
  _PlatformPainter({
    required this.formation,
    required this.selectedIndex,
    required this.accent,
    required this.frontLabel,
    required this.rearLabel,
    required this.standLabel,
  });

  final List<CoachUnit> formation;
  final int? selectedIndex;
  final Color accent;
  final String frontLabel;
  final String rearLabel;
  final String standLabel;

  static const _gold = Color(0xFFC9A227);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final total = formation.length;
    if (total == 0) return;

    const margin = 6.0;
    final trackY = h * 0.62;
    final platformTop = trackY + 6;
    final usableW = w - margin * 2;
    final unitW = usableW / total;

    // Platform slab.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(margin, platformTop, w - margin, platformTop + 16),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFFCFC8B8),
    );
    // Safety line on the platform edge.
    canvas.drawLine(
      Offset(margin, platformTop + 3),
      Offset(w - margin, platformTop + 3),
      Paint()
        ..color = const Color(0xFFE8B93C)
        ..strokeWidth = 2,
    );
    // Track line.
    canvas.drawLine(
      Offset(margin, trackY),
      Offset(w - margin, trackY),
      Paint()
        ..color = const Color(0xFF707880)
        ..strokeWidth = 2.4,
    );

    // Formation blocks: locomotive at the RIGHT (front), matching
    // the coach strip's left-to-right order reversed for the
    // platform view — index 0 (loco) sits at the right end.
    for (var i = 0; i < total; i++) {
      final unit = formation[i];
      final isLoco = unit.kind == CoachKind.locomotive;
      final selected = selectedIndex == i;
      // x from the right: unit i occupies [w-margin-(i+1)*unitW, w-margin-i*unitW]
      final right = w - margin - i * unitW;
      final left = right - unitW + 1.5;
      final bodyH = isLoco ? 30.0 : 26.0;
      final bodyTop = trackY - bodyH - 4;
      final body = selected
          ? _gold
          : isLoco
              ? accent
              : accent.withOpacity(0.82);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, bodyTop, right, trackY - 4),
          const Radius.circular(4),
        ),
        Paint()..color = body,
      );
      // Window strip.
      canvas.drawRect(
        Rect.fromLTRB(left + 2, bodyTop + 5, right - 2, bodyTop + 11),
        Paint()..color = Colors.white.withOpacity(0.75),
      );
      if (unit.letter != null) {
        _text(
          canvas,
          unit.letter!,
          Offset((left + right) / 2, bodyTop + bodyH / 2 + 5),
          11,
          selected ? Colors.black87 : Colors.white,
          bold: true,
        );
      }
      if (selected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(left - 1, bodyTop - 1, right + 1, trackY - 3),
            const Radius.circular(5),
          ),
          Paint()
            ..color = _gold
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
        // "You stand here" pin on the platform under the coach.
        final pinX = (left + right) / 2;
        final pinTop = platformTop + 18;
        canvas.drawLine(
          Offset(pinX, platformTop + 4),
          Offset(pinX, pinTop + 8),
          Paint()
            ..color = const Color(0xFFE5484D)
            ..strokeWidth = 2,
        );
        canvas.drawCircle(
          Offset(pinX, pinTop + 12),
          5,
          Paint()..color = const Color(0xFFE5484D),
        );
        canvas.drawCircle(
          Offset(pinX, pinTop + 12),
          2,
          Paint()..color = Colors.white,
        );
        _text(
          canvas,
          standLabel,
          Offset(pinX, pinTop + 26),
          10,
          const Color(0xFFB3261E),
          bold: true,
        );
      }
    }

    // End labels.
    _text(
      canvas,
      rearLabel,
      Offset(margin + 26, 9),
      10,
      Colors.grey.shade700,
      bold: true,
    );
    _text(
      canvas,
      frontLabel,
      Offset(w - margin - 34, 9),
      10,
      accent,
      bold: true,
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Offset center,
    double fontSize,
    Color color, {
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    final x = (center.dx - tp.width / 2).clamp(0.0, 10000.0);
    tp.paint(canvas, Offset(x, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _PlatformPainter oldDelegate) =>
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.formation != formation ||
      oldDelegate.accent != accent ||
      oldDelegate.frontLabel != frontLabel ||
      oldDelegate.rearLabel != rearLabel ||
      oldDelegate.standLabel != standLabel;
}
