import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/train.dart';
import '../providers/app_state.dart';
import '../services/timetable_pdf_service.dart';

/// "Timetable PDF" button (v2.0.9 feature C). Opens a small sheet
/// with Share PDF (save/send via the share sheet) and Print /
/// preview. The PDF is generated on-device from the bundled data,
/// so it works offline. A generation failure shows a snackbar —
/// never a silent dead button.
class TimetablePdfButton extends StatefulWidget {
  const TimetablePdfButton({super.key, required this.detail});

  final TrainDetail detail;

  @override
  State<TimetablePdfButton> createState() => _TimetablePdfButtonState();
}

class _TimetablePdfButtonState extends State<TimetablePdfButton> {
  bool _busy = false;

  Future<void> _openSheet() async {
    if (_busy) return;
    final strings = context.read<AppState>().strings;
    final action = await showModalBottomSheet<_PdfAction>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.share),
              title: Text(strings.get('pdf_share')),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_PdfAction.share),
            ),
            ListTile(
              leading: const Icon(Icons.print),
              title: Text(strings.get('pdf_print')),
              onTap: () =>
                  Navigator.of(sheetContext).pop(_PdfAction.print),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    await _run(action);
  }

  Future<void> _run(_PdfAction action) async {
    setState(() => _busy = true);
    final appState = context.read<AppState>();
    final strings = appState.strings;
    final language = appState.language;
    const service = TimetablePdfService();
    var failed = false;
    try {
      // The bool result only says whether the user completed the
      // share/print flow; dismissing it is not an error.
      if (action == _PdfAction.share) {
        await service.shareTimetablePdf(
          detail: widget.detail,
          strings: strings,
          language: language,
        );
      } else {
        await service.printTimetablePdf(
          detail: widget.detail,
          strings: strings,
          language: language,
        );
      }
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.get('pdf_failed'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return OutlinedButton.icon(
      onPressed: _busy ? null : _openSheet,
      icon: _busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.picture_as_pdf),
      label: Text(
        _busy ? strings.get('pdf_generating') : strings.get('pdf_timetable'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

enum _PdfAction { share, print }
