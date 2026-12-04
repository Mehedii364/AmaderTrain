import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';
import 'live_widgets.dart';

/// The "User-reported — not official" badge. Shown on every live
/// position, speed or delay display, without exception. The dot
/// pulses to signal live data; the text keeps the honesty label.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3D6),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFB98A1C)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LivePulseDot(size: 8),
          const SizedBox(width: 2),
          Flexible(
            child: Text(
              strings.userReportedBadge,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF7A5A00),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
