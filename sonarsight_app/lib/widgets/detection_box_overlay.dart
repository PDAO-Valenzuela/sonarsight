import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../services/currency_inference_service.dart';
import '../utils/wcag_contrast.dart';

/// YOLO-style bounding boxes + confidence labels for accuracy-test camera.
class DetectionBoxPainter extends CustomPainter {
  final List<CurrencyDetectionBox> boxes;

  /// Uncropped CameraPreview child size (width/height swapped). Used to map
  /// normalized boxes through [previewFit] onto the visible preview.
  final Size? previewContentSize;

  /// Must match the live [CameraPreview] fit (`contain` = full FOV, no zoom crop).
  final BoxFit previewFit;

  const DetectionBoxPainter({
    required this.boxes,
    this.previewContentSize,
    this.previewFit = BoxFit.contain,
  });

  /// Dark fills so white labels stay ≥4.5:1. Bills vs coins stay distinct.
  static Color fillFor(CurrencyDetectionBox box) {
    if (box.source == CurrencyDetectionSource.coin) {
      return switch (box.denomination) {
        1 => const Color(0xFF7E22CE),
        5 => const Color(0xFF9D174D),
        10 => const Color(0xFFC2410C),
        20 => const Color(0xFFA16207),
        _ => const Color(0xFF6B21A8),
      };
    }
    return switch (box.denomination) {
      20 => const Color(0xFF0369A1),
      50 => const Color(0xFF15803D),
      100 => const Color(0xFF4D7C0F),
      200 => const Color(0xFF0E7490),
      500 => const Color(0xFFB45309),
      1000 => const Color(0xFFB91C1C),
      _ => const Color(0xFF1D4ED8),
    };
  }

  static Color colorFor(CurrencyDetectionBox box) => fillFor(box);

  static Color labelColorFor(CurrencyDetectionBox box) =>
      WcagContrast.labelOn(fillFor(box));

  /// Map a 0–1 box onto a fitted viewport (or stretch if no content size).
  static Rect mapNormalizedRect(
    CurrencyDetectionBox box,
    Size viewport, {
    Size? contentSize,
    BoxFit fit = BoxFit.contain,
  }) {
    final norm = Rect.fromLTRB(box.left, box.top, box.right, box.bottom);
    if (viewport.isEmpty) return Rect.zero;
    if (contentSize == null ||
        contentSize.width <= 0 ||
        contentSize.height <= 0) {
      return Rect.fromLTRB(
        norm.left * viewport.width,
        norm.top * viewport.height,
        norm.right * viewport.width,
        norm.bottom * viewport.height,
      );
    }
    // contain = full frame (matches model letterbox FOV); cover = zoomed crop.
    final scale = fit == BoxFit.cover
        ? math.max(
            viewport.width / contentSize.width,
            viewport.height / contentSize.height,
          )
        : math.min(
            viewport.width / contentSize.width,
            viewport.height / contentSize.height,
          );
    final fittedW = contentSize.width * scale;
    final fittedH = contentSize.height * scale;
    final dx = (viewport.width - fittedW) / 2;
    final dy = (viewport.height - fittedH) / 2;
    return Rect.fromLTRB(
      norm.left * fittedW + dx,
      norm.top * fittedH + dy,
      norm.right * fittedW + dx,
      norm.bottom * fittedH + dy,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (boxes.isEmpty || size.isEmpty) return;
    try {
      final clip = Offset.zero & size;
      canvas.save();
      canvas.clipRect(clip);
      for (final raw in boxes) {
        final box = raw.sanitized();
        if (box == null) continue;
        _paintBox(canvas, size, box);
      }
      canvas.restore();
    } catch (_) {
      // Overlay must never crash the camera preview.
    }
  }

  void _paintBox(Canvas canvas, Size size, CurrencyDetectionBox box) {
    final color = fillFor(box);
    var rect = mapNormalizedRect(
      box,
      size,
      contentSize: previewContentSize,
      fit: previewFit,
    );
    rect = Rect.fromLTRB(
      rect.left.clamp(0.0, size.width),
      rect.top.clamp(0.0, size.height),
      rect.right.clamp(0.0, size.width),
      rect.bottom.clamp(0.0, size.height),
    );
    if (rect.width < 2 || rect.height < 2) return;

    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..color = color;
    canvas.drawRect(rect, border);

    final pct = (box.confidence * 100).clamp(0, 100).round();
    final kind = box.source == CurrencyDetectionSource.coin ? 'coin' : 'bill';
    final label = '₱${box.denomination} $pct% $kind';
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: labelColorFor(box),
          fontSize: 13,
          fontWeight: FontWeight.w800,
          height: 1.1,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(24, size.width - 8));

    const padX = 5.0;
    const padY = 2.0;
    final labelWidth = textPainter.width + padX * 2;
    final labelHeight = textPainter.height + padY * 2;
    var labelLeft = rect.left;
    var labelTop = rect.top - labelHeight;
    if (labelTop < 0) labelTop = rect.top;
    if (labelLeft + labelWidth > size.width) {
      labelLeft = (size.width - labelWidth).clamp(0.0, size.width);
    }
    if (labelTop + labelHeight > size.height) {
      labelTop = (size.height - labelHeight).clamp(0.0, size.height);
    }

    final labelRect = Rect.fromLTWH(
      labelLeft,
      labelTop,
      labelWidth,
      labelHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(labelRect, const Radius.circular(3)),
      Paint()..color = color,
    );
    textPainter.paint(canvas, Offset(labelLeft + padX, labelTop + padY));
  }

  @override
  bool shouldRepaint(covariant DetectionBoxPainter oldDelegate) {
    if (oldDelegate.previewContentSize != previewContentSize) return true;
    if (oldDelegate.previewFit != previewFit) return true;
    if (identical(oldDelegate.boxes, boxes)) return false;
    if (oldDelegate.boxes.length != boxes.length) return true;
    for (var i = 0; i < boxes.length; i++) {
      if (!oldDelegate.boxes[i].sameGeometry(boxes[i])) return true;
    }
    return false;
  }
}
