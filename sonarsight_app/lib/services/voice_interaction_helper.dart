import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../database/database_helper.dart';
import '../utils/app_strings.dart';
import 'accessible_announce.dart';
import 'ding_player.dart';
import 'nav_cloud_intent.dart';
import 'settings_intent_service.dart';
import 'tts_service.dart';
import 'voice_command_service.dart';
import 'voice_guide_service.dart';

/// Shared Tap-to-Speak / Hold-to-Speak lifecycle for every voice screen.
///
/// Dual-mode (wired by [HoldToSpeakButton] across all screens):
/// - **Tap** (`onTap`): listen until the user taps stop. Silence must not
///   close the mic.
/// - **Long-press** (`onLongPressStart`): push-to-talk hold mode.
/// - **Release** (`onLongPressEnd` / `onLongPressCancel`): 500ms trailing
///   drain, then stop so the screen can dispatch the accumulated transcript.
///
/// Activation: stop TTS → ding + haptic (spoken "Magsalita na" only on the
/// first session, before the mic opens) → settle → one [listenOnce].
/// Termination: stop recognizer → optional single "Paki-ulit?" via
/// [VoiceCommandService.shouldEmitNoSpeechFeedback].
class VoiceInteractionHelper {
  const VoiceInteractionHelper._();

  static const Duration minNoSpeechWindow = Duration(seconds: 2);

  /// Native listen cap while tap-to-speak is armed. Android Error 7 still
  /// reopens via keep-alive; this must be long so the session does not
  /// ding-reset every 30 seconds.
  static const Duration tapListenFor = Duration(minutes: 5);

  /// Trailing Google STT window after tap-to-stop. Android often delivers the
  /// last word 2–3s after the rest of the sentence. Cap is long so "categories"
  /// is not clipped; [consumeDrainInterrupt] still ends this immediately when
  /// the user taps the mic on again.
  /// Trailing STT window after mic release. Shorter than 1.8s so Home/Wallet
  /// voice feels responsive; long enough for late Android finals.
  static const Duration pttReleaseDrain = Duration(milliseconds: 1100);
  static const Duration _drainPoll = Duration(milliseconds: 60);

  /// True while [runPushToTalkSession] is still inside listenOnce (including
  /// a queued restart). The mic button uses this so a spam-tap starts the
  /// in-flight session again instead of a second overlapping start.
  static bool pttRunInFlight = false;

  /// Bumped on every [runPushToTalkSession] so a previous screen that was
  /// awaiting [Navigator.push] cannot stop the new screen's microphone.
  static int pttGeneration = 0;
  static VoiceCommandService? _activeVoice;

  /// Default silence window for non-PTT listens. PTT tap/hold uses
  /// [VoiceCommandService] keep-alive so the mic stays open until stop.
  static const Duration singleShotPauseFor = Duration(seconds: 8);

  /// True when this STT callback should run a command. While the mic button
  /// is still armed, keep collecting speech (Ipon-style). Dispatch happens
  /// on the deferred final after tap-stop / release.
  static bool shouldDispatchHeardCommand({
    required bool micStillOpen,
    required bool isFinalResult,
  }) {
    if (micStillOpen) return false;
    return isFinalResult;
  }

  /// How long to wait before opening a new native listen during tap-to-speak.
  /// Android often fires `notListening` / Error 7 mid-sentence; calling
  /// `listen()` again immediately cancels in-flight recognition so only the
  /// tail of the next session is heard.
  static Duration keepAliveRestartDelay({
    required DateTime now,
    DateTime? listenStartedAt,
    DateTime? lastRestartAt,
    DateTime? lastVoiceActivityAt,
    DateTime? lastHeardAt,
    bool nativeListenEnded = false,
    bool hasHeardWords = false,
  }) {
    return PttKeepAlivePolicy.delayBeforeRestart(
      now: now,
      listenStartedAt: listenStartedAt,
      lastRestartAt: lastRestartAt,
      lastVoiceActivityAt: lastVoiceActivityAt,
      lastHeardAt: lastHeardAt,
      nativeListenEnded: nativeListenEnded,
      hasHeardWords: hasHeardWords,
    );
  }

  /// Plays Ding + haptic. Speaks "Magsalita na" only when [skipListeningPrompt]
  /// is false (first session, before the microphone opens).
  ///
  /// TTS must finish on the speaker before Ding; a short settle follows so the
  /// mic opens on silence before [listenOnce].
  static Future<void> playListeningThenDing({
    required bool skipListeningPrompt,
    required Future<void> Function() speakListening,
  }) async {
    if (!skipListeningPrompt) {
      // Blocks until native TTS completion callback (awaitCompletion: true).
      await speakListening();
      await DingPlayer.playDing();
      // Give Android time to release TTS/ding audio focus before STT opens;
      // opening too soon often yields Error 7 (no_match) with a dead mic.
      await Future<void>.delayed(const Duration(milliseconds: 450));
      return;
    }
    // Keep-alive / queued restart: do not ding again — that felt like the
    // microphone resetting on rename and other screens.
  }

  /// When the mic has been open for a while with no words, prompt the user
  /// to speak. TTS runs while the native recognizer is down (keep-alive
  /// restart) so it does not steal an in-flight listen.
  static Future<void> maybeSpeakIdleListenPrompt({
    required bool heardWordsThisListen,
    required DateTime? armedAt,
    required DateTime? lastIdlePromptAt,
    required void Function(DateTime at) markIdlePrompt,
  }) async {
    if (heardWordsThisListen) return;
    if (isScreenReaderEnabled()) return;
    if (!TtsService.instance.isEnabled) return;
    final start = armedAt;
    if (start == null) return;
    final now = DateTime.now();
    if (now.difference(start) < const Duration(seconds: 12)) return;
    if (lastIdlePromptAt != null &&
        now.difference(lastIdlePromptAt) < const Duration(seconds: 25)) {
      return;
    }
    markIdlePrompt(now);
    await speakAccessible(
      AppStrings.get('listening_idle_prompt'),
      interrupt: true,
    );
  }

  /// Starts one push-to-talk / hold-to-talk session.
  ///
  /// Does **not** end the session — callers should [endPushToTalkSession] after
  /// [listenOnce] returns (or when the user releases). Returns whether
  /// [listenOnce] reported a successful start.
  static Future<bool> runPushToTalkSession({
    required bool voiceCommandsEnabled,
    required bool Function() isPushToTalkActive,
    required void Function(bool active) setPushToTalkActive,
    required VoiceCommandService voice,
    required Future<void> Function() stopTts,
    required Future<bool> Function() ensureVoiceReady,
    required Future<bool> Function() listenOnce,
    required bool Function() isMounted,
    bool skipListeningPrompt = false,
  }) async {
    if (!voiceCommandsEnabled) {
      return false;
    }
    if (pttRunInFlight) {
      // Home (and other screens) await Navigator.push from inside listenOnce.
      // That leaves this flag true on Rename Categories, so a tap there used
      // to queue a restart on the *old* service and never open the mic.
      debugPrint(
        '[VOICE][PTT] aborting previous in-flight session for takeover',
      );
      VoiceCommandService.abortInFlightDrain();
    }
    final gen = ++pttGeneration;
    _activeVoice = voice;
    pttRunInFlight = true;
    try {
      var started = await _runPushToTalkSessionBody(
        voiceCommandsEnabled: voiceCommandsEnabled,
        isPushToTalkActive: isPushToTalkActive,
        setPushToTalkActive: setPushToTalkActive,
        voice: voice,
        stopTts: stopTts,
        ensureVoiceReady: ensureVoiceReady,
        listenOnce: listenOnce,
        isMounted: isMounted,
        skipListeningPrompt: skipListeningPrompt,
      );
      if (gen != pttGeneration) return started;
      // Restart can be queued after the inner listenOnce loop already exited.
      while (gen == pttGeneration &&
          isMounted() &&
          voice.consumeRestartQueued()) {
        debugPrint('[VOICE][PTT] starting queued session after previous listen');
        started = await _runPushToTalkSessionBody(
          voiceCommandsEnabled: voiceCommandsEnabled,
          isPushToTalkActive: isPushToTalkActive,
          setPushToTalkActive: setPushToTalkActive,
          voice: voice,
          stopTts: stopTts,
          ensureVoiceReady: ensureVoiceReady,
          listenOnce: listenOnce,
          isMounted: isMounted,
          skipListeningPrompt: true,
        );
      }
      return started;
    } finally {
      if (gen == pttGeneration) {
        pttRunInFlight = false;
        if (identical(_activeVoice, voice)) {
          _activeVoice = null;
        }
      }
    }
  }

  static Future<bool> _runPushToTalkSessionBody({
    required bool voiceCommandsEnabled,
    required bool Function() isPushToTalkActive,
    required void Function(bool active) setPushToTalkActive,
    required VoiceCommandService voice,
    required Future<void> Function() stopTts,
    required Future<bool> Function() ensureVoiceReady,
    required Future<bool> Function() listenOnce,
    required bool Function() isMounted,
    required bool skipListeningPrompt,
  }) async {
    // A previous session can leave the armed flag set with no mic. Reset so
    // this press can actually open listening instead of no-op'ing.
    if (isPushToTalkActive()) {
      if (voice.isListening || voice.isSessionActive) {
        return false;
      }
      setPushToTalkActive(false);
      voice.setPushToTalkActive(false);
    }

    await stopTts();
    FocusManager.instance.primaryFocus?.unfocus();
    await DingPlayer.stopAll();
    SettingsIntentService.cancelInFlight();
    NavCloudIntent.cancelInFlight();
    VoiceGuideService.cancelInFlight();
    if (voice.isListening) {
      await voice.stop();
    }

    final ready = await ensureVoiceReady();
    if (!ready) {
      setPushToTalkActive(false);
      voice.setPushToTalkActive(false);
      return false;
    }

    setPushToTalkActive(true);
    // Service must know hold is active before listen starts so Error 7 soft
    // restart and ListenMode.dictation apply for the whole press.
    voice.setPushToTalkActive(true);
    voice.armPushToTalkPress();

    final speakFirstSessionCue = TtsService.instance.isEnabled &&
        !skipListeningPrompt &&
        await DatabaseHelper.instance.consumeListeningVoiceCueIfFirst();

    await playListeningThenDing(
      skipListeningPrompt: !speakFirstSessionCue,
      // Bypass screen speak wrappers so completion is always awaited.
      speakListening: () => speakAccessible(
        AppStrings.get('listening'),
        interrupt: true,
      ),
    );
    // Release ding audio focus before SpeechRecognizer opens the mic.
    await DingPlayer.stopAll();

    if (!isPushToTalkActive() || !isMounted()) {
      voice.setPushToTalkActive(false);
      // User tapped stop during the ding; not a microphone failure.
      return true;
    }

    var started = await listenOnce();
    if (VoiceCommandService.consumeLocaleFallbackNotice() && isMounted()) {
      await speakAccessible(
        AppStrings.get('locale_fallback_english'),
        interrupt: true,
      );
    }
    while (voice.consumeRestartQueued() && isMounted()) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (!isMounted()) break;
      setPushToTalkActive(true);
      voice.setPushToTalkActive(true);
      await maybeSpeakIdleListenPrompt(
        heardWordsThisListen: voice.heardWordsThisListen,
        armedAt: voice.pttArmedAt,
        lastIdlePromptAt: voice.lastIdleListenPromptAt,
        markIdlePrompt: voice.markIdleListenPrompt,
      );
      if (!isPushToTalkActive() || !isMounted()) {
        voice.setPushToTalkActive(false);
        break;
      }
      voice.armPushToTalkPress();
      await playListeningThenDing(
        skipListeningPrompt: true,
        speakListening: () => speakAccessible(
          AppStrings.get('listening'),
          interrupt: true,
        ),
      );
      await DingPlayer.stopAll();
      if (!isPushToTalkActive() || !isMounted()) {
        voice.setPushToTalkActive(false);
        break;
      }
      started = await listenOnce();
    }
    return started;
  }

  /// Ends an active session: drain trailing STT, force-stop, then optional
  /// no-speech feedback.
  ///
  /// Call on finger release / tap-to-stop. The mic stays open for
  /// [pttReleaseDrain] so in-flight finals land in the accumulator, then the
  /// PTT flag is cleared and [stopVoice] runs. After stop, the screen's
  /// [listenOnce] completer returns and dispatches to the AI / command processor.
  static Future<void> endPushToTalkSession({
    required bool wasActive,
    required void Function(bool active) setPushToTalkActive,
    required Future<void> Function() stopVoice,
    required VoiceCommandService voice,
    required bool heardSpeechThisPress,
    required Future<void> Function() speakNoSpeech,
    bool skipNoSpeechFeedback = false,
    VoidCallback? onResetHeardSpeech,
  }) async {
    if (_activeVoice != null && !identical(_activeVoice, voice)) {
      debugPrint('[VOICE][PTT] ignore session end; another screen owns the mic');
      return;
    }
    // Instant UI stop. Kill PTT keep-alive immediately so Android
    // notListening / Error 7 cannot reopen the mic after tap-stop.
    setPushToTalkActive(false);
    if (!voice.tryBeginReleaseEnd()) {
      voice.setPushToTalkActive(false);
      return;
    }
    unawaited(DingPlayer.playStopDing());

    final shouldDrain =
        wasActive || heardSpeechThisPress || voice.isListening || voice.isSessionActive;
    if (shouldDrain) {
      await _waitForReleaseDrain(voice);
    }
    if (!voice.didFinishListenStop) {
      await stopVoice();
    }

    if (!skipNoSpeechFeedback &&
        voice.shouldEmitNoSpeechFeedback(
          heardSpeechThisPress: heardSpeechThisPress,
        ) &&
        voice.tryClaimRepeatPrompt()) {
      await speakNoSpeech();
    }

    onResetHeardSpeech?.call();
  }

  /// Keeps the native recognizer open for trailing STT. Returns early only
  /// when the user taps the mic on again — do not treat a pause as "done"
  /// or the last word is lost.
  static Future<void> _waitForReleaseDrain(VoiceCommandService voice) async {
    final deadline = DateTime.now().add(pttReleaseDrain);
    while (DateTime.now().isBefore(deadline)) {
      if (voice.consumeDrainInterrupt()) return;
      await Future<void>.delayed(_drainPoll);
      if (voice.consumeDrainInterrupt()) return;
    }
  }

  /// Toggle stop if already listening, otherwise start a new session.
  ///
  /// Used by the shared mic button for both tap (single-shot) and long-press
  /// hold entry. Prefer wiring this through [HoldToSpeakButton] only — do not
  /// wrap full screens in gesture detectors (blocks TalkBack / scrolling).
  static Future<void> triggerHoldToTalk({
    required bool Function() isPushToTalkActive,
    required Future<void> Function() stopTts,
    required Future<void> Function() startPushToTalk,
    required bool Function() isListening,
    required Future<void> Function() stopPushToTalk,
  }) async {
    if (isPushToTalkActive() || isListening()) {
      unawaited(DingPlayer.playStopDing());
      await stopPushToTalk();
      return;
    }

    await stopTts();
    await startPushToTalk();
  }

  @Deprecated('Use triggerHoldToTalk — full-screen hold detectors were removed')
  static Future<void> triggerGlobalHoldToTalk({
    required bool Function() isPushToTalkActive,
    required Future<void> Function() stopTts,
    required Future<void> Function() startPushToTalk,
    required bool Function() isListening,
    required ValueNotifier<bool> listeningState,
    required Future<void> Function() stopPushToTalk,
    Duration autoStopTimeout = const Duration(seconds: 8),
  }) {
    return triggerHoldToTalk(
      isPushToTalkActive: isPushToTalkActive,
      stopTts: stopTts,
      startPushToTalk: startPushToTalk,
      isListening: isListening,
      stopPushToTalk: stopPushToTalk,
    );
  }

  static bool shouldEmitNoSpeechFeedback({
    required bool heardSpeechThisPress,
    required bool commandFeedbackGiven,
    required bool listeningSessionStarted,
    required Duration? listeningElapsed,
    required bool heardWordsThisListen,
    bool hasUsableTranscript = false,
  }) {
    if (commandFeedbackGiven) return false;
    if (heardSpeechThisPress || heardWordsThisListen || hasUsableTranscript) {
      return false;
    }
    return true;
  }
}

/// Shared push-to-talk keep-alive timing. Used by [VoiceCommandService] on
/// every screen so Home / Settings / Ipon do not tight-loop `listen()`.
class PttKeepAlivePolicy {
  const PttKeepAlivePolicy._();

  /// Let the dying Android session flush words before a new `listen()`.
  static const Duration settle = Duration(milliseconds: 1200);

  /// Protect the start of an utterance. Many OEMs take ~0.5–1s to actually
  /// start capturing; a restart in that window hears only the tail.
  static const Duration minListenBeforeRestart = Duration(seconds: 5);

  /// Floor between native `listen()` calls so Error 6/7 cannot spin.
  static const Duration restartCooldown = Duration(seconds: 3);

  /// After Android already killed the session (Error 7 / doneNoResult),
  /// reopen quickly. The 5s min-listen window only matters while speech
  /// might still be in flight.
  static const Duration nativeEndedRestart = Duration(milliseconds: 160);
  static const Duration nativeEndedCooldown = Duration(milliseconds: 450);

  /// Cold Error 7 with no words yet — reopen soon, but not so fast that
  /// cancel/listen races (Error 5) brick the recognizer.
  static const Duration coldNativeEndedRestart = Duration(milliseconds: 320);
  static const Duration coldNativeEndedCooldown = Duration(milliseconds: 700);

  /// Extra wait when sound level or recent words say the user is still talking.
  static const Duration speakingHold = Duration(seconds: 2);

  static const Duration voiceQuietWindow = Duration(milliseconds: 800);
  static const Duration heardQuietWindow = Duration(milliseconds: 1500);

  static bool isLikelyStillSpeaking({
    required DateTime now,
    DateTime? lastVoiceActivityAt,
    DateTime? lastHeardAt,
  }) {
    if (lastVoiceActivityAt != null &&
        now.difference(lastVoiceActivityAt) < voiceQuietWindow) {
      return true;
    }
    if (lastHeardAt != null &&
        now.difference(lastHeardAt) < heardQuietWindow) {
      return true;
    }
    return false;
  }

  static Duration delayBeforeRestart({
    required DateTime now,
    DateTime? listenStartedAt,
    DateTime? lastRestartAt,
    DateTime? lastVoiceActivityAt,
    DateTime? lastHeardAt,
    bool nativeListenEnded = false,
    bool hasHeardWords = false,
  }) {
    if (hasHeardWords &&
        isLikelyStillSpeaking(
          now: now,
          lastVoiceActivityAt: lastVoiceActivityAt,
          lastHeardAt: lastHeardAt,
        )) {
      return speakingHold;
    }

    if (nativeListenEnded) {
      final cold = !hasHeardWords;
      var wait = cold ? coldNativeEndedRestart : nativeEndedRestart;
      final cooldown = cold ? coldNativeEndedCooldown : nativeEndedCooldown;
      if (lastRestartAt != null) {
        final since = now.difference(lastRestartAt);
        if (since < cooldown) {
          final left = cooldown - since;
          if (left > wait) wait = left;
        }
      }
      return wait;
    }

    var wait = settle;
    if (listenStartedAt != null) {
      final elapsed = now.difference(listenStartedAt);
      if (elapsed < minListenBeforeRestart) {
        final left = minListenBeforeRestart - elapsed;
        if (left > wait) wait = left;
      }
    }
    if (lastRestartAt != null) {
      final since = now.difference(lastRestartAt);
      if (since < restartCooldown) {
        final left = restartCooldown - since;
        if (left > wait) wait = left;
      }
    }
    return wait;
  }
}

/// High-visibility terminal logs printed AFTER the mic session ends.
class VoiceCommandLog {
  /// No-op kept for call-site compatibility. Live STT no longer prints here —
  /// use [summary] once the mic is off and the spoken reply is known.
  static void heard(String input, {required bool isFinal}) {}

  /// Single end-of-turn debug block: what STT heard, how it was corrected,
  /// how it was routed, and what TTS (or Groq) replied with.
  ///
  /// Call only after push-to-talk stops so the banner is not buried under
  /// microphone logs.
  static void summary({
    required String input,
    String? rawInput,
    required String routeType,
    required String response,
    String? action,
  }) {
    if (!kDebugMode) return;
    final raw = (rawInput ?? VoiceCommandService.lastSessionRaw).trim();
    final heard = raw.isNotEmpty ? raw : input.trim();
    final corrected = VoiceCommandParser.normalize(
      heard.isNotEmpty ? heard : input,
    );
    if (heard.isEmpty && response.trim().isEmpty) return;
    debugPrint('');
    debugPrint(
      '!!!!!!!!!!!!!!!!! [VOICE COMMAND DONE] !!!!!!!!!!!!!!!!!',
    );
    debugPrint('[USER INPUT] : $heard');
    debugPrint('[CORRECTED]  : $corrected');
    debugPrint('[ROUTE TYPE] : $routeType');
    if (action != null && action.trim().isNotEmpty) {
      debugPrint('[ACTION]     : $action');
    }
    if (routeType.toUpperCase() == 'GROQ') {
      debugPrint('[GROQ MODEL] : ${GroqCommandTrace.model ?? '(none)'}');
      debugPrint('[GROQ RAW]   : ${GroqCommandTrace.rawReply ?? '(none)'}');
      debugPrint('[GROQ PARSE] : ${GroqCommandTrace.parsedAction ?? '(none)'}');
    }
    debugPrint('[TTS / REPLY]: ${response.trim()}');
    debugPrint(
      '!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!',
    );
  }

  /// Wallet Check / Groq insight turn — print after the reply is known.
  static void walletAi({
    required String input,
    String? rawInput,
    required String routeType,
    required String response,
    String? action,
    String? factsPreview,
    String? groqModel,
    String? groqRaw,
    List<String> redirectButtons = const [],
    String? awaitingConfirmFor,
  }) {
    if (!kDebugMode) return;
    final heard = (rawInput ?? input).trim();
    final corrected = VoiceCommandParser.normalize(
      heard.isNotEmpty ? heard : input,
    );
    debugPrint('');
    debugPrint(
      '!!!!!!!!!!!!!!!!! [WALLET AI DONE] !!!!!!!!!!!!!!!!!',
    );
    debugPrint('[USER INPUT] : $heard');
    debugPrint('[CORRECTED]  : $corrected');
    debugPrint('[ROUTE TYPE] : $routeType');
    if (action != null && action.trim().isNotEmpty) {
      debugPrint('[ACTION]     : $action');
    }
    if (factsPreview != null && factsPreview.trim().isNotEmpty) {
      final preview = factsPreview.trim();
      debugPrint(
        '[FACTS SENT] : ${preview.length > 420 ? '${preview.substring(0, 420)}…' : preview}',
      );
    }
    if (routeType.toUpperCase().contains('GROQ')) {
      debugPrint('[GROQ MODEL] : ${groqModel ?? '(none)'}');
      debugPrint('[GROQ RAW]   : ${groqRaw ?? '(none)'}');
    }
    debugPrint('[TTS / REPLY]: ${response.trim()}');
    debugPrint(
      '[REDIRECT BTN]: ${redirectButtons.isEmpty ? '(none)' : redirectButtons.join(', ')}',
    );
    if (awaitingConfirmFor != null && awaitingConfirmFor.trim().isNotEmpty) {
      debugPrint('[AWAIT YES/NO]: $awaitingConfirmFor');
    }
    debugPrint(
      '!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!',
    );
  }

  /// Wallet Check redirect button tapped, or its yes/no confirm resolved.
  static void walletAiRedirect({
    required String event,
    required String dest,
    String? title,
  }) {
    if (!kDebugMode) return;
    final label = title == null || title.trim().isEmpty ? dest : '$title ($dest)';
    debugPrint('[WALLET AI REDIRECT] $event: $label');
  }
}
