import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Temporary brightness/contrast treatment for model-accuracy tests.
///
/// [colorMatrix] and [apply] use the same math, so the live camera tint and
/// the bytes sent to the model are the same filter. Exposure is handled by
/// the camera hardware and is already baked into the captured photo.
class CaptureTestFilter {
  static bool isSoftwareNeutral({
    required double brightness,
    required double contrast,
  }) {
    return brightness.abs() < 0.001 && (contrast - 1).abs() < 0.001;
  }

  /// 4x5 color matrix. Brightness is -1..1 (0 = off). Contrast is a
  /// multiplier around 1 (1 = off), pivoted on mid-gray.
  static List<double> colorMatrix({
    required double brightness,
    required double contrast,
  }) {
    final offset = (brightness * 255.0) + (128.0 * (1.0 - contrast));
    return <double>[
      contrast, 0, 0, 0, offset,
      0, contrast, 0, 0, offset,
      0, 0, contrast, 0, offset,
      0, 0, 0, 1, 0,
    ];
  }

  /// Returns a PNG of [encoded] after brightness/contrast. Neutral settings
  /// return [encoded] unchanged.
  static Future<Uint8List> apply(
    Uint8List encoded, {
    required double brightness,
    required double contrast,
  }) async {
    if (isSoftwareNeutral(brightness: brightness, contrast: contrast)) {
      return encoded;
    }

    try {
      final codec = await ui.instantiateImageCodec(encoded);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final width = image.width;
      final height = image.height;
      image.dispose();
      codec.dispose();
      if (byteData == null) return encoded;

      final rgba = Uint8List.fromList(
        byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        ),
      );
      final filtered = _applyBrightnessContrast(<Object>[
        rgba,
        brightness,
        contrast,
      ]);
      final png = await _encodePng(filtered, width, height);
      return png ?? encoded;
    } catch (e) {
      debugPrint('CaptureTestFilter: apply failed: $e');
      return encoded;
    }
  }
}

Uint8List _applyBrightnessContrast(List<Object> args) {
  final rgba = args[0] as Uint8List;
  final brightness = args[1] as double;
  final contrast = args[2] as double;
  final out = Uint8List.fromList(rgba);
  final offset = (brightness * 255.0) + (128.0 * (1.0 - contrast));
  for (var i = 0; i < out.length; i += 4) {
    out[i] = _clampByte(out[i] * contrast + offset);
    out[i + 1] = _clampByte(out[i + 1] * contrast + offset);
    out[i + 2] = _clampByte(out[i + 2] * contrast + offset);
  }
  return out;
}

int _clampByte(double value) {
  if (value <= 0) return 0;
  if (value >= 255) return 255;
  return value.round();
}

Future<Uint8List?> _encodePng(Uint8List rgba, int width, int height) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return Future<Uint8List?>.value(null);
  }
  final completer = Completer<Uint8List?>();
  ui.decodeImageFromPixels(rgba, width, height, ui.PixelFormat.rgba8888, (
    ui.Image image,
  ) async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final png = data?.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      completer.complete(png);
    } catch (_) {
      image.dispose();
      completer.complete(null);
    }
  });
  return completer.future;
}
