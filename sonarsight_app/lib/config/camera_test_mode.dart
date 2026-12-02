/// Camera accuracy-test tools (Test sheet, filters, scan log, Actual chips,
/// and real-time YOLO-style detection boxes with confidence %).
///
/// Build with `--dart-define=CAMERA_TEST_MODE=true` for the testing APK.
/// Default / production builds keep this off (no box clutter).
const bool kCameraAccuracyTestMode = bool.fromEnvironment(
  'CAMERA_TEST_MODE',
  defaultValue: false,
);

/// Model picker (Bills v2 / Bills old / Coin) and the per-model result
/// banner. Only with accuracy-test mode — keeps the normal camera clean.
const bool kCameraModelDevTools = kCameraAccuracyTestMode;
