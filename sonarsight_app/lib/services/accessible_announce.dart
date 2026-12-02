import 'dart:async';
import 'dart:ui' show PlatformDispatcher, TextDirection;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../utils/app_log.dart';
import '../utils/app_strings.dart';
import 'tts_message_helper.dart';
import 'tts_service.dart';

/// True when TalkBack (Android) or VoiceOver (iOS) explore/navigation is active.
bool isScreenReaderEnabled() {
  return PlatformDispatcher.instance.accessibilityFeatures.accessibleNavigation;
}

/// Stops in-app TTS so a newer action (or leaving the screen) owns the speaker.
Future<void> cancelAccessibleSpeech() async {
  if (TtsOpeningGuard.shouldProtectSpeech()) {
    appLog('[TTS] skip cancel; navigation speech is protected');
    return;
  }
  try {
    await TtsService.instance.stop();
  } catch (_) {}
}

/// Fire-and-forget confirmation after the UI already reflected the user action.
/// Always interrupts any prior prompt.
void speakActionConfirmation(
  String message, {
  BuildContext? context,
}) {
  unawaited(
    speakAccessible(
      message,
      context: context,
      interrupt: true,
    ),
  );
}

/// Cancels stale speech, runs [leave] (pop/push), then announces [message].
///
/// Use for Back / leave flows so the navigation result is immediate and leftover
/// prompts from the previous screen cannot keep talking.
Future<void> leaveThenAnnounce({
  required VoidCallback leave,
  required String message,
  BuildContext? context,
  VoidCallback? beforeLeave,
}) async {
  TtsOpeningGuard.clearSpeechProtection();
  await cancelAccessibleSpeech();
  beforeLeave?.call();
  // Dispose of the leaving screen must not kill this announcement.
  TtsOpeningGuard.protectSpeech();
  leave();
  unawaited(
    speakAccessible(
      message,
      context: context,
      interrupt: false,
    ),
  );
}

Future<void> scrollToTopThenFocus({
  required ScrollController controller,
  FocusNode? headerFocus,
  BuildContext? context,
}) async {
  if (controller.hasClients) {
    final offset = controller.offset;
    if (offset > 0.5) {
      await controller.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    } else {
      controller.jumpTo(0);
    }
  } else if (context != null && context.mounted) {
    // Popup/dialog routes sometimes have no attached clients yet; still try
    // the nearest primary scrollable under this overlay.
    final primary = PrimaryScrollController.maybeOf(context);
    if (primary != null && primary.hasClients && primary.offset > 0.5) {
      await primary.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    }
  }

  // Screen readers: move focus to the popup/header so "Back to top" lands on
  // the start of the overlay, not a leftover control under the dialog.
  if (headerFocus != null) {
    if (!headerFocus.hasFocus) {
      headerFocus.requestFocus();
    } else {
      headerFocus.unfocus();
      await Future<void>.delayed(Duration.zero);
      headerFocus.requestFocus();
    }
  }

  if (context != null && context.mounted) {
    await speakAccessible(
      AppStrings.get('nav_back_to_top_done'),
      context: context,
      interrupt: true,
    );
  }
}

/// Visual SnackBar for sighted users only.
///
/// Skipped when TalkBack/VoiceOver is on so the same text is not announced
/// twice (SnackBar + [speakAccessible] / [announceForScreenReader]).
void showSightedSnackBar(
  BuildContext context,
  String message, {
  Color? backgroundColor,
  Duration duration = const Duration(seconds: 2),
  SnackBarBehavior? behavior,
}) {
  if (!context.mounted || isScreenReaderEnabled()) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: backgroundColor,
      duration: duration,
      behavior: behavior,
    ),
  );
}

/// Sends [message] through the platform screen reader without using in-app TTS.
void announceForScreenReader(String message, {BuildContext? context}) {
  final text = compactTtsMessage(message);
  if (text.isEmpty) return;

  final views = WidgetsBinding.instance.platformDispatcher.views;
  if (context != null && context.mounted) {
    final view = View.maybeOf(context);
    if (view != null) {
      SemanticsService.sendAnnouncement(
        view,
        text,
        Directionality.maybeOf(context) ?? TextDirection.ltr,
        assertiveness: Assertiveness.assertive,
      );
      return;
    }
  }
  if (views.isEmpty) return;

  SemanticsService.sendAnnouncement(
    views.first,
    text,
    TextDirection.ltr,
    assertiveness: Assertiveness.assertive,
  );
}

/// Routes speech to the screen reader when one is active; otherwise uses TTS.
///
/// When [paced] is true (default), long messages are split on sentence
/// boundaries and queued one after another (no artificial silence gaps).
///
/// When a screen reader is on, in-app [TtsService] is stopped (if [interrupt])
/// and the message is announced only via [SemanticsService] so TalkBack/VoiceOver
/// and flutter_tts never talk over each other.
Future<void> speakAccessible(
  String message, {
  BuildContext? context,
  bool interrupt = false,
  bool paced = true,
}) async {
  final text = compactTtsMessage(message);
  if (text.isEmpty) return;

  // Catch-all: drop identical repeats from probe / resume / double nav.
  // Applies even when interrupt is true so the same line is not stop-restarted.
  // Cleared by [TtsOpeningGuard.noteUserInteraction] so deliberate taps/voice
  // can re-speak the same prompt immediately.
  if (TtsOpeningGuard.isRecentIdenticalPhrase(text)) {
    appLog('[TTS] suppressed identical repeat: $text');
    return;
  }
  TtsOpeningGuard.rememberSpoken(text);

  final chunks = paced ? splitSpeechChunks(text) : [text];
  if (chunks.isEmpty) return;

  if (isScreenReaderEnabled()) {
    if (interrupt && TtsService.instance.isSpeaking) {
      TtsOpeningGuard.clearSpeechProtection();
      await TtsService.instance.stop();
    }
    // One assertive announcement with the full text — chunked TalkBack
    // announcements often cancel each other mid-way.
    announceForScreenReader(chunks.join(' '), context: context);
    return;
  }

  // Capture session after optional interrupt-stop so leftover loops from a
  // previous screen abort instead of queuing more sentences on the next page.
  if (interrupt) {
    TtsOpeningGuard.clearSpeechProtection();
    await TtsService.instance.stop();
  }
  final session = TtsService.instance.speakSession;

  for (var i = 0; i < chunks.length; i++) {
    if (TtsService.instance.speakSession != session) {
      appLog('[TTS] accessible aborted (session changed) at chunk ${i + 1}');
      return;
    }
    appLog('[TTS] accessible chunk ${i + 1}/${chunks.length}: ${chunks[i]}');
    await TtsService.instance.speak(
      chunks[i],
      // First chunk already cleared the queue above when interrupt was true.
      interrupt: false,
    );
    if (TtsService.instance.speakSession != session) {
      appLog('[TTS] accessible aborted after chunk ${i + 1}');
      return;
    }
    if (i < chunks.length - 1) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }
}

/// Whether in-app TTS should run (screen reader off and TTS enabled/ready).
bool canUseInAppTts({required bool ttsEnabled, required bool ttsReady}) {
  return !isScreenReaderEnabled() && ttsEnabled && ttsReady;
}
