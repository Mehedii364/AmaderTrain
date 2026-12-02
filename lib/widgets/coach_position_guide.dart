import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/coach_formation.dart';
import 'coach_info_card.dart';

/// Coach position guide — "কোন বগি কোথায়, প্ল্যাটফর্মে কোথায়
/// দাঁড়াবে" (v2.0.9, feature F).
///
/// One self-contained surface combining:
/// * a horizontal coach strip (locomotive → rear) with Bangla
///   coach letters and class names — tap a passenger coach to
///   select it (gold highlight, as in the coach strip and 3D ride);
/// * a platform bar showing where to stand, with the selected
///   coach's position marker placed by [platformFraction] and the
///   front/middle/rear zones labelled;
/// * a selected-coach info card (letter, class, zone guidance,
///   passenger-coach ordinal, typical seats when seat_layout.dart
///   supports the class);
/// * the typical-formation disclaimers.
///
/// Selection is letter-based: [selectedLetter] + [onSelected] make
/// the widget controlled; omit both and it manages its own state,
/// seeded by [initialSelectedLetter]. Only lettered passenger
/// coaches are selectable — the locomotive, power car, dining car
/// and guard brake are shown for orientation but carry no letter
/// to select. If [trainType] changes so the selected letter no
/// longer exists, the guide simply shows no selection (the parent
/// should reset its own state on train change).
///
/// HONESTY: the formation is TYPICAL, never a verified per-train
/// rake (see coach_formation.dart). Platform guidance is
/// formation-based — real stopping positions vary by station and
/// train length, which the labels state.
///
/// Orientation: the locomotive (front) is on the LEFT in both the
/// strip and the platform bar, so a coach lines up vertically with
/// its platform marker. Note this is the mirror of
/// PlatformDiagram's painter (locomotive right); do not stack the
/// two without expecting the flip.
///
/// Coordinator integration (train detail):
/// ```dart
/// CoachPositionGuide(
///   trainType: train.trainType,
///   strings: strings,
///   trainColor: appState.trainColor,
///   selectedLetter: _selectedCoach == null
///       ? null
///       : formation[_selectedCoach!].letter,
///   onSelected: (letter) => setState(() => _selectedCoach =
///       letter == null ? null : coachIndexForLetter(formation, letter)),
/// )
/// ```
/// It can replace the CoachPositionCard + PlatformPositionCard
/// pair, or sit alongside them (selection stays in sync through
/// the shared letter/index state).
class CoachPositionGuide extends StatefulWidget {
  const CoachPositionGuide({
    super.key,
    required this.trainType,
    this.selectedLetter,
    this.onSelected,
    this.initialSelectedLetter,
    this.strings,
    this.trainColor,
    this.showSeatInfo = true,
    this.wrapInCard = true,
  });

  /// Train type string used to pick the typical formation
  /// (see [formationForTrainType]). Null gives the intercity rake.
  final String? trainType;

  /// Controlled selection: Bangla coach letter, or null for none.
  /// When the parent rebuilds with a new value the guide follows.
  final String? selectedLetter;

  /// Called with the tapped coach letter, or null when the
  /// selection is cleared (re-tapping the coach, or the info
  /// card's close button).
  final ValueChanged<String?>? onSelected;

  /// Initial selection for uncontrolled use (ignored once the
  /// parent drives [selectedLetter]).
  final String? initialSelectedLetter;

  /// Strings to render with. When null, the ambient locale
  /// decides (the app locale mirrors AppState). Train detail
  /// should pass its own `strings` for exactness.
  final AppStrings? strings;

  /// Accent colour for the train bodies. Defaults to the theme
  /// primary; train detail should pass `appState.trainColor`.
  final Color? trainColor;

  /// Whether the info card shows typical seat guidance.
  final bool showSeatInfo;

  /// Wrap the guide in a Card (drop-in for train detail). Set
  /// false when embedding inside another card or sheet section.
  final bool wrapInCard;

  @override
  State<CoachPositionGuide> createState() => _CoachPositionGuideState();
}

class _CoachPositionGuideState extends State<CoachPositionGuide> {
  String? _selectedLetter;
  final ScrollController _scrollController = ScrollController();

  // Strip geometry, matching CoachStrip so the two read as one
  // family: locomotive 62 px, coaches 54 px, couplers 6 px.
  static const double _locoWidth = 62;
  static const double _coachWidth = 54;
  static const double _couplerWidth = 6;

  @override
  void initState() {
    super.initState();
    _selectedLetter = widget.selectedLetter ?? widget.initialSelectedLetter;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToSelected(animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant CoachPositionGuide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedLetter != oldWidget.selectedLetter) {
      _selectedLetter = widget.selectedLetter;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToSelected(animate: true);
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  AppStrings get _strings =>
      widget.strings ??
      AppStrings(
        Localizations.maybeLocaleOf(context)?.languageCode == 'bn'
            ? 'bn'
            : 'en',
      );

  List<CoachUnit> get _formation => formationForTrainType(widget.trainType);

  /// Index of the selected coach, or null when nothing (valid) is
  /// selected. A stale letter after a train-type change resolves
  /// to null instead of crashing or highlighting the wrong coach.
  int? get _selectedIndex {
    final letter = _selectedLetter;
    if (letter == null) return null;
    final index = coachIndexForLetter(_formation, letter);
    return index >= 0 ? index : null;
  }

  void _select(String? letter) {
    setState(() => _selectedLetter = letter);
    widget.onSelected?.call(letter);
    if (letter != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToSelected(animate: true);
      });
    }
  }

  double _unitWidth(List<CoachUnit> formation, int index) =>
      formation[index].kind == CoachKind.locomotive
          ? _locoWidth
          : _coachWidth;

  void _scrollToSelected({required bool animate}) {
    if (!mounted || !_scrollController.hasClients) return;
    final index = _selectedIndex;
    if (index == null) return;
    final formation = _formation;
    var centre = 0.0;
    for (var i = 0; i < index; i++) {
      centre += _unitWidth(formation, i) + _couplerWidth;
    }
    centre += _unitWidth(formation, index) / 2;
    final position = _scrollController.position;
    final target = (centre - position.viewportDimension / 2)
        .clamp(0.0, position.maxScrollExtent);
    if (animate) {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
      );
    } else {
      _scrollController.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final formation = _formation;
    final selectedIndex = _selectedIndex;
    final accent = widget.trainColor ?? Theme.of(context).colorScheme.primary;

    final content = Column(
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
        // Direction labels: front (locomotive) left, rear right —
        // the same orientation as the platform bar below.
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.arrow_back, size: 14, color: accent),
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
            Text(
              strings.get('platform_rear_end'),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.grey.shade700,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < formation.length; i++) ...[
                if (i > 0) _coupler(),
                _coachBox(context, formation, i, accent),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          strings.get('platform_title'),
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 84,
          child: CustomPaint(
            painter: _PlatformBarPainter(
              formation: formation,
              selectedIndex: selectedIndex,
              accent: accent,
              standLabel: strings.get('platform_you_stand'),
              zoneLabels: [
                strings.get('coach_zone_front'),
                strings.get('coach_zone_middle'),
                strings.get('coach_zone_rear'),
              ],
            ),
            size: Size.infinite,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          strings.get('platform_typical_note'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Colors.grey.shade600,
                fontStyle: FontStyle.italic,
              ),
        ),
        const SizedBox(height: 10),
        if (selectedIndex != null)
          CoachInfoCard(
            formation: formation,
            index: selectedIndex,
            strings: strings,
            trainColor: widget.trainColor,
            showSeatInfo: widget.showSeatInfo,
            onClose: () => _select(null),
          )
        else ...[
          Row(
            children: [
              const Icon(Icons.touch_app_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.get('coach_tap_hint'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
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

    if (!widget.wrapInCard) return content;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: content,
      ),
    );
  }

  Widget _coupler() {
    return Container(
      width: _couplerWidth,
      height: 3,
      margin: const EdgeInsets.only(bottom: 22),
      color: Colors.grey.shade500,
    );
  }

  Widget _coachBox(
    BuildContext context,
    List<CoachUnit> formation,
    int index,
    Color accent,
  ) {
    final strings = _strings;
    final unit = formation[index];
    final isSelected = _selectedIndex == index;
    final isLoco = unit.kind == CoachKind.locomotive;
    final selectable = unit.isPassengerCoach;
    final width = _unitWidth(formation, index);
    // Non-passenger vehicles are orientation only: muted bodies,
    // no tap target (they have no letter to select).
    final bodyColor = isSelected
        ? coachGold
        : isLoco
            ? accent
            : selectable
                ? accent.withOpacity(0.82)
                : accent.withOpacity(0.45);
    final textColor = isSelected ? Colors.black87 : Colors.white;

    final box = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          width: width,
          height: isLoco ? 52 : 46,
          decoration: BoxDecoration(
            color: bodyColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? coachGold : Colors.black26,
              width: isSelected ? 2.4 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: coachGold.withOpacity(0.45),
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
          width: width,
          child: Text(
            strings.get(unit.classKey),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 9.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                ),
          ),
        ),
      ],
    );

    if (!selectable) {
      return Semantics(
        label: strings.get(unit.classKey),
        child: box,
      );
    }
    return Semantics(
      button: true,
      selected: isSelected,
      label: '${unit.letter} ${strings.get(unit.classKey)} '
          '${strings.get(coachZoneKey(coachZone(index, formation.length)))}',
      child: GestureDetector(
        onTap: () => _select(isSelected ? null : unit.letter),
        child: box,
      ),
    );
  }
}

/// Platform bar painter: train blocks + zone segments + stand
/// marker. Coach centres sit at [platformFraction] (0 = locomotive
/// end, left; 1 = rear end, right), matching the strip above.
class _PlatformBarPainter extends CustomPainter {
  _PlatformBarPainter({
    required this.formation,
    required this.selectedIndex,
    required this.accent,
    required this.standLabel,
    required this.zoneLabels,
  });

  final List<CoachUnit> formation;
  final int? selectedIndex;
  final Color accent;
  final String standLabel;

  /// [front, middle, rear] zone labels.
  final List<String> zoneLabels;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final total = formation.length;
    if (total == 0 || w <= 0) return;

    const margin = 6.0;
    final usableW = w - margin * 2;
    final unitW = usableW / total;
    final trackY = size.height * 0.58;
    final platformTop = trackY + 5;

    double centreX(int index) =>
        margin + platformFraction(index, total) * usableW;

    // Zone segments on the platform slab, so "stand towards the
    // front" is visible, not just written. Segment boundaries
    // follow coachZone's index thirds (first middle/rear coach),
    // so a coach's fraction marker always lands inside its own
    // zone segment. The selected coach's zone is tinted stronger.
    final selectedZone = selectedIndex == null
        ? null
        : coachZone(selectedIndex!, total);
    var firstMiddle = total;
    var firstRear = total;
    for (var i = 0; i < total; i++) {
      final zone = coachZone(i, total);
      if (zone == CoachZone.middle && firstMiddle == total) firstMiddle = i;
      if (zone == CoachZone.rear && firstRear == total) firstRear = i;
    }
    final boundaries = [0, firstMiddle, firstRear, total];
    for (var z = 0; z < 3; z++) {
      final zone = CoachZone.values[z];
      final left = margin + usableW * boundaries[z] / total;
      final right = margin + usableW * boundaries[z + 1] / total;
      final isSelectedZone = zone == selectedZone;
      canvas.drawRect(
        Rect.fromLTRB(left, platformTop, right, platformTop + 15),
        Paint()
          ..color = isSelectedZone
              ? coachGold.withOpacity(0.55)
              : (z.isEven
                  ? const Color(0xFFCFC8B8)
                  : const Color(0xFFBFB7A4)),
      );
      if (right - left >= 28) {
        _text(
          canvas,
          zoneLabels[z],
          Offset((left + right) / 2, platformTop + 24),
          9.5,
          isSelectedZone ? const Color(0xFF6B5410) : Colors.grey.shade700,
          bold: isSelectedZone,
          canvasWidth: w,
        );
      }
    }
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

    // Train blocks centred on each coach's platform fraction.
    for (var i = 0; i < total; i++) {
      final unit = formation[i];
      final isLoco = unit.kind == CoachKind.locomotive;
      final selected = selectedIndex == i;
      final cx = centreX(i);
      final left = cx - unitW / 2 + 1;
      final right = cx + unitW / 2 - 1;
      final bodyH = isLoco ? 28.0 : 24.0;
      final bodyTop = trackY - bodyH - 4;
      final body = selected
          ? coachGold
          : isLoco
              ? accent
              : unit.isPassengerCoach
                  ? accent.withOpacity(0.82)
                  : accent.withOpacity(0.45);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, bodyTop, right, trackY - 4),
          const Radius.circular(4),
        ),
        Paint()..color = body,
      );
      canvas.drawRect(
        Rect.fromLTRB(left + 2, bodyTop + 4, right - 2, bodyTop + 9),
        Paint()..color = Colors.white.withOpacity(0.75),
      );
      if (unit.letter != null) {
        _text(
          canvas,
          unit.letter!,
          Offset(cx, bodyTop + bodyH / 2 + 5),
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
            ..color = coachGold
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
        // "You stand here" pin under the selected coach, at its
        // platform fraction.
        canvas.drawLine(
          Offset(cx, platformTop + 4),
          Offset(cx, platformTop + 13),
          Paint()
            ..color = const Color(0xFFE5484D)
            ..strokeWidth = 2,
        );
        canvas.drawCircle(
          Offset(cx, platformTop + 17),
          5,
          Paint()..color = const Color(0xFFE5484D),
        );
        canvas.drawCircle(
          Offset(cx, platformTop + 17),
          2,
          Paint()..color = Colors.white,
        );
        _text(
          canvas,
          standLabel,
          Offset(cx, 9),
          10,
          const Color(0xFFB3261E),
          bold: true,
          canvasWidth: w,
        );
      }
    }

    // No end labels here: the direction labels above the strip
    // and the zone labels below the slab already fix the
    // orientation (front left, rear right), and corner labels
    // would collide with the stand marker at the extremes.
  }

  void _text(
    Canvas canvas,
    String text,
    Offset center,
    double fontSize,
    Color color, {
    bool bold = false,
    double canvasWidth = 10000,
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
    // Keep labels (especially the stand marker at the platform
    // extremes) inside the canvas.
    final maxX = math.max(2.0, canvasWidth - tp.width - 2);
    final x = (center.dx - tp.width / 2).clamp(2.0, maxX);
    tp.paint(canvas, Offset(x, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _PlatformBarPainter oldDelegate) =>
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.formation != formation ||
      oldDelegate.accent != accent ||
      oldDelegate.standLabel != standLabel ||
      oldDelegate.zoneLabels != zoneLabels;
}
