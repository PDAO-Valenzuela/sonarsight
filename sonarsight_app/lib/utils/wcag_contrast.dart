import 'dart:math' as math;
import 'dart:ui';

/// WCAG 2.2 contrast helpers (relative luminance + contrast ratio).
class WcagContrast {
  WcagContrast._();

  static const double aaNormal = 4.5;
  static const double aaLarge = 3.0;
  static const double aaaNormal = 7.0;

  static double ratio(Color a, Color b) {
    final l1 = a.computeLuminance();
    final l2 = b.computeLuminance();
    final light = math.max(l1, l2);
    final dark = math.min(l1, l2);
    return (light + 0.05) / (dark + 0.05);
  }

  static bool meetsAa(Color foreground, Color background, {bool large = false}) {
    return ratio(foreground, background) >= (large ? aaLarge : aaNormal);
  }

  static bool meetsAaa(Color foreground, Color background) {
    return ratio(foreground, background) >= aaaNormal;
  }

  /// Pick black-ish or white label text so it stays readable on [fill].
  static Color labelOn(Color fill) {
    const ink = Color(0xFF0A1628);
    final whiteRatio = ratio(const Color(0xFFFFFFFF), fill);
    final inkRatio = ratio(ink, fill);
    return whiteRatio >= inkRatio ? const Color(0xFFFFFFFF) : ink;
  }
}
