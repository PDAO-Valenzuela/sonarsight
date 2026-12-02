import 'package:flutter/foundation.dart';

import 'tflite_currency_detector.dart';

/// How to talk about a scan that did not produce a usable amount.
///
/// Box size is a poor distance sensor: coins and partial YOLO crops are
/// small even when the money already fills the preview. Expert 7A is to
/// say money is in view / scan again — not "too far" / "move left".
enum CaptureGuidance {
  none,
  unclear,
  tooClose,
  tooFar,
  moveLeft,
  moveRight,
  moveUp,
  moveDown,
}

/// Kept for tests and older call sites. Does not guess distance or pan.
CaptureGuidance captureGuidanceFromBox({
  required double left,
  required double top,
  required double right,
  required double bottom,
  double frameSize = 640,
}) {
  if (frameSize <= 0) return CaptureGuidance.none;
  final width = right - left;
  final height = bottom - top;
  if (width <= 1 || height <= 1) return CaptureGuidance.none;
  return CaptureGuidance.unclear;
}

/// Which on-device model produced a detection box.
enum CurrencyDetectionSource { bill, coin }

/// Normalized (0–1) YOLO-style detection box for overlays / debugging.
class CurrencyDetectionBox {
  final double left;
  final double top;
  final double right;
  final double bottom;
  final int denomination;
  final double confidence;
  final CurrencyDetectionSource source;

  const CurrencyDetectionBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.denomination,
    required this.confidence,
    required this.source,
  });

  bool get isFiniteGeometry =>
      left.isFinite &&
      top.isFinite &&
      right.isFinite &&
      bottom.isFinite &&
      confidence.isFinite;

  /// Drop inverted / empty / NaN boxes so the overlay cannot paint garbage.
  CurrencyDetectionBox? sanitized() {
    if (!isFiniteGeometry || denomination <= 0) return null;
    final l = left.clamp(0.0, 1.0);
    final t = top.clamp(0.0, 1.0);
    final r = right.clamp(0.0, 1.0);
    final b = bottom.clamp(0.0, 1.0);
    if (r - l < 0.004 || b - t < 0.004) return null;
    return CurrencyDetectionBox(
      left: l,
      top: t,
      right: r,
      bottom: b,
      denomination: denomination,
      confidence: confidence.clamp(0.0, 1.0),
      source: source,
    );
  }

  bool sameGeometry(CurrencyDetectionBox other) {
    return left == other.left &&
        top == other.top &&
        right == other.right &&
        bottom == other.bottom &&
        denomination == other.denomination &&
        confidence == other.confidence &&
        source == other.source;
  }
}

/// One box a model produced (after per-class NMS), whether or not it made the
/// final result. Feeds the dev scan log.
class CurrencyTestBox {
  final String model;

  /// Normalized 0–1 in the scanned frame. Not clamped.
  final CurrencyDetectionBox box;

  /// Null when the box is part of the final result.
  final String? droppedBecause;

  const CurrencyTestBox({
    required this.model,
    required this.box,
    this.droppedBecause,
  });

  bool get isFinal => droppedBecause == null;
}

class CurrencyInferenceResult {
  static const Set<int> supportedDenominations = {
    1,
    5,
    10,
    20,
    50,
    100,
    200,
    500,
    1000,
  };

  final int? denomination;
  final List<int> denominations;
  final double confidence;
  final bool success;
  final String? message;
  final CaptureGuidance guidance;

  /// Per-model guesses from the temporary accuracy test (may be null).
  final String? modelReport;

  /// On-device boxes (normalized 0–1). Empty on cloud / failure-without-boxes.
  final List<CurrencyDetectionBox> boxes;

  /// Every box each model produced, including dropped ones (dev scan log).
  final List<CurrencyTestBox> testBoxes;

  const CurrencyInferenceResult({
    required this.denomination,
    required this.denominations,
    required this.confidence,
    required this.success,
    this.message,
    this.guidance = CaptureGuidance.none,
    this.modelReport,
    this.boxes = const [],
    this.testBoxes = const [],
  });

  const CurrencyInferenceResult.failure(
    this.message, {
    this.guidance = CaptureGuidance.none,
    this.modelReport,
    this.boxes = const [],
    this.testBoxes = const [],
  }) : denomination = null,
       denominations = const [],
       confidence = 0,
       success = false;

  static bool isSupportedDenomination(int value) {
    return supportedDenominations.contains(value);
  }

  static int? normalizeDenomination(dynamic raw) {
    if (raw == null) return null;

    if (raw is int) {
      return isSupportedDenomination(raw) ? raw : null;
    }
    if (raw is num) {
      if (raw.isFinite && raw % 1 == 0) {
        final asInt = raw.toInt();
        return isSupportedDenomination(asInt) ? asInt : null;
      }
      return null;
    }

    final text = raw.toString().toLowerCase().trim();
    if (text.isEmpty) return null;

    const ranked = [1000, 500, 200, 100, 50, 20, 10, 5, 1];
    for (final value in ranked) {
      if (RegExp('(?:^|[^0-9])$value(?:[^0-9]|\$)').hasMatch(text)) {
        return value;
      }
    }

    final digitsOnly = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) return null;
    final parsed = int.tryParse(digitsOnly);
    if (parsed == null) return null;
    return isSupportedDenomination(parsed) ? parsed : null;
  }

  static List<int> normalizeDenominationList(dynamic raw) {
    if (raw is List) {
      final values = <int>[];
      for (final entry in raw) {
        final normalized = normalizeDenomination(entry);
        if (normalized == null) continue;
        if (!isSupportedDenomination(normalized)) continue;
        values.add(normalized);
      }
      return List<int>.unmodifiable(values);
    }
    return const [];
  }

}

/// Runs the on-device bill and coin TFLite models. Fully offline.
class CurrencyInferenceService {
  final TfliteCurrencyDetector _onDevice;

  CurrencyInferenceService({TfliteCurrencyDetector? onDeviceDetector})
    : _onDevice = onDeviceDetector ?? TfliteCurrencyDetector();

  bool get isConfigured => _onDevice.isReady;

  bool get isOnDeviceReady => _onDevice.isReady;

  Future<void> ensureReady() => _onDevice.ensureLoaded();

  /// Model is shared/preloaded — do not close it when leaving Camera.
  void dispose() {}

  Future<CurrencyInferenceResult> sendImage(Uint8List imageBytes) async {
    await _onDevice.ensureLoaded();
    if (_onDevice.isReady) {
      return _onDevice.detect(imageBytes);
    }
    return CurrencyInferenceResult.failure(
      _onDevice.loadError == null
          ? 'On-device model is not ready.'
          : 'On-device model failed to load: ${_onDevice.loadError}',
    );
  }

  Future<CurrencyInferenceResult> sendRgba(
    Uint8List rgba, {
    required int width,
    required int height,
  }) async {
    await _onDevice.ensureLoaded();
    if (_onDevice.isReady) {
      return _onDevice.detectRgba(rgba, width: width, height: height);
    }
    return CurrencyInferenceResult.failure(
      _onDevice.loadError == null
          ? 'On-device model is not ready.'
          : 'On-device model failed to load: ${_onDevice.loadError}',
    );
  }
}
