/// Pure dim-light / pitch-dark decisions so camera code and tests share one gate.
enum DimLightAction {
  /// Indoor light is fine — do not warn or block.
  none,

  /// A bit dim: advise flash / brighter light, but still allow a solid save.
  advise,

  /// Clearly poor light and weak confidence — refuse the denomination save.
  refuse,
}

/// Live-preview lighting for spoken scan blockers (covered vs too dark).
enum FrameLightKind {
  /// Bright enough to judge focus / run detection.
  ok,

  /// Lens blocked or phone face-down: near-black and nearly flat.
  covered,

  /// Room/scene is too dark to read money (not a covered lens).
  tooDark,
}

class DimLightGate {
  DimLightGate._();

  // Pitch-dark / face-down (must all be true to hard-block capture).
  static const double pitchDarkAvgLuma = 16;
  static const double pitchDarkVisibleRatio = 0.08;
  static const double pitchDarkTopQuarter = 28;

  /// Refuse only when light is clearly poor (was 48 — over-blocked rooms).
  static const double refuseAvgLuma = 34;
  static const double refuseTopQuarter = 44;

  /// Mild dim band: speak advice, still allow a strong save.
  static const double adviseAvgLuma = 42;
  static const double adviseTopQuarter = 54;

  /// Below this confidence, clearly-poor light refuses the save.
  static const double minConfidenceInDim = 0.72;

  /// Hand-over-lens / face-down: almost no light and almost no texture.
  static const double coveredAvgLuma = 14;
  static const double coveredMaxStdDev = 6;

  /// Too dark to scan: overall dim and the bright spots are still weak.
  static const double tooDarkAvgLuma = 30;
  static const double tooDarkTopQuarter = 42;

  /// Very dark even if a small glare bumps the top quarter.
  static const double tooDarkHardAvgLuma = 18;

  static bool isPitchDark({
    required double averageLuma,
    required double visiblePixelRatio,
    required double topQuarterMean,
  }) {
    return averageLuma < pitchDarkAvgLuma &&
        visiblePixelRatio < pitchDarkVisibleRatio &&
        topQuarterMean < pitchDarkTopQuarter;
  }

  /// Separate "camera covered" from "too dark" for live preview frames.
  static FrameLightKind classifyPreview({
    required double averageLuma,
    required double lumaStdDev,
    required double topQuarterMean,
    required bool flashOn,
  }) {
    if (flashOn) return FrameLightKind.ok;

    // Uniform near-black → covered lens / face-down.
    if (averageLuma < coveredAvgLuma && lumaStdDev < coveredMaxStdDev) {
      return FrameLightKind.covered;
    }

    // Dark room with some texture, or very dark overall.
    if ((averageLuma < tooDarkAvgLuma && topQuarterMean < tooDarkTopQuarter) ||
        averageLuma < tooDarkHardAvgLuma) {
      return FrameLightKind.tooDark;
    }

    return FrameLightKind.ok;
  }

  static DimLightAction forScan({
    required double averageLuma,
    required double topQuarterMean,
    required double confidence,
    required bool flashOn,
  }) {
    if (flashOn) return DimLightAction.none;

    final clearlyDim =
        averageLuma < refuseAvgLuma && topQuarterMean < refuseTopQuarter;
    final mildlyDim =
        averageLuma < adviseAvgLuma && topQuarterMean < adviseTopQuarter;

    if (!mildlyDim) return DimLightAction.none;

    if (confidence >= minConfidenceInDim) {
      return DimLightAction.advise;
    }
    if (clearlyDim) return DimLightAction.refuse;
    return DimLightAction.advise;
  }
}
