import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';

/// Downsampled color frame from the live camera stream (RGBA).
class DownsampledRgbFrame {
  final Uint8List rgba;
  final int width;
  final int height;
  final double sharpnessScore;
  final DateTime capturedAt;

  const DownsampledRgbFrame({
    required this.rgba,
    required this.width,
    required this.height,
    required this.sharpnessScore,
    required this.capturedAt,
  });
}

/// Convert a Camera2/AVFoundation YUV frame to a small **color** RGBA bitmap.
///
/// Full-resolution grey copies were laggy and stripped coin/bill color cues.
DownsampledRgbFrame? downsampleCameraImageToRgba(
  CameraImage image, {
  int maxSide = 320,
}) {
  if (image.planes.isEmpty || image.width <= 0 || image.height <= 0) {
    return null;
  }
  try {
    final srcW = image.width;
    final srcH = image.height;
    final longSide = math.max(srcW, srcH);
    final scale = longSide > maxSide ? (longSide / maxSide).ceil() : 1;
    final dstW = math.max(1, srcW ~/ scale);
    final dstH = math.max(1, srcH ~/ scale);
    final rgba = Uint8List(dstW * dstH * 4);

    final yPlane = image.planes[0];
    final yBytes = yPlane.bytes;
    final yRow = yPlane.bytesPerRow;
    if (yBytes.isEmpty || yRow <= 0) return null;

    final uPlane = image.planes.length > 1 ? image.planes[1] : null;
    final vPlane = image.planes.length > 2 ? image.planes[2] : uPlane;
    final nv21 = image.planes.length == 2;
    var edgeSum = 0.0;
    var edgeSamples = 0;

    for (var dy = 0; dy < dstH; dy++) {
      final sy = math.min(srcH - 1, dy * scale);
      final yRowStart = sy * yRow;
      for (var dx = 0; dx < dstW; dx++) {
        final sx = math.min(srcW - 1, dx * scale);
        final yIndex = yRowStart + sx;
        final yVal = yIndex < yBytes.length ? yBytes[yIndex] : 0;
        var r = yVal;
        var g = yVal;
        var b = yVal;

        if (uPlane != null && vPlane != null) {
          final uvX = sx >> 1;
          final uvY = sy >> 1;
          int u;
          int v;
          if (nv21) {
            final uvRow = uPlane.bytesPerRow;
            final uvPixel = uPlane.bytesPerPixel ?? 2;
            final uvIndex = uvY * uvRow + uvX * uvPixel;
            final uvBytes = uPlane.bytes;
            if (uvIndex + 1 < uvBytes.length) {
              v = uvBytes[uvIndex];
              u = uvBytes[uvIndex + 1];
            } else {
              u = 128;
              v = 128;
            }
          } else {
            final uRow = uPlane.bytesPerRow;
            final vRow = vPlane.bytesPerRow;
            final uPix = uPlane.bytesPerPixel ?? 1;
            final vPix = vPlane.bytesPerPixel ?? 1;
            final uIndex = uvY * uRow + uvX * uPix;
            final vIndex = uvY * vRow + uvX * vPix;
            u = uIndex < uPlane.bytes.length ? uPlane.bytes[uIndex] : 128;
            v = vIndex < vPlane.bytes.length ? vPlane.bytes[vIndex] : 128;
          }
          final c = yVal - 16;
          final d = u - 128;
          final e = v - 128;
          r = ((298 * c + 409 * e + 128) >> 8).clamp(0, 255);
          g = ((298 * c - 100 * d - 208 * e + 128) >> 8).clamp(0, 255);
          b = ((298 * c + 516 * d + 128) >> 8).clamp(0, 255);
        }

        final out = (dy * dstW + dx) * 4;
        rgba[out] = r;
        rgba[out + 1] = g;
        rgba[out + 2] = b;
        rgba[out + 3] = 255;

        if (dx > 0 && dy > 0 && dx + 1 < dstW && dy + 1 < dstH) {
          final left = rgba[out - 4];
          edgeSum += (r - left).abs();
          edgeSamples += 1;
        }
      }
    }

    return DownsampledRgbFrame(
      rgba: rgba,
      width: dstW,
      height: dstH,
      sharpnessScore: edgeSamples == 0 ? 0 : edgeSum / edgeSamples,
      capturedAt: DateTime.now(),
    );
  } catch (_) {
    return null;
  }
}
