import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import '../theme/app_theme.dart';
import 'live_widgets.dart';

/// The "User-reported — not official" badge. Shown on every
/// live position, speed or delay display, without exception.
/// The dot pulses to signal live data; the text keeps the
/// honesty label.
///
/// Premium presentation (v2.18.0): theme-aware gold pill — it
/// stays readable in light, dark and premium themes (the old
/// fixed light colours washed out on dark surfaces). Text
/// wraps inside the pill so large font sizes cannot overflow.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key, this.onDark = false});

  /// True on dark photo/map surfaces, where the pill keeps a
  /// deep ground with bright gold text.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    final scheme = Theme.of(context).colorScheme;
    final darkSurface = onDark || scheme.brightness == Brightness.dark;
    final foreground = darkSurface ? AppColors.gold300 : AppColors.gold700;
    final maxWidth = MediaQuery.sizeOf(context).width - 48;
    return Semantics(
      label: strings.userReportedBadge,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth > 0 ? maxWidth : 320),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          gradient: darkSurface
              ? const LinearGradient(
                  colors: [Color(0xFF4A3603), Color(0xFF3A2A02)],
                )
              : const LinearGradient(
                  colors: [Color(0xFFFFF6DB), AppColors.gold100],
                ),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: darkSurface
                ? AppColors.gold500.withValues(alpha: 0.7)
                : AppColors.gold600,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: darkSurface ? 0.3 : 0.12),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LivePulseDot(size: 8),
            const SizedBox(width: 2),
            Flexible(
              child: Text(
                strings.userReportedBadge,
                softWrap: true,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
