import 'package:flutter/widgets.dart';

/// Sighted chrome preferences (shortcut bar, etc.).
class AppUiPrefs {
  AppUiPrefs._();

  /// User preference from Accessibility. When on, Back / Home / Go to top
  /// show on every screen; when off, they stay hidden.
  static final ValueNotifier<bool> quickNavAlways = ValueNotifier<bool>(false);

  /// When true, the camera scans on its own once the phone is held still.
  static final ValueNotifier<bool> autoScan = ValueNotifier<bool>(false);

  /// When true, skip the first-time scanning tips overlay on camera open.
  static final ValueNotifier<bool> hideScanTips = ValueNotifier<bool>(false);

  static bool get showQuickNav => showQuickNavFor(null);

  /// Follows the Accessibility "Easy navigation" toggle only.
  static bool showQuickNavFor(BuildContext? context) {
    return quickNavAlways.value;
  }

  static void setQuickNavAlways(bool enabled) {
    if (quickNavAlways.value == enabled) return;
    quickNavAlways.value = enabled;
  }

  /// TalkBack/VoiceOver only: turn Easy navigation on so Back / Home /
  /// Go to top are available. Never auto-enable for sighted users.
  static Future<void> syncQuickNavWithTalkBack({
    Future<void> Function(bool enabled)? persist,
  }) async {
    final talkBackOn = WidgetsBinding
        .instance.platformDispatcher.accessibilityFeatures.accessibleNavigation;
    if (!talkBackOn) return;
    if (quickNavAlways.value) return;
    setQuickNavAlways(true);
    if (persist != null) await persist(true);
  }

  static void setAutoScan(bool enabled) {
    if (autoScan.value == enabled) return;
    autoScan.value = enabled;
  }

  static void setHideScanTips(bool hide) {
    if (hideScanTips.value == hide) return;
    hideScanTips.value = hide;
  }
}
