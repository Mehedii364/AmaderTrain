import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Outcome of a share attempt. `dismissed` means the user closed
/// the share sheet without picking a target — not an error.
enum JourneyShareOutcome { shared, dismissed, failed }

/// Captures the journey share card to a PNG and shares it
/// (v2.0.9 feature A). Uses the share_plus 11 API already used by
/// the train detail screen (`SharePlus.instance.share(ShareParams…)`).
///
/// Every failure path returns [JourneyShareOutcome.failed] instead
/// of throwing, so the UI can fall back to a text share.
class JourneyShareService {
  const JourneyShareService();

  /// Renders the widget behind [boundaryKey] (a [RepaintBoundary])
  /// to PNG bytes at roughly [targetWidth] pixels wide (≈3× for
  /// the 360-wide share card). Returns null when the boundary is
  /// not laid out yet or capture fails.
  Future<Uint8List?> captureBoundary(
    GlobalKey boundaryKey, {
    double targetWidth = 1080,
  }) async {
    try {
      // Make sure the latest card state has been painted.
      await WidgetsBinding.instance.endOfFrame;
      final context = boundaryKey.currentContext;
      if (context == null) return null;
      final renderObject = context.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) return null;
      final width = renderObject.size.width;
      if (width <= 0) return null;
      var pixelRatio = targetWidth / width;
      if (pixelRatio < 1) pixelRatio = 1;
      if (pixelRatio > 4) pixelRatio = 4;
      final image = await renderObject.toImage(pixelRatio: pixelRatio);
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Captures the card, writes it to a temp PNG file and opens the
  /// platform share sheet with the image (plus optional [text]).
  Future<JourneyShareOutcome> shareJourneyCard({
    required GlobalKey boundaryKey,
    required String fileName,
    String? text,
    String? subject,
    Rect? sharePositionOrigin,
  }) async {
    final bytes = await captureBoundary(boundaryKey);
    if (bytes == null) return JourneyShareOutcome.failed;
    try {
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/$fileName');
      await file.writeAsBytes(bytes, flush: true);
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: text,
          subject: subject,
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
      return _outcomeFor(result.status);
    } catch (_) {
      return JourneyShareOutcome.failed;
    }
  }

  /// Plain-text share, used as the fallback when image capture or
  /// image sharing is unavailable.
  Future<JourneyShareOutcome> shareText({
    required String text,
    String? subject,
  }) async {
    try {
      final result = await SharePlus.instance.share(
        ShareParams(text: text, subject: subject),
      );
      return _outcomeFor(result.status);
    } catch (_) {
      return JourneyShareOutcome.failed;
    }
  }

  JourneyShareOutcome _outcomeFor(ShareResultStatus status) =>
      switch (status) {
        ShareResultStatus.success => JourneyShareOutcome.shared,
        ShareResultStatus.dismissed => JourneyShareOutcome.dismissed,
        ShareResultStatus.unavailable => JourneyShareOutcome.failed,
      };
}
