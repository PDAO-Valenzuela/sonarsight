import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'speech_correction.dart';
import 'voice_interaction_helper.dart';

class VoiceCommandService {
  final SpeechToText _speech = SpeechToText();
  static const int _listenStartMaxAttempts = 3;
  static const Duration _listenRetryDelay = Duration(milliseconds: 300);
  static const Duration _listenHardwareClearDelay = Duration(milliseconds: 300);

  /// Blocks overlapping [Navigator.push]/[Navigator.pop] from STT callbacks.
  static bool _isNavigating = false;
  static Timer? _navigationUnlockTimer;
  static const Duration _navigationCooldown = Duration(milliseconds: 1200);

  /// Pending yes/no confirm for destructive voice actions (e.g. exit app).
  static String? _pendingDestructiveAction;

  /// True while tap-stop is draining trailing STT. The mic button uses this
  /// so a second tap cannot start a new listen before the previous one ends.
  static final ValueNotifier<bool> closingListen = ValueNotifier<bool>(false);
  static VoiceCommandService? _drainOwner;

  /// User tapped the mic on while a previous listen is still closing.
  static void requestRestartAfterDrain() {
    _drainOwner?.queueRestartAndInterruptDrain();
  }

  static bool get isNavigating => _isNavigating;

  static bool get hasPendingDestructiveConfirm =>
      _pendingDestructiveAction != null;

  static String? get pendingDestructiveAction => _pendingDestructiveAction;

  static void requestDestructiveConfirm(String action) {
    _pendingDestructiveAction = action;
  }

  static void clearDestructiveConfirm() {
    _pendingDestructiveAction = null;
  }

  /// Resolves a pending destructive confirm.
  /// Returns `confirmed:<action>`, `cancelled`, `waiting`, or `null` if none.
  static String? resolveDestructiveConfirm(String utterance) {
    if (_pendingDestructiveAction == null) return null;
    if (VoiceCommandParser.isConfirmYesUtterance(utterance)) {
      final action = _pendingDestructiveAction!;
      _pendingDestructiveAction = null;
      return 'confirmed:$action';
    }
    if (VoiceCommandParser.isConfirmNoUtterance(utterance)) {
      _pendingDestructiveAction = null;
      return 'cancelled';
    }
    return 'waiting';
  }

  /// Returns false when a voice-driven route change is already in flight.
  static bool beginGlobalNavigation() {
    if (_isNavigating) return false;
    _isNavigating = true;
    _navigationUnlockTimer?.cancel();
    _navigationUnlockTimer = Timer(_navigationCooldown, () {
      _isNavigating = false;
      _navigationUnlockTimer = null;
    });
    return true;
  }

  static void releaseGlobalNavigationLock() {
    _navigationUnlockTimer?.cancel();
    _navigationUnlockTimer = null;
    _isNavigating = false;
  }

  /// Android cuts the session at [pauseFor] of silence; anything shorter
  /// truncates users who pause mid-sentence.
  static const Duration _minPauseFor = Duration(seconds: 5);

  /// Tap-to-speak / hold stays open until the user stops the button. Huge
  /// pauseFor values are ignored on many Androids and fall back to ~1.5s.
  /// Keep-alive may reopen the mic after that, but never in a tight loop —
  /// see [PttKeepAlivePolicy]. 8s is long enough to think, short enough that
  /// OEMs still honor it. 60s is the common listenFor ceiling.
  static const Duration _pttListenFor = Duration(seconds: 60);
  static const Duration _pttPauseFor = Duration(seconds: 12);

  /// Android SpeechRecognizer.initialize() and locales() have no native
  /// timeout. On some devices they never return, which used to freeze
  /// Mag-report on its loading spinner.
  static const Duration _speechInitTimeout = Duration(seconds: 8);

  /// `error_busy` means the native recognizer still holds the mic, so the
  /// buffer needs a longer settle window than a normal restart.
  static const Duration _busyRecoveryDelay = Duration(milliseconds: 500);

  /// Set by [_handleSpeechError] so the next start waits out the busy mic.
  bool _recognizerBusy = false;

  /// Set when Filipino STT is unavailable and the session retried on en_US.
  static bool _localeFellBackToEnglish = false;

  /// True once after a locale downgrade. Screens speak a short notice.
  static bool consumeLocaleFallbackNotice() {
    if (!_localeFellBackToEnglish) return false;
    _localeFellBackToEnglish = false;
    return true;
  }
  /// Error 12 / network fallback instead of re-selecting the rejected locale.
  bool _localeDowngradedThisListen = false;

  /// Set when a network/server STT error hits while using a Filipino locale so
  /// [listenOnce] can retry once on an installed offline pack (`en_US` / null).
  bool _pendingNetworkLocaleRetry = false;

  /// Incremented on each [_startListening] so late Android callbacks from a
  /// previous session cannot be treated as part of the current one.
  int _activeSessionId = 0;

  /// True while the user is holding Push-to-Talk. Soft Error 6/7 and
  /// premature `notListening` must not kill the outer [listenOnce] session.
  bool _isPushToTalkActive = false;

  /// Guards concurrent soft-restarts after Error 7 / speech timeout.
  bool _holdRestartInFlight = false;
  bool _holdRestartQueued = false;
  int _holdRestartFailCount = 0;
  static const int _maxHoldRestartFails = 4;
  Timer? _holdRestartTimer;
  DateTime? _lastHoldRestartAt;
  DateTime? _lastVoiceActivityAt;
  DateTime? _lastHeardWordsAt;
  DateTime? _pttArmedAt;
  DateTime? _lastIdleListenPromptAt;

  /// True between tap-stop and [stop], so Android `notListening` cannot
  /// reopen the mic after the user already ended the press.
  bool _isReleaseDrainActive = false;
  Completer<void>? _drainInterrupt;
  bool _restartQueued = false;
  bool _drainInterruptRequested = false;

  /// Increments on each Android `listen()` inside one PTT press so a late
  /// result from the previous OEM session is committed instead of wiping the
  /// new live utterance.
  int _holdListenGeneration = 0;

  /// One spoken "please repeat" per listen, shared by screens and the helper.
  bool _repeatPromptClaimed = false;

  /// True after [stop]/[cancel] for this listenOnce, so a trailing
  /// [VoiceInteractionHelper.endPushToTalkSession] cannot reopen drain/TTS.
  bool _didFinishListenStop = false;

  /// Mutex so button-release and the post-listenOnce stop cannot both drain.
  bool _releaseEndInFlight = false;

  /// Prevents overlapping [stop]/[cancel] from screen command handlers.
  bool _stopInFlight = false;

  /// Screens receive one final [onResult] after release / tap-stop / timeout.
  bool _deferredResultEmitted = false;

  /// Final utterances committed during one continuous PTT press. Soft-restarts
  /// append here so [recognizedWordsState] stays a full multi-segment sentence.
  final List<String> _committedSegments = [];

  /// In-flight recognizer text for the current `_speech.listen` session only.
  String _currentLiveUtterance = '';

  /// Callback + durations retained so a hold soft-restart can reopen the mic
  /// without resetting the outer session completer or accumulated transcript.
  FutureOr<void> Function(SpeechRecognitionResult result)? _activeOnResult;
  DateTime? _activeListenOpenedAt;
  Duration _activeListenFor = _pttListenFor;
  Duration _activePauseFor = _pttPauseFor;

  /// False once the current listen session has completed (timeout, error,
  /// result, or explicit stop). Late trailing fragments are discarded.
  bool _isSessionActive = false;
  Timer? _resultDrainTimer;
  /// Window after `notListening`/`done` for Android's trailing transcript chunk.
  static const Duration _resultDrainBuffer =
      VoiceInteractionHelper.pttReleaseDrain;
  bool _isInitialized = false;
  bool _isListenOnceActive = false;
  Completer<void>? _activeListenCompleter;
  int _activeResultCallbacks = 0;
  bool _listenTerminalSignaled = false;
  String? _listenTerminalReason;
  bool _lastListenSessionStartedSuccessfully = false;
  bool _heardWordsThisListen = false;
  String? _localeId;
  List<String> _availableLocaleIds = const [];
  DateTime? _lastListenStartedAt;

  final ValueNotifier<bool> listeningState = ValueNotifier<bool>(false);
  final ValueNotifier<String> recognizedWordsState = ValueNotifier<String>('');
  final ValueNotifier<double> soundLevelState = ValueNotifier<double>(0);

  void _log(String message) {
    debugPrint('[VOICE][Service] $message');
  }

  bool get isListening => _speech.isListening;
  bool get isPushToTalkActive => _isPushToTalkActive;
  bool get heardWordsThisListen => _heardWordsThisListen;
  String get lastRecognizedWords => recognizedWordsState.value.trim();

  /// Raw STT from the most recent listen on any screen. Debug summaries use
  /// this as [USER INPUT] even when a caller already passed a normalized form.
  static String lastSessionRaw = '';
  bool get lastListenSessionStartedSuccessfully =>
      _lastListenSessionStartedSuccessfully;
  String? get lastListenTerminalReason => _listenTerminalReason;

  /// Syncs hold-to-talk state from [VoiceInteractionHelper] / screens so
  /// Error 7 and silence endpoints can soft-restart instead of ending early.
  void setPushToTalkActive(bool active) {
    _isPushToTalkActive = active;
    if (!active) {
      _cancelHoldRestart();
      _holdRestartQueued = false;
      _holdRestartFailCount = 0;
      _pttArmedAt = null;
      _lastIdleListenPromptAt = null;
    }
    _log('push-to-talk active=$active');
  }

  /// User released / tapped stop. Keep collecting trailing STT, but do not
  /// start another Android listen.
  void beginReleaseDrain() {
    _isPushToTalkActive = false;
    _cancelHoldRestart();
    _isReleaseDrainActive = true;
    _drainInterruptRequested = false;
    _restartQueued = false;
    _drainInterrupt = Completer<void>();
    _drainOwner = this;
    closingListen.value = true;
    _log('release drain started; PTT keep-alive off');
  }

  void queueRestartAndInterruptDrain() {
    _restartQueued = true;
    _interruptDrainGate();
    _log('restart queued; release drain interrupted');
  }

  /// End the previous screen's drain without reopening that screen's mic.
  void interruptDrainWithoutRestart() {
    _restartQueued = false;
    _interruptDrainGate();
    _log('release drain interrupted; no restart');
  }

  void _interruptDrainGate() {
    _drainInterruptRequested = true;
    closingListen.value = false;
    final gate = _drainInterrupt;
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
  }

  static void abortInFlightDrain() {
    _drainOwner?.interruptDrainWithoutRestart();
  }

  bool get isRestartQueued => _restartQueued;

  bool consumeRestartQueued() {
    final queued = _restartQueued;
    _restartQueued = false;
    return queued;
  }

  bool consumeDrainInterrupt() {
    if (!_drainInterruptRequested) return false;
    _drainInterruptRequested = false;
    return true;
  }

  /// First release/stop for this press wins. A second call from the
  /// post-[listenOnce] trailing stop is a no-op.
  bool tryBeginReleaseEnd() {
    if (_didFinishListenStop || _releaseEndInFlight) {
      _log('release end already in progress or finished');
      return false;
    }
    _releaseEndInFlight = true;
    beginReleaseDrain();
    return true;
  }

  bool get didFinishListenStop => _didFinishListenStop;

  bool get isSessionActive => _isSessionActive;

  bool get isReleaseDrainActive => _isReleaseDrainActive;

  /// New tap-to-speak press. Clears the previous stop flags so an accidental
  /// open-then-close can still say "Paki-ulit?" and cannot inherit the last
  /// command's transcript.
  void armPushToTalkPress() {
    _didFinishListenStop = false;
    _releaseEndInFlight = false;
    _isReleaseDrainActive = false;
    closingListen.value = false;
    _repeatPromptClaimed = false;
    _heardWordsThisListen = false;
    _lastListenSessionStartedSuccessfully = false;
    _deferredResultEmitted = false;
    _holdRestartFailCount = 0;
    _holdRestartQueued = false;
    _committedSegments.clear();
    _currentLiveUtterance = '';
    recognizedWordsState.value = '';
    lastSessionRaw = '';
    _pttArmedAt ??= DateTime.now();
    _cancelHoldRestart();
    _log('armed new PTT press');
  }

  DateTime? get pttArmedAt => _pttArmedAt;

  DateTime? get lastIdleListenPromptAt => _lastIdleListenPromptAt;

  void markIdleListenPrompt(DateTime at) => _lastIdleListenPromptAt = at;

  /// First caller wins so "unclear" and "didn't hear" cannot both speak.
  bool tryClaimRepeatPrompt() {
    if (_repeatPromptClaimed) return false;
    _repeatPromptClaimed = true;
    return true;
  }

  bool get lastListenEndedWithoutSpeech {
    if (_heardWordsThisListen) return false;
    final reason = (_listenTerminalReason ?? '').toLowerCase();
    return reason.contains('speech_timeout') ||
        reason.contains('error_no_match') ||
        reason.contains('no_match') ||
        reason.contains('timeout');
  }

  Duration? get elapsedSinceLastListenStart => _lastListenStartedAt == null
      ? null
      : DateTime.now().difference(_lastListenStartedAt!);

  bool shouldEmitNoSpeechFeedback({
    required bool heardSpeechThisPress,
    bool commandFeedbackGiven = false,
    bool sessionStartedOverride = false,
  }) {
    return VoiceInteractionHelper.shouldEmitNoSpeechFeedback(
      heardSpeechThisPress: heardSpeechThisPress,
      commandFeedbackGiven: commandFeedbackGiven,
      listeningSessionStarted:
          lastListenSessionStartedSuccessfully || sessionStartedOverride,
      listeningElapsed: elapsedSinceLastListenStart,
      heardWordsThisListen: heardWordsThisListen,
      hasUsableTranscript: hasUsableTranscript,
    );
  }

  /// True when this listen produced enough text to treat as a command, not
  /// silence, TTS bleed, or a one-syllable puff of noise.
  bool get hasUsableTranscript {
    final stitched = lastRecognizedWords.trim();
    final raw = lastSessionRaw.trim();
    final best = stitched.length >= raw.length ? stitched : raw;
    return isUsableCommandText(best);
  }

  static final RegExp _heardGuardNoise = RegExp(r'[^a-z0-9\s]');

  static const Set<String> _ignorableHeard = {
    'na',
    'ah',
    'uh',
    'um',
    'hmm',
    'ha',
    'magsalita',
    'magsalita na',
    'tap to stop',
    'listening tap to stop',
    'listening now tap to stop',
    'now tap to stop',
    'listening now',
    'listening',
  };

  static String normalizeHeardGuard(String words) {
    return words.toLowerCase().replaceAll(_heardGuardNoise, '').trim();
  }

  /// TTS bleed ("Magsalita na" → "na") and empty/noise fragments.
  static bool isIgnorableHeardText(String words) {
    final lower = normalizeHeardGuard(words);
    if (lower.isEmpty) return true;
    return _ignorableHeard.contains(lower);
  }

  static bool isUsableCommandText(String words) {
    if (isIgnorableHeardText(words)) return false;
    final letters = normalizeHeardGuard(words).replaceAll(RegExp(r'\s'), '');
    return letters.length >= 3;
  }

  Future<bool> initialize({
    Future<void> Function(PermissionStatus status)? onPermissionExplain,
    Future<bool> Function(PermissionStatus status)? onPermissionRationale,
    Future<void> Function(PermissionStatus status)? onPermissionStatusChanged,
  }) async {
    _log('initialize requested');
    final micStatus = await _ensureMicrophonePermission(
      onPermissionExplain: onPermissionExplain,
      onPermissionRationale: onPermissionRationale,
      onPermissionStatusChanged: onPermissionStatusChanged,
    );
    _log('microphone permission status=$micStatus');
    if (!micStatus.isGranted) {
      _isInitialized = false;
      listeningState.value = false;
      _log('initialize aborted because microphone permission is not granted');
      return false;
    }

    if (_isInitialized) {
      _log('initialize skipped because service is already initialized');
      return true;
    }

    try {
      _isInitialized = await _speech
          .initialize(
            onStatus: _handleStatus,
            onError: _handleSpeechError,
            debugLogging: kDebugMode,
          )
          .timeout(_speechInitTimeout);
    } on TimeoutException {
      _log('initialize timed out waiting for speech recognizer');
      listeningState.value = false;
      return false;
    }

    if (_isInitialized) {
      try {
        final locales = await _speech.locales().timeout(_speechInitTimeout);
        _availableLocaleIds = locales.map((locale) => locale.localeId).toList();
      } on TimeoutException {
        _log('locales() timed out; using device default locale');
        _availableLocaleIds = const <String>[];
      }
      _localeId = _resolveCurrentLocale(_availableLocaleIds);
      _log('STT Available Locales on Device: $_availableLocaleIds');
      _log(
        'initialize succeeded; locale=${_localeId ?? 'device default'} '
        'locales=${_availableLocaleIds.length}',
      );
      return true;
    }

    listeningState.value = false;
    _log('initialize failed');
    return false;
  }

  Future<PermissionStatus> _ensureMicrophonePermission({
    Future<void> Function(PermissionStatus status)? onPermissionExplain,
    Future<bool> Function(PermissionStatus status)? onPermissionRationale,
    Future<void> Function(PermissionStatus status)? onPermissionStatusChanged,
  }) async {
    var micStatus = await Permission.microphone.status;
    if (onPermissionStatusChanged != null) {
      await onPermissionStatusChanged(micStatus);
    }
    if (micStatus.isGranted) return micStatus;

    final isBlockedBeforeRequest =
        micStatus.isPermanentlyDenied || micStatus.isRestricted;
    if (isBlockedBeforeRequest) {
      if (onPermissionExplain != null) {
        await onPermissionExplain(micStatus);
      }
      return micStatus;
    }

    if (onPermissionRationale != null) {
      final shouldContinueRequest = await onPermissionRationale(micStatus);
      if (!shouldContinueRequest) {
        return micStatus;
      }
    }

    micStatus = await Permission.microphone.request();
    if (onPermissionStatusChanged != null) {
      await onPermissionStatusChanged(micStatus);
    }
    if (micStatus.isGranted) return micStatus;

    if (onPermissionExplain != null) {
      await onPermissionExplain(micStatus);
    }
    return micStatus;
  }

  void _handleStatus(String status) {
    final normalized = status.toLowerCase();
    _log('status callback: $status');
    if (normalized.contains('notlistening') ||
        normalized.contains('done') ||
        normalized.contains('stopped')) {
      if (_isReleaseDrainActive) {
        _log('status=$status during release drain; not restarting');
        listeningState.value = false;
        return;
      }
      // Continuous PTT: Android often emits notListening alongside Error 6/7.
      // Keep the outer session alive and reopen the mic until finger release.
      if (_shouldSoftKeepAliveHoldSession()) {
        _log(
          'status=$status during PTT hold; keeping session alive '
          '(delayed keep-alive, not an immediate restart)',
        );
        listeningState.value = true;
        _scheduleHoldRestart('status=$status');
        return;
      }
      listeningState.value = false;
      unawaited(_completeActiveListenSession('status=$status'));
      return;
    }

    if (normalized.contains('listening')) {
      listeningState.value = true;
    }
  }

  void _handleSpeechError(SpeechRecognitionError error) {
    _log('speech error: ${error.errorMsg} permanent=${error.permanent}');
    final message = error.errorMsg.toLowerCase();
    final isLanguageError = _isLanguageSpeechError(message);
    if (isLanguageError) {
      // Capture before downgrade mutates `_localeId` away from fil/tl.
      final shouldRetryWithFallback = _isFilipinoLocale(_localeId) ||
          (_localeId != null &&
              _normalizeLocaleCode(_localeId!) != 'en_us');
      _downgradeLocaleAfterUnsupportedLanguage();
      if (shouldRetryWithFallback) {
        // Same outer listenOnce retry path used for offline network Error 2.
        _pendingNetworkLocaleRetry = true;
      }
    } else if (_isNetworkSpeechError(message) &&
        _isFilipinoLocale(_localeId)) {
      // Offline devices often fail cloud `fil_PH` with error_network / code 2.
      // Downgrade to an installed offline pack and ask listenOnce to retry.
      _log(
        'network STT error while using Filipino locale '
        '(${_localeId ?? 'device default'}); downgrading for offline retry',
      );
      _downgradeLocaleAfterUnsupportedLanguage();
      _pendingNetworkLocaleRetry = true;
    }
    if (message.contains('busy') || message.contains('error_client')) {
      _recognizerBusy = true;
    }

    // Soft-ignore Error 7 (no_match) and Error 6 (speech_timeout) while holding.
    final isSoftHoldError =
        message.contains('no_match') || message.contains('timeout');
    if (_isReleaseDrainActive && (isSoftHoldError || isLanguageError)) {
      _log('ignoring ${error.errorMsg} during release drain');
      return;
    }
    if (isLanguageError && _shouldSoftKeepAliveHoldSession()) {
      _log(
        'language unavailable during PTT; downgraded locale and '
        'scheduling one keep-alive reopen',
      );
      listeningState.value = true;
      _scheduleHoldRestart(
        'error=${error.errorMsg}',
        forceDelay: const Duration(milliseconds: 500),
      );
      return;
    }
    if (isSoftHoldError && _shouldSoftKeepAliveHoldSession()) {
      _log(
        'soft-ignoring ${error.errorMsg} during PTT hold; '
        'scheduling delayed keep-alive',
      );
      listeningState.value = true;
      _scheduleHoldRestart('error=${error.errorMsg}');
      return;
    }

    listeningState.value = false;
    unawaited(_completeActiveListenSession('error=${error.errorMsg}'));
  }

  bool _isLanguageSpeechError(String message) {
    return message.contains('language_unavailable') ||
        message.contains('language_not_supported') ||
        message.contains('error_language') ||
        message.contains('error_12') ||
        RegExp(r'\berror[\s_]*12\b').hasMatch(message);
  }

  bool _shouldSoftKeepAliveHoldSession() {
    return _isPushToTalkActive &&
        !_isReleaseDrainActive &&
        _isSessionActive &&
        !_listenTerminalSignaled &&
        (_activeListenCompleter != null &&
            !(_activeListenCompleter!.isCompleted));
  }

  void _cancelHoldRestart() {
    _holdRestartTimer?.cancel();
    _holdRestartTimer = null;
    _holdRestartInFlight = false;
    _holdRestartQueued = false;
  }

  /// Android Error 7 / doneNoResult already closed the native mic. Waiting out
  /// the 5s "don't cut speech" window leaves hold-to-speak dead.
  static bool _isNativeListenEndedReason(String reason) {
    final text = reason.toLowerCase();
    return text.contains('timeout') ||
        text.contains('notlistening') ||
        text.contains('done') ||
        text.contains('no_match') ||
        text.contains('no_speech') ||
        text.contains('error_');
  }

  void _noteSoundLevel(double level) {
    soundLevelState.value = level;
    if (level >= 1.0) {
      _lastVoiceActivityAt = DateTime.now();
    }
  }

  void _scheduleHoldRestart(
    String reason, {
    Duration? forceDelay,
  }) {
    if (!_shouldSoftKeepAliveHoldSession()) return;
    if (_holdRestartInFlight) {
      // Never drop a reopen request while cancel/listen is mid-flight —
      // that left the UI "on" with a dead mic.
      _holdRestartQueued = true;
      _log('PTT keep-alive queued until in-flight reopen finishes ($reason)');
      return;
    }
    if (_holdRestartFailCount >= _maxHoldRestartFails) {
      _log(
        'PTT keep-alive circuit open after $_holdRestartFailCount fails; '
        'ending session ($reason)',
      );
      unawaited(_abortKeepAliveLoop(reason));
      return;
    }
    final nativeEnded = _isNativeListenEndedReason(reason);
    var delay = forceDelay ??
        VoiceInteractionHelper.keepAliveRestartDelay(
          now: DateTime.now(),
          listenStartedAt: _lastListenStartedAt,
          lastRestartAt: _lastHoldRestartAt,
          lastVoiceActivityAt: _lastVoiceActivityAt,
          lastHeardAt: _lastHeardWordsAt,
          nativeListenEnded: nativeEnded,
          hasHeardWords: _heardWordsThisListen,
        );
    // Back off after failed reopen attempts so we cannot spin cancel/listen.
    if (_holdRestartFailCount > 0) {
      final backoffMs = (400 * (1 << (_holdRestartFailCount - 1))).clamp(
        400,
        2500,
      );
      final backoff = Duration(milliseconds: backoffMs);
      if (backoff > delay) delay = backoff;
    }
    if (_holdRestartTimer != null && _holdRestartTimer!.isActive) {
      if (nativeEnded && !_heardWordsThisListen && forceDelay == null) {
        _holdRestartTimer!.cancel();
        _holdRestartTimer = null;
        _log('PTT keep-alive replaced with faster reopen after $reason');
      } else {
        _log('PTT keep-alive already pending; ignoring $reason');
        return;
      }
    }
    _log(
      'PTT keep-alive in ${delay.inMilliseconds}ms after $reason '
      '(fails=$_holdRestartFailCount)',
    );
    _holdRestartTimer = Timer(delay, () {
      _holdRestartTimer = null;
      unawaited(_restartListenDuringHold(reason: reason));
    });
  }

  /// Ends a stuck keep-alive death spiral so the next tap can open a clean mic.
  Future<void> _abortKeepAliveLoop(String reason) async {
    _cancelHoldRestart();
    _holdRestartFailCount = 0;
    listeningState.value = false;
    try {
      if (_speech.isListening) {
        await _speech.cancel();
      }
    } catch (_) {}
    _log('PTT keep-alive aborted: $reason');
    // Complete the outer listenOnce so the button UI can reset.
    await _completeActiveListenSession('explicit stop: keep-alive abort');
  }

  /// Reopens the mic after a soft Error 6/7 without completing [listenOnce].
  Future<void> _restartListenDuringHold({required String reason}) async {
    if (_holdRestartInFlight) {
      _holdRestartQueued = true;
      return;
    }
    _holdRestartInFlight = true;
    var needsRetry = false;
    var opened = false;
    try {
      if (!_shouldSoftKeepAliveHoldSession()) return;
      final onResult = _activeOnResult;
      if (onResult == null) return;

      if (_recognizerBusy) {
        await Future<void>.delayed(_busyRecoveryDelay);
        if (!_shouldSoftKeepAliveHoldSession()) return;
      }

      // After Error 7 / notListening the plugin can still report isListening
      // while the native mic is already dead. Settle longer than the old 80ms
      // cancel loop — that hammer caused Error 5 and a permanently busy mic.
      if (_speech.isListening) {
        if (_isNativeListenEndedReason(reason) || !_heardWordsThisListen) {
          _log('PTT keep-alive cancel-before-reopen ($reason)');
          try {
            await _speech.cancel();
          } catch (_) {}
          await Future<void>.delayed(const Duration(milliseconds: 280));
          if (!_shouldSoftKeepAliveHoldSession()) return;
        } else {
          listeningState.value = true;
          _log(
            'PTT keep-alive deferred; native mic still listening ($reason)',
          );
          needsRetry = true;
          return;
        }
      }

      if (_heardWordsThisListen &&
          PttKeepAlivePolicy.isLikelyStillSpeaking(
            now: DateTime.now(),
            lastVoiceActivityAt: _lastVoiceActivityAt,
            lastHeardAt: _lastHeardWordsAt,
          )) {
        _log('PTT keep-alive deferred; still receiving speech ($reason)');
        needsRetry = true;
        return;
      }

      // Never speak idle prompts inside keep-alive — TTS is heard as "user
      // speech" and also steals audio focus (Error 7 / language thrash).
      _log('PTT keep-alive listen after $reason');
      _commitLiveSegment();
      _currentLiveUtterance = '';
      _publishStitchedTranscript();
      _holdListenGeneration++;
      final generation = _holdListenGeneration;
      final started = await _speech.listen(
        onResult: (result) => _dispatchActiveListenResult(
          result,
          sessionId: _activeSessionId,
          generation: generation,
        ),
        onSoundLevelChange: _noteSoundLevel,
        localeId: _localeId,
        listenFor: _activeListenFor,
        pauseFor: _activePauseFor,
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.dictation,
          autoPunctuation: false,
          enableHapticFeedback: false,
        ),
      );
      // Plugin may return false even after native "listening" if a cancel
      // raced. Prefer the live status over the Future alone.
      opened = started == true || _speech.isListening;
      if (opened) {
        _lastHoldRestartAt = DateTime.now();
        _lastListenStartedAt = _lastHoldRestartAt;
        listeningState.value = true;
        _recognizerBusy = false;
        _holdRestartFailCount = 0;
      } else {
        _log('PTT keep-alive listen() returned false');
        _holdRestartFailCount++;
        needsRetry = true;
      }
    } catch (e) {
      _log('PTT keep-alive failed: $e');
      _holdRestartFailCount++;
      needsRetry = true;
      if (_shouldSoftKeepAliveHoldSession()) {
        listeningState.value = true;
      }
    } finally {
      _holdRestartInFlight = false;
      if (_holdRestartQueued) {
        _holdRestartQueued = false;
        needsRetry = true;
      }
    }
    if (needsRetry && !opened && _shouldSoftKeepAliveHoldSession()) {
      _scheduleHoldRestart('retry: $reason');
    } else if (needsRetry && opened && _shouldSoftKeepAliveHoldSession()) {
      // Queued status arrived while we were successfully opening — ignore.
    }
  }

  /// Android `SpeechRecognizer` network failures: `error_network` (code 2),
  /// `error_server`, and numeric/"error 2" variants from some OEM builds.
  bool _isNetworkSpeechError(String message) {
    final normalized = message.toLowerCase().trim();
    return normalized.contains('error_network') ||
        normalized.contains('error_server') ||
        normalized.contains('network') ||
        normalized.contains('server') ||
        normalized == '2' ||
        normalized.contains('error_2') ||
        RegExp(r'\berror[\s_]*2\b').hasMatch(normalized);
  }

  bool _isFilipinoLocale(String? localeId) {
    if (localeId == null) return false;
    final normalized = _normalizeLocaleCode(localeId);
    return normalized.startsWith('fil') ||
        normalized.startsWith('tl') ||
        normalized.startsWith('tgl');
  }

  Future<void> _completeActiveListenSession(String reason) async {
    final completer = _activeListenCompleter;
    if (completer == null || completer.isCompleted) return;

    final normalizedReason = reason.toLowerCase();
    final isExplicitStop =
        normalizedReason.contains('explicit stop') ||
        normalizedReason.contains('explicit cancellation');

    // Finger still down / tap-to-speak still armed: never end the outer
    // listenOnce. Android timeout and silence must reopen the mic.
    // Language errors must NOT loop forever on the same locale — they are
    // handled in [_handleSpeechError] with a downgrade + one reopen.
    final blockedReason = reason.toLowerCase();
    final languageBlocked = _isLanguageSpeechError(blockedReason);
    if (!isExplicitStop &&
        !languageBlocked &&
        !_isReleaseDrainActive &&
        _isPushToTalkActive &&
        _isSessionActive &&
        !completer.isCompleted) {
      _listenTerminalSignaled = false;
      _listenTerminalReason = null;
      _cancelResultDrain();
      _log('PTT still active; not completing listen ($reason)');
      listeningState.value = true;
      _scheduleHoldRestart('complete-blocked: $reason');
      return;
    }
    if (!isExplicitStop &&
        languageBlocked &&
        _shouldSoftKeepAliveHoldSession() &&
        !completer.isCompleted) {
      // Already downgraded in the error handler; one reopen only.
      _listenTerminalSignaled = false;
      _listenTerminalReason = null;
      _cancelResultDrain();
      listeningState.value = true;
      _scheduleHoldRestart(
        'complete-blocked-language: $reason',
        forceDelay: const Duration(milliseconds: 600),
      );
      return;
    }

    if (_isReleaseDrainActive && !isExplicitStop) {
      _log('release drain; not completing listen ($reason)');
      return;
    }

    if (isExplicitStop) {
      _cancelResultDrain();
      _listenTerminalSignaled = true;
      _listenTerminalReason ??= reason;
      await _finishListenSession(completer, _listenTerminalReason ?? reason);
      return;
    }

    _listenTerminalSignaled = true;
    _listenTerminalReason ??= reason;
    if (_activeResultCallbacks > 0) return;

    if (!_heardWordsThisListen && _shouldDrainPendingResults(reason)) {
      if (_resultDrainTimer != null) return;
      _log(
        'draining pending STT results for ${_resultDrainBuffer.inMilliseconds}ms',
      );
      _resultDrainTimer = Timer(_resultDrainBuffer, () {
        _resultDrainTimer = null;
        _finalizeListenSessionAfterDrain();
      });
      return;
    }

    _cancelResultDrain();
    await _finishListenSession(completer, _listenTerminalReason ?? reason);
  }

  bool _shouldDrainPendingResults(String reason) {
    final lower = reason.toLowerCase();
    return lower.contains('done') ||
        lower.contains('notlistening') ||
        lower.contains('stopped') ||
        lower.contains('speech_timeout') ||
        lower.contains('no_match') ||
        (lower.contains('error') && lower.contains('timeout'));
  }

  void _cancelResultDrain() {
    _resultDrainTimer?.cancel();
    _resultDrainTimer = null;
  }

  void _finalizeListenSessionAfterDrain() {
    final completer = _activeListenCompleter;
    if (completer == null || completer.isCompleted) return;
    if (_activeResultCallbacks > 0) return;
    if (_heardWordsThisListen) {
      _listenTerminalReason = 'drained transcript';
    }
    unawaited(
      _finishListenSession(completer, _listenTerminalReason ?? 'drained'),
    );
  }

  Future<void> _finishListenSession(
    Completer<void> completer,
    String reason,
  ) async {
    if (completer.isCompleted) return;
    if (!_pendingNetworkLocaleRetry) {
      await _emitDeferredFinalResult();
    }
    _deactivateListenSession();
    _log('listen session completed: $reason');
    if (!completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> _emitDeferredFinalResult() async {
    if (_deferredResultEmitted) return;
    _deferredResultEmitted = true;
    _commitLiveSegment();
    _publishStitchedTranscript();
    final onResult = _activeOnResult;
    if (onResult == null) return;
    final words = lastRecognizedWords;
    if (isIgnorableHeardText(words)) {
      _log('skipping deferred junk result: "$words"');
      return;
    }
    _log('dispatching deferred final result: "$words"');
    await onResult(
      SpeechRecognitionResult(
        [SpeechRecognitionWords(words, null, 1.0)],
        true,
      ),
    );
  }

  void _deactivateListenSession() {
    _isSessionActive = false;
  }

  /// Adds [_currentLiveUtterance] to [_committedSegments] if it is new text.
  /// Exact duplicates of the last segment are skipped. A longer extension of
  /// the last segment replaces it (same-session growth after a premature final).
  void _commitLiveSegment() {
    final live = _currentLiveUtterance.trim();
    if (live.isEmpty) return;

    if (_committedSegments.isEmpty) {
      _committedSegments.add(live);
      return;
    }

    final last = _committedSegments.last;
    if (live == last) return;
    if (live.startsWith(last) && live.length > last.length) {
      _committedSegments[_committedSegments.length - 1] = live;
      return;
    }
    if (last.startsWith(live)) return;

    _committedSegments.add(live);
  }

  String _stitchedTranscript() {
    final live = _currentLiveUtterance.trim();
    final parts = List<String>.from(_committedSegments);
    if (live.isNotEmpty) {
      if (parts.isEmpty) {
        parts.add(live);
      } else {
        final last = parts.last;
        if (live == last) {
          // Already committed; do not duplicate.
        } else if (live.startsWith(last) && live.length > last.length) {
          parts[parts.length - 1] = live;
        } else if (!last.startsWith(live)) {
          parts.add(live);
        }
      }
    }
    return parts.join(' ').trim();
  }

  void _publishStitchedTranscript() {
    final stitched = _stitchedTranscript();
    if (stitched.isEmpty) return;
    recognizedWordsState.value = stitched;
    lastSessionRaw = stitched;
  }

  /// Recovers from Android's `error_language_not_supported` (error 12) or a
  /// network failure while forcing cloud `fil_PH` by falling back to an
  /// installed `en_US` recognizer, or to the device default when even that is
  /// missing (offline speech packs).
  void _downgradeLocaleAfterUnsupportedLanguage() {
    final fallback = _findLocale('en_us');
    if (_localeId != null && _normalizeLocaleCode(_localeId!) == 'en_us') {
      _log('en_US was rejected; falling back to the device default locale');
      _localeId = null;
      _localeDowngradedThisListen = true;
      return;
    }

    _log(
      'locale ${_localeId ?? 'device default'} rejected; switching to '
      '${fallback ?? 'device default'}',
    );
    _localeId = fallback;
    _localeDowngradedThisListen = true;
    _localeFellBackToEnglish = true;
  }

  Future<bool> listenOnce({
    required FutureOr<void> Function(SpeechRecognitionResult result) onResult,
    VoidCallback? onListeningStarted,
    Duration listenFor = const Duration(minutes: 5),
    Duration pauseFor = const Duration(seconds: 5),
  }) async {
    _log(
      'listenOnce requested: initialized=$_isInitialized speechListening=${_speech.isListening}',
    );
    if (!_isInitialized) {
      final ok = await initialize();
      if (!ok) return false;
    }

    // Debug QA: one utterance file is the same onResult path as the mic.
    // The file is deleted immediately so the next tap listens normally.
    if (kDebugMode) {
      final utteranceFile = File(
        '/sdcard/Android/data/com.sonarsight.app/files/qa_utterance.txt',
      );
      if (await utteranceFile.exists()) {
        final raw = (await utteranceFile.readAsString()).trim();
        try {
          await utteranceFile.delete();
        } catch (_) {}
        if (raw.isNotEmpty) {
          _log('QA utterance file dispatched');
          await onResult(
            SpeechRecognitionResult(
              [SpeechRecognitionWords(raw, null, 1)],
              true,
            ),
          );
          return true;
        }
      }
    }

    // SpeechToText is a singleton - re-register our status/error listeners
    // so the current screen receives callbacks instead of the first one that
    // called initialize().
    _speech.statusListener = _handleStatus;
    _speech.errorListener = _handleSpeechError;

    if (_isListenOnceActive || _speech.isListening) {
      _log(
        'listenOnce found active recognizer; stopping current session first',
      );
      try {
        await _speech.stop();
      } catch (_) {
        try {
          await _speech.cancel();
        } catch (_) {}
      }
    }

    _isListenOnceActive = true;
    _pendingNetworkLocaleRetry = false;
    _didFinishListenStop = false;
    _releaseEndInFlight = false;
    _isReleaseDrainActive = false;
    _repeatPromptClaimed = false;
    _holdListenGeneration = 0;
    var didStart = false;
    try {
      didStart = await _runListenSession(
        onResult: onResult,
        onListeningStarted: onListeningStarted,
        listenFor: listenFor,
        pauseFor: pauseFor,
      );

      // Cloud `fil_PH` failed offline → one retry on en_US / device default.
      if (_pendingNetworkLocaleRetry) {
        _pendingNetworkLocaleRetry = false;
        _log(
          'retrying listenOnce after network locale downgrade; '
          'locale=${_localeId ?? 'device default'}',
        );
        didStart = await _runListenSession(
          onResult: onResult,
          onListeningStarted: onListeningStarted,
          listenFor: listenFor,
          pauseFor: pauseFor,
          preserveLocaleDowngrade: true,
        );
      }
    } catch (_) {
      _log('listenOnce caught exception; reinitializing speech service');
      _isInitialized = false;
      final recovered = await initialize();
      if (!recovered) return false;
      didStart = await _runListenSession(
        onResult: onResult,
        onListeningStarted: onListeningStarted,
        listenFor: listenFor,
        pauseFor: pauseFor,
      );
      if (_pendingNetworkLocaleRetry) {
        _pendingNetworkLocaleRetry = false;
        _log(
          'retrying listenOnce after network locale downgrade; '
          'locale=${_localeId ?? 'device default'}',
        );
        didStart = await _runListenSession(
          onResult: onResult,
          onListeningStarted: onListeningStarted,
          listenFor: listenFor,
          pauseFor: pauseFor,
          preserveLocaleDowngrade: true,
        );
      }
    } finally {
      _isListenOnceActive = false;
      _deactivateListenSession();
      final completion = _activeListenCompleter;
      if (completion?.isCompleted ?? false) {
        _activeListenCompleter = null;
      }
    }

    _log('listenOnce completed: didStart=$didStart');
    return didStart;
  }

  /// Stops/cancels any active Android speech session and waits for the
  /// hardware buffer to clear. Prevents the `error_busy` retry loop.
  Future<void> _releaseRecognizerBeforeListen() async {
    final wasBusy = _recognizerBusy;
    _recognizerBusy = false;
    try {
      if (wasBusy || !_speech.isListening) {
        await _speech.cancel();
      } else {
        await _speech.stop();
      }
    } catch (_) {
      try {
        await _speech.cancel();
      } catch (_) {
        // Ignore — next listen attempt still proceeds after the delay.
      }
    }
    await Future<void>.delayed(
      wasBusy ? _busyRecoveryDelay : _listenHardwareClearDelay,
    );
  }

  /// Starts listening and awaits the active session completer.
  Future<bool> _runListenSession({
    required FutureOr<void> Function(SpeechRecognitionResult result) onResult,
    VoidCallback? onListeningStarted,
    required Duration listenFor,
    required Duration pauseFor,
    bool preserveLocaleDowngrade = false,
  }) async {
    final didStart = await _startListeningWithRetry(
      onResult: onResult,
      onListeningStarted: onListeningStarted,
      listenFor: listenFor,
      pauseFor: pauseFor,
      preserveLocaleDowngrade: preserveLocaleDowngrade,
    );
    if (didStart) {
      final completion = _activeListenCompleter;
      if (completion != null) {
        await completion.future;
      }
    }
    return didStart;
  }

  Future<bool> _startListeningWithRetry({
    required FutureOr<void> Function(SpeechRecognitionResult result) onResult,
    VoidCallback? onListeningStarted,
    required Duration listenFor,
    required Duration pauseFor,
    bool preserveLocaleDowngrade = false,
  }) async {
    _lastListenSessionStartedSuccessfully = false;
    _lastListenStartedAt = null;
    _lastHoldRestartAt = null;
    _lastVoiceActivityAt = null;
    _lastHeardWordsAt = null;
    _heardWordsThisListen = false;
    if (!preserveLocaleDowngrade) {
      _localeDowngradedThisListen = false;
    }
    for (var attempt = 1; attempt <= _listenStartMaxAttempts; attempt++) {
      _log('listen start attempt $attempt/$_listenStartMaxAttempts');
      final didStart = await _startListening(
        onResult: onResult,
        onListeningStarted: onListeningStarted,
        listenFor: listenFor,
        pauseFor: pauseFor,
      );

      if (didStart) {
        _lastListenSessionStartedSuccessfully = true;
        _lastListenStartedAt = DateTime.now();
        _log('listen attempt succeeded');
        return true;
      }

      // Some devices intermittently reject the first start; reset and retry.
      try {
        await _speech.cancel();
      } catch (_) {
        // Keep retrying even when cancel throws.
      }
      listeningState.value = false;
      _log('listen attempt failed; recognizer cancelled');

      if (attempt < _listenStartMaxAttempts) {
        await Future<void>.delayed(_listenRetryDelay);
      }
    }

    _log('all listen start attempts failed');
    return false;
  }

  Future<bool> _startListening({
    required FutureOr<void> Function(SpeechRecognitionResult result) onResult,
    VoidCallback? onListeningStarted,
    required Duration listenFor,
    required Duration pauseFor,
  }) async {
    listeningState.value = false;
    _heardWordsThisListen = false;
    _deferredResultEmitted = false;
    _committedSegments.clear();
    _currentLiveUtterance = '';
    recognizedWordsState.value = '';
    _cancelResultDrain();
    await _releaseRecognizerBeforeListen();

    // Hold / tap-to-speak: stay open until the user stops the button.
    // Wake-word and other non-PTT listens honor the caller, with a 5s floor.
    final effectiveListenFor = _isPushToTalkActive
        ? _pttListenFor
        : (listenFor < const Duration(seconds: 30)
            ? const Duration(seconds: 30)
            : listenFor);
    final effectivePauseFor = _isPushToTalkActive
        ? _pttPauseFor
        : (pauseFor < _minPauseFor ? _minPauseFor : pauseFor);
    // Capture the time the mic opens so we can suppress results that arrive
    // during the TTS tail window — "Listening. Tap to stop." bleeds into the
    // microphone and the recognizer returns it as a command immediately.
    final listenOpenedAt = DateTime.now();
    _activeSessionId++;
    final currentSessionId = _activeSessionId;
    _isSessionActive = true;
    _activeListenCompleter = Completer<void>();
    _activeResultCallbacks = 0;
    _listenTerminalSignaled = false;
    _listenTerminalReason = null;
    _activeOnResult = onResult;
    _activeListenOpenedAt = listenOpenedAt;
    _activeListenFor = effectiveListenFor;
    _activePauseFor = effectivePauseFor;
    _cancelHoldRestart();
    _holdListenGeneration = 1;
    final generation = _holdListenGeneration;
    if (!_localeDowngradedThisListen) {
      _localeId = _resolveCurrentLocale(_availableLocaleIds);
    }

    final listenMode =
        _isPushToTalkActive ? ListenMode.dictation : ListenMode.search;
    _log(
      'calling speech.listen: locale=$_localeId '
      'listenFor=${effectiveListenFor.inSeconds}s '
      'pauseFor=${effectivePauseFor.inSeconds}s mode=$listenMode '
      'ptt=$_isPushToTalkActive '
      '(caller asked listenFor=${listenFor.inSeconds}s '
      'pauseFor=${pauseFor.inSeconds}s)',
    );
    var listenStarted = false;
    try {
      final listenResult = await _speech.listen(
        onResult: (result) => _dispatchActiveListenResult(
          result,
          sessionId: currentSessionId,
          generation: generation,
        ),
        onSoundLevelChange: _noteSoundLevel,
        localeId: _localeId,
        listenFor: effectiveListenFor,
        pauseFor: effectivePauseFor,
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: listenMode,
          autoPunctuation: false,
          enableHapticFeedback: false,
        ),
      );
      listenStarted = listenResult == true;
    } catch (e) {
      _log('speech.listen threw: $e');
      listenStarted = false;
    }

    if (listenStarted) {
      listeningState.value = true;
    } else {
      listenStarted = await _waitForListeningStart();
    }
    if (listenStarted) {
      onListeningStarted?.call();
    } else {
      _deactivateListenSession();
    }
    return listenStarted;
  }

  Future<void> _dispatchActiveListenResult(
    SpeechRecognitionResult result, {
    int? sessionId,
    int? generation,
  }) async {
    final currentSessionId = sessionId ?? _activeSessionId;
    if (currentSessionId != _activeSessionId || !_isSessionActive) {
      return;
    }
    final onResult = _activeOnResult;
    if (onResult == null) return;

    final listenOpenedAt = _activeListenOpenedAt ?? DateTime.now();
    _activeResultCallbacks++;
    try {
      final words = result.recognizedWords.trim();
      final elapsedSinceListenOpened = DateTime.now().difference(
        listenOpenedAt,
      );

      if (isIgnorableHeardText(words)) {
        _log('ignoring junk/TTS-bleed result: "$words"');
        return;
      }

      // Late callback from the previous OEM listen after a keep-alive restart:
      // commit that text instead of letting it replace the new live utterance.
      if (generation != null && generation < _holdListenGeneration) {
        if (words.isNotEmpty) {
          _log(
            'late gen=$generation result committed: "$words" '
            '(live gen=$_holdListenGeneration)',
          );
          final savedLive = _currentLiveUtterance;
          _currentLiveUtterance = words;
          _commitLiveSegment();
          _currentLiveUtterance = savedLive;
          _publishStitchedTranscript();
          _heardWordsThisListen = true;
          _lastHeardWordsAt = DateTime.now();
        }
        return;
      }

      // Guard against TTS tail bleed terminating the session early.
      // Only discard complete multi-word prompt phrases. Single words such
      // as "stop", "top", or "now" may be genuine short commands.
      if (elapsedSinceListenOpened < const Duration(milliseconds: 4000)) {
        final lowerWords = normalizeHeardGuard(words);
        final isTtsBleed = _ignorableHeard.contains(lowerWords);

        if (isTtsBleed) {
          _log(
            'ignoring early result within TTS guard window (TTS bleed detected: $lowerWords)',
          );
          return;
        }
      }

      if (words.isNotEmpty) {
        final previous = _currentLiveUtterance.trim();
        final incoming = words.trim();
        // Android often starts a new hypothesis after a pause without marking
        // the previous chunk final. Replacing live text would drop the story.
        if (previous.isNotEmpty &&
            incoming != previous &&
            !incoming.startsWith(previous) &&
            !previous.startsWith(incoming) &&
            !incoming.contains(previous)) {
          _log('new STT hypothesis; committing previous: "$previous"');
          _commitLiveSegment();
        }
        _currentLiveUtterance = incoming;
        if (result.finalResult) {
          _commitLiveSegment();
        }
        // Partials: [...committed, live]. Finals: committed already includes
        // live, and stitch drops the duplicate last segment.
        _publishStitchedTranscript();
        VoiceCommandLog.heard(
          lastRecognizedWords.isNotEmpty ? lastRecognizedWords : words,
          isFinal: result.finalResult,
        );
        _heardWordsThisListen = true;
        _lastHeardWordsAt = DateTime.now();
        if (_resultDrainTimer != null) {
          _log(
            'STT drain received transcript; cancelling timeout failure',
          );
          _cancelResultDrain();
          _listenTerminalReason = 'drained transcript';
        }
        // Do not dispatch here. Command screens must wait until tap-stop /
        // release so a mid-sentence Android "final" cannot cut off
        // "pwede mo bang buksan ang home".
      }
      // Guard against false immediate no-speech final callbacks.
      if (words.isEmpty &&
          result.finalResult &&
          elapsedSinceListenOpened <
              VoiceInteractionHelper.minNoSpeechWindow) {
        _log('ignoring early empty final result');
        return;
      }
    } finally {
      _activeResultCallbacks--;
      if (_listenTerminalSignaled) {
        unawaited(
          _completeActiveListenSession(
            _listenTerminalReason ?? 'result callback completed',
          ),
        );
      }
    }
  }

  Future<bool> _waitForListeningStart({
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsed < timeout) {
      if (_speech.isListening || listeningState.value) {
        _log(
          'listening start confirmed after ${stopwatch.elapsedMilliseconds}ms: speech=${_speech.isListening} notifier=${listeningState.value}',
        );
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 45));
    }
    final didStart = _speech.isListening || listeningState.value;
    _log(
      'listening start wait timed out after ${stopwatch.elapsedMilliseconds}ms: speech=${_speech.isListening} notifier=${listeningState.value} didStart=$didStart',
    );
    return didStart;
  }

  Future<void> stop() async {
    if (_stopInFlight) return;
    _stopInFlight = true;
    try {
      _commitLiveSegment();
      _publishStitchedTranscript();
      _isPushToTalkActive = false;
      _cancelHoldRestart();
      _isReleaseDrainActive = false;
      _didFinishListenStop = true;
      _releaseEndInFlight = false;
      closingListen.value = false;
      _log('stop requested: speechListening=${_speech.isListening}');
      _cancelResultDrain();
      if (_speech.isListening) {
        await _speech.stop();
      }
      await _completeActiveListenSession('explicit stop');
      listeningState.value = false;
      soundLevelState.value = 0;
      _activeOnResult = null;
      _log('stop completed');
    } finally {
      _stopInFlight = false;
    }
  }

  Future<void> cancel() async {
    if (_stopInFlight) return;
    _stopInFlight = true;
    try {
      _commitLiveSegment();
      _publishStitchedTranscript();
      _isPushToTalkActive = false;
      _cancelHoldRestart();
      _isReleaseDrainActive = false;
      _didFinishListenStop = true;
      _releaseEndInFlight = false;
      closingListen.value = false;
      _log('cancel requested: speechListening=${_speech.isListening}');
      _cancelResultDrain();
      if (_speech.isListening) {
        await _speech.cancel();
      }
      await _completeActiveListenSession('explicit cancellation');
      listeningState.value = false;
      soundLevelState.value = 0;
      _activeOnResult = null;
      _log('cancel completed');
    } finally {
      _stopInFlight = false;
    }
  }

  /// Picks an installed recognizer locale.
  ///
  /// Filipino STT is preferred even when the UI is English: Filipinos mix
  /// Tagalog and English, and `en_US` mangles Tagalog commands. English words
  /// still come through on `fil_PH` / `tl_PH`.
  ///
  /// Returns null when none of the preferred locales are installed so the
  /// device default recognizer is used. Forcing `fil_PH` when it is missing
  /// makes some phones return empty transcripts.
  String? _resolveCurrentLocale(List<String> availableLocales) {
    return pickInstalledSpeechLocale(availableLocales);
  }

  @visibleForTesting
  static String? pickInstalledSpeechLocale(List<String> availableLocales) {
    const candidates = [
      'fil_PH',
      'tl_PH',
      'fil-PH',
      'tl-PH',
      'fil',
      'tl',
      'tgl_PH',
      'tgl',
      'en_PH',
      'en_US',
      'en-US',
      'en_GB',
      'en',
    ];

    for (final candidate in candidates) {
      final normalizedCandidate = candidate.toLowerCase().replaceAll('-', '_');
      for (final loc in availableLocales) {
        final normalizedLoc = loc.toLowerCase().replaceAll('-', '_');
        if (normalizedLoc == normalizedCandidate ||
            normalizedLoc.startsWith(normalizedCandidate)) {
          return loc;
        }
      }
    }
    return null;
  }

  String? _findLocale(String normalizedCode) {
    for (final locale in _availableLocaleIds) {
      if (_normalizeLocaleCode(locale) == normalizedCode) return locale;
    }
    return null;
  }

  String _normalizeLocaleCode(String locale) {
    return locale.toLowerCase().replaceAll('-', '_');
  }
}

class VoiceCommandParser {
  /// Matches web admin `user_reports.category`: bug, suggestion, usability, general.
  static const Map<int, String> reportCategoryLabels = {
    1: 'Bug',
    2: 'Suggestion',
    3: 'Usability',
    4: 'General',
  };

  static const Set<String> _nameCommandWords = {
    'that',
    'set',
    'change',
    'to',
    'name',
    'continue',
    'next',
    'proceed',
    'save',
    'cancel',
    'back',
    'home',
    'exit',
    'camera',
    'currency',
    'settings',
    'savings',
    'transaction',
    'transactions',
    'summary',
    'flash',
    'kuha',
    'scan',
    'ipon',
    'pitaka',
    'wallet',
    'balik',
    'tulong',
    'sara',
  };

  /// Full month names first so "mayo" is not truncated by "may".
  static final RegExp _monthToken = RegExp(
    r'(enero|pebrero|marso|abril|mayo|hunyo|hulyo|agosto|setyembre|oktubre|'
    r'nobyembre|disyembre|january|february|march|april|june|july|august|'
    r'september|october|november|december|jan|feb|mar|apr|may|jun|jul|aug|'
    r'sept?|oct|nov|dec)',
  );

  /// Common Taglish / on-device STT mishearings applied during [normalize].
  /// Longer phrases are replaced first so multi-word fixes win.
  static const Map<String, String> _sttSynonyms = {
    'sonar site': 'sonarsight',
    'sonar sight': 'sonarsight',
    'sonarsite': 'sonarsight',
    'fake mone': 'fake money',
    'fake mony': 'fake money',
    'pekengpera': 'pekeng pera',
    'peke pera': 'pekeng pera',
    'peke ng pera': 'pekeng pera',
    'peking': 'pekeng',
    'pecking': 'pekeng',
    'pekin': 'pekeng',
    'pikeng': 'pekeng',
    'piking': 'pekeng',
    'pakeng': 'pekeng',
    'paking pera': 'pekeng pera',
    'pekelang': 'pekeng',
    'peke lang': 'pekeng',
    'limampuso': 'limampu',
    'limampiso': 'lima piso',
    // Wallet STT glue / informal Taglish (search-engine style repair).
    'magkakaperadin': 'magkakapera din',
    'magkakaperad in': 'magkakapera din',
    'magkaperadin': 'magkakapera din',
    'pagkanopera': 'magkano pera',
    'magkanopera': 'magkano pera',
    'kanopera': 'magkano pera',
    'gastokahapon': 'gastos kahapon',
    'gastuskahapon': 'gastos kahapon',
    'nagastoskahapon': 'nagastos kahapon',
    'balansemoko': 'balanse ko',
    'magkanobalanse': 'magkano balanse',
    'magkanonatitira': 'magkano natitira',
    'brgy': 'barangay',
    'baranggay': 'barangay',
    'counterfiet': 'counterfeit',
    'counterfit': 'counterfeit',
    'counter feit': 'counterfeit',
    'with draw': 'withdraw',
    'withdrow': 'withdraw',
    'witdraw': 'withdraw',
    'withdrew': 'withdraw',
    'setthings': 'settings',
    'setthing': 'settings',
    'seatings': 'settings',
    'paguhin': 'baguhin',
    'panagalan': 'pangalan',
    'panagaln': 'pangalan',
    'pangalann': 'pangalan',
    'panhuling': 'panghuling',
    'listahang': 'listahan',
    'tska': 'tsaka',
    'lenggwahe': 'language',
    'lengwahe': 'language',
    'lengguwahe': 'language',
    'lenguahe': 'language',
    'langunage': 'language',
    'lengguage': 'language',
    'settingss': 'settings',
    'accesibility': 'accessibility',
    'accessability': 'accessibility',
    'accessiblity': 'accessibility',
    'accessability settings': 'accessibility',
    'summit': 'submit',
    'sumit': 'submit',
    'submitt': 'submit',
    'isumit': 'isumite',
    'isubmitt': 'isubmit',
    'ipadela': 'ipadala',
    'camara': 'camera',
    'camra': 'camera',
    'kamera': 'camera',
    'saveings': 'savings',
    'savingss': 'savings',
    'balanse': 'balance',
    'histroy': 'history',
    'histrory': 'history',
    'kasaysayan': 'kasaysayan',
    'kategory': 'category',
    'categori': 'category',
    'kategorya': 'kategorya',
    'repot': 'report',
    'ripot': 'report',
    'raport': 'report',
    'reportt': 'report',
    'irereport': 'ireport',
    'i report': 'ireport',
    'mag report': 'mag-report',
    'asus ko': 'gastos ko',
    'asus': 'gastos',
    'gasos': 'gastos',
    'gasto': 'gastos',
    'gastus': 'gastos',
    'kastos': 'gastos',
    'tuloung': 'tulong',
    'helo': 'help',
    'halp': 'help',
    'kansela': 'cancel',
    'kanselahin': 'cancel',
    'pangkalahatan': 'general',
    'pangkalahatang': 'general',
    'pills': 'bills',
    'pils': 'bills',
    'pilles': 'bills',
    'pnhgtlo': 'pangatlo',
    'pnhgatlo': 'pangatlo',
    'pngatlo': 'pangatlo',
    'pangapt': 'pangapat',
    'pang apt': 'pangapat',
    'what od o': 'what to do',
    'what odo': 'what to do',
    'what od': 'what to do',
    'anong pwede gawin': 'anong pwedeng gawin',
    'red current page': 'read current page',
    'red the current page': 'read current page',
    'red page': 'read page',
    'red this page': 'read this page',
  };

  static String normalize(String input) {
    var cleaned = input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    cleaned = _applySttSynonyms(cleaned);
    cleaned = _splitGluedMonthDayYear(cleaned);
    // Last resort after exact rewrites: phonetic recovery for spellings the
    // dictionary has never seen, such as the glued token "pekempera".
    cleaned = SpeechCorrection.apply(cleaned);
    // Bare "scam" is almost always STT for "scan", not a fake-money report.
    if (cleaned == 'scam' || cleaned == 'scams') {
      cleaned = 'scan';
    }
    return cleaned;
  }

  static String _applySttSynonyms(String text) {
    if (text.isEmpty) return text;
    var result = text;
    final medicineContext = RegExp(
      r'\b(gamot|medicine|tablet|lunas|vitamins?)\b',
    ).hasMatch(text);
    final reportContext = RegExp(
      r'\b(peke|pekeng|counterfeit|fraud|report|ulat|scammed)\b',
    ).hasMatch(text);
    final entries = _sttSynonyms.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in entries) {
      if (medicineContext && (entry.key == 'pills' || entry.key == 'pils')) {
        continue;
      }
      if (reportContext &&
          (entry.key == 'asus' ||
              entry.key == 'asus ko' ||
              entry.key == 'scam' ||
              entry.key == 'scams')) {
        continue;
      }
      result = result.replaceAllMapped(
        RegExp('\\b${RegExp.escape(entry.key)}\\b'),
        (_) => entry.value,
      );
    }
    return result.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static int wordCount(String input) {
    final text = normalize(input).trim();
    if (text.isEmpty) return 0;
    return text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  }

  /// Whole-utterance yes used for destructive confirmations.
  static bool isConfirmYesUtterance(String input) {
    final text = normalize(input).trim();
    return RegExp(
      r'^(yes|yeah|yep|confirm|confirmed|ok|okay|oo|opo|sige|tuloy|go|'
      r'oo nga|sige na|yes please)(\s+po)?$',
    ).hasMatch(text);
  }

  /// Whole-utterance no used for destructive confirmations.
  static bool isConfirmNoUtterance(String input) {
    final text = normalize(input).trim();
    return RegExp(
      r'^(no|nope|cancel|stop|hindi|huwag|wag|kansela|kanselahin|'
      r'no thanks|huwag na)(\s+po)?$',
    ).hasMatch(text);
  }

  /// Skip / unknown for optional report questions. Bare "hindi" stays no.
  static bool isDontKnowUtterance(String input) {
    final text = normalize(input).trim();
    return RegExp(
      r'^(hindi ko alam|di ko alam|hindi alam|ewan|ewan ko|'
      r'i don t know|i dont know|dont know|do not know|'
      r'skip|laktawan|lagpasan|wala|wala ako|none|nothing)$',
    ).hasMatch(text);
  }

  /// today / yesterday / this week / not sure for the fake-money interview.
  static String? parseReportWhenKey(String input) {
    final text = normalize(input).trim();
    if (text.isEmpty) return null;
    if (RegExp(r'\b(kahapon|yesterday)\b').hasMatch(text)) {
      return 'yesterday';
    }
    if (RegExp(
      r'\b(this week|ngayong linggo|linggong ito|this_week)\b',
    ).hasMatch(text)) {
      return 'this_week';
    }
    if (RegExp(
      r'\b(not sure|hindi sigurado|di sure|hindi ako sure|unsure)\b',
    ).hasMatch(text)) {
      return 'not_sure';
    }
    if (RegExp(r'\b(today|ngayon|kanina|this day)\b').hasMatch(text)) {
      return 'today';
    }
    return null;
  }

  /// Digits or spoken digits so a blind user can leave a callback number.
  static String? parseSpokenPhoneNumber(String input) {
    final text = normalize(input).trim();
    if (text.isEmpty) return null;
    const words = <String, String>{
      'zero': '0',
      'sero': '0',
      'oh': '0',
      'one': '1',
      'isa': '1',
      'uno': '1',
      'two': '2',
      'dalawa': '2',
      'dos': '2',
      'three': '3',
      'tatlo': '3',
      'tres': '3',
      'four': '4',
      'apat': '4',
      'kwatro': '4',
      'five': '5',
      'lima': '5',
      'singko': '5',
      'six': '6',
      'anim': '6',
      'sais': '6',
      'seven': '7',
      'pito': '7',
      'syete': '7',
      'eight': '8',
      'walo': '8',
      'otso': '8',
      'nine': '9',
      'siyam': '9',
      'nwebe': '9',
      'nueve': '9',
    };
    final fromDigits = text.replaceAll(RegExp(r'\D'), '');
    if (fromDigits.length >= 7 && fromDigits.length <= 13) {
      return fromDigits;
    }
    final looksLikePhone = RegExp(
      r'\b(zero|sero|oh|one|isa|uno|two|dalawa|three|tatlo|four|apat|'
      r'five|lima|six|anim|seven|pito|eight|walo|nine|siyam|'
      r'numero|number|telepono|cellphone|contact)\b',
    ).hasMatch(text);
    if (!looksLikePhone) return null;
    final buffer = StringBuffer();
    for (final word in text.split(RegExp(r'\s+'))) {
      if (words.containsKey(word)) {
        buffer.write(words[word]);
      } else if (RegExp(r'^\d+$').hasMatch(word)) {
        buffer.write(word);
      }
    }
    final spoken = buffer.toString();
    if (spoken.length >= 7 && spoken.length <= 13) return spoken;
    return null;
  }

  /// Splits STT glue such as "May 72026" / "Mayo72026" into "may 7 2026".
  static String _splitGluedMonthDayYear(String text) {
    if (text.isEmpty) return text;
    return text.replaceAllMapped(
      RegExp('${_monthToken.pattern}\\s*(\\d{5,6})\\b'),
      (match) {
        final month = match.group(1)!;
        final digits = match.group(2)!;
        if (digits.length == 5) {
          final day = int.tryParse(digits[0]);
          final year = digits.substring(1);
          if (day != null &&
              day >= 1 &&
              day <= 9 &&
              _isPlausibleYear(year)) {
            return '$month $day $year';
          }
        } else if (digits.length == 6) {
          final day = int.tryParse(digits.substring(0, 2));
          final year = digits.substring(2);
          if (day != null &&
              day >= 1 &&
              day <= 31 &&
              _isPlausibleYear(year)) {
            return '$month $day $year';
          }
        }
        return match.group(0)!;
      },
    );
  }

  static bool _isPlausibleYear(String year) {
    final parsed = int.tryParse(year);
    return parsed != null && parsed >= 1900 && parsed <= 2100;
  }

  static bool isHelpCommand(String text) {
    final clean = normalize(text);
    if (clean.isEmpty) return false;
    // Long dictation must not trip help because the story said "help".
    if (clean.length > 72) return false;
    if (RegExp(
      r'^(help|tulong|tulungan|tulungan ako|tulong naman|'
      r'mga command|mga commands|'
      r'ano ang pwede kong (?:sabihin|gawin)|'
      r'anong pwede kong (?:sabihin|gawin)|'
      r'anong pwedeng gawin|ano ang pwedeng gawin|'
      r'anong pwede gawin|ano ang pwede gawin|'
      r'what can i (?:say|do)|what to do|what do i do|'
      r'list commands|show commands|help me|need help|'
      r'help me what i should do|'
      r'anong nasa screen ko)$',
      caseSensitive: false,
    ).hasMatch(clean)) {
      return true;
    }
    return RegExp(
      r'\b('
      r'help me(?:\s+\w+){0,6}|need help|tulungan ako|tulong naman|'
      r'pwede mo bang tulungan|paki[\s-]?tulong|'
      r'anong pwedeng gawin|ano ang pwedeng gawin|'
      r'anong pwede gawin|ano ang pwede gawin|'
      r'what can i (?:say|do)|what to do|what do i do|'
      r'anong nasa screen ko|list commands|show commands'
      r')\b',
      caseSensitive: false,
    ).hasMatch(clean);
  }

  /// How-to questions the regex engine cannot execute. Speak the honest
  /// "not available" line and point the user at help.
  static bool isHowToUseAppCommand(String input) {
    final text = normalize(input);
    if (text.isEmpty || isHelpCommand(text)) return false;
    return RegExp(
      r'\b(paano|how (?:do i|to)|tulungan ako)\b.+\b'
      r'(camera|scan|settings|app|gamitin|report|ipon|savings|history|'
      r'detect|scanner)\b|'
      r'\bhow do i use\b',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// Whole-utterance exit/back/home used while free-form dictation is active.
  /// Keeps Taglish narratives from navigating mid-sentence.
  static bool isDictationEscapeCommand(String input) {
    if (isHelpCommand(input) || isExitAppCommand(input)) return true;
    final heard = normalize(input).trim();
    return RegExp(
      r'^(go back|back|bumalik|cancel|kansela|kanselahin|'
      r'home|go home|main menu|sa simula)$',
    ).hasMatch(heard);
  }

  /// Whole-utterance close-app. Bare "isara" / "close" stay overlay-close.
  static bool isExitAppCommand(String input) {
    final text = normalize(input).trim();
    if (text.isEmpty) return false;
    final compact = text.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(
      r'^(?:please\s+)?'
      r'(?:close[r]?|exit|quit|i[\s-]*exit|isara|sarado|patayin|pataying)'
      r'(?:\s+(?:mo|natin))?'
      r'(?:\s+(?:na|muna))?'
      r'(?:\s+(?:the|ang|ung|yung))?'
      r'\s+(?:app|application|sonarsight)'
      r'(?:\s+na)?(?:\s+po)?$',
    ).hasMatch(text)) {
      return true;
    }
    return compact == 'closeapp' ||
        compact == 'closetheapp' ||
        compact == 'closertheapp' ||
        compact == 'closerapp' ||
        compact == 'exitapp' ||
        compact == 'quitapp' ||
        compact == 'iexitapp' ||
        compact == 'iexitangapp' ||
        compact == 'isaraangapp' ||
        compact == 'isaraapp' ||
        compact == 'patayinangapp' ||
        compact == 'patayingangapp';
  }

  /// Explicit end-of-dictation / submit.
  ///
  /// Whole-utterance [send] / [ipadala] / [submit] count as commit. Longer
  /// story lines like "I send it to Karuhatan" still do not match.
  static bool isExplicitDictationCommitCommand(String input) {
    final heard = normalize(input).trim();
    if (heard.isEmpty) return false;
    return RegExp(
      r'^(please\s+)?'
      r'(submit(\s+mo)?(\s+na)?(\s+po)?(\s+(the\s+)?(report|feedback|ulat))?|'
      r'isubmit(\s+mo)?(\s+na)?(\s+(the\s+)?(report|feedback))?|'
      r'isumite(\s+mo)?(\s+na)?(\s+(ang\s+)?(report|ulat|feedback))?|'
      r'submit\s+report|isubmit\s+report|isumite\s+ang\s+(report|ulat)|'
      r'send(\s+mo)?(\s+na)?(\s+po)?(\s+(the\s+)?(report|feedback|ulat))?|'
      r'i[\s-]?send(\s+mo)?(\s+na)?(\s+(the\s+)?(report|feedback))?|'
      r'ipadala(\s+mo)?(\s+na)?(\s+po)?(\s+ang\s+(report|ulat|feedback))?|'
      r'ipasa(\s+mo)?(\s+na)?(\s+po)?(\s+ang\s+(report|ulat|feedback))?|'
      r'save(\s+(the\s+)?(report|name|categories|category|feedback))?|'
      r'i-?save(\s+(ang\s+)?(report|pangalan|mga\s+kategorya|feedback))?|'
      r'save\s+name|itago(\s+ang)?\s+pangalan|'
      r'save\s+categories|i-?save(\s+ang)?\s+(mga\s+)?kategorya|'
      r'done\s+dictating|tapos\s+dictating|'
      r'tapos\s+na(\s+ako)?(\s+po)?)$',
    ).hasMatch(heard);
  }

  /// Voice edits for the report description box.
  ///
  /// Bare "palitan" is NOT a replace command — it is common in stories
  /// ("palitan nila ako ng sukli"). Replace requires "palitan ang kuwento".
  static ({String op, String rest})? parseReportStoryEdit(String input) {
    final heard = normalize(input).trim();
    if (heard.isEmpty) return null;

    if (RegExp(
      r'^(burahin|tanggalin|clear)(\s+(mo|natin))?(\s+ang)?'
      r'(\s+(kuwento|detalye|deskripsyon|details|story|description))?$',
    ).hasMatch(heard)) {
      return (op: 'clear', rest: '');
    }
    if (RegExp(
      r'^(basahin|read)(\s+(mo|natin))?(\s+ang)?'
      r'(\s+(kuwento|detalye|deskripsyon|details|story|description))$',
    ).hasMatch(heard)) {
      return (op: 'read', rest: '');
    }
    if (RegExp(
      r'^(dagdag|idagdag|dagdagan|add more|append)$',
    ).hasMatch(heard)) {
      return (op: 'append', rest: '');
    }
    if (RegExp(
      r'^(palitan|baguhin|replace)(\s+ang)?'
      r'(\s+(kuwento|detalye|deskripsyon|details|story|description))$',
    ).hasMatch(heard)) {
      return (op: 'replace', rest: '');
    }

    final append = RegExp(
      r'^(?:dagdag|idagdag|dagdagan|add more|append)'
      r'(?:\s+ang(?:\s+(?:kuwento|detalye|deskripsyon|details|story))?)?'
      r'[:.,]?\s+(.+)$',
    ).firstMatch(heard);
    if (append != null) {
      return (op: 'append', rest: (append.group(1) ?? '').trim());
    }

    final replace = RegExp(
      r'^(?:palitan|baguhin|replace)\s+ang\s+'
      r'(?:kuwento|detalye|deskripsyon|details|story|description)'
      r'[:.,]?\s+(.+)$',
    ).firstMatch(heard);
    if (replace != null) {
      return (op: 'replace', rest: (replace.group(1) ?? '').trim());
    }
    return null;
  }

  static bool isReportStoryEditCommand(String input) {
    return parseReportStoryEdit(input) != null;
  }

  /// History time window from Taglish/English. Null if none was named.
  static String? parseHistoryTimePeriod(String input) {
    final heard = normalize(input);
    if (heard.isEmpty) return null;
    if (RegExp(r'\b(kahapon|yesterday)\b').hasMatch(heard)) {
      return 'yesterday';
    }
    if (RegExp(r'\b(last\s+week|nakaraang\s+linggo)\b').hasMatch(heard)) {
      return 'last_week';
    }
    if (RegExp(
      r'\b(this\s+week|ngayong\s+linggo|linggong\s+ito)\b',
    ).hasMatch(heard)) {
      return 'weekly';
    }
    if (RegExp(r'\b(last\s+month|nakaraang\s+buwan)\b').hasMatch(heard)) {
      return 'last_month';
    }
    if (RegExp(r'\b(this\s+month|ngayong\s+buwan)\b').hasMatch(heard)) {
      return 'monthly';
    }
    if (RegExp(r'\b(last\s+year|nakaraang\s+taon)\b').hasMatch(heard)) {
      return 'last_year';
    }
    if (RegExp(r'\b(this\s+year|ngayong\s+taon)\b').hasMatch(heard)) {
      return 'yearly';
    }
    if (RegExp(r'\b(today|ngayong\s+araw|for\s+today)\b').hasMatch(heard)) {
      return 'daily';
    }
    if (RegExp(r'\bngayon\b').hasMatch(heard) &&
        RegExp(
          r'\b(transaksyon|transaction|history|listahan|ipakita|basahin|filter|show)\b',
        ).hasMatch(heard)) {
      return 'daily';
    }
    return null;
  }

  static final RegExp _historyCategoryCue = RegExp(
    r'\b(ipakita|filter|show|basahin|read|kategorya|category|categori|'
    r'tungkol|patungkol|para sa|transactions?|on|for|sa)\b',
  );

  static final Map<int, List<String>> _historyCategoryAliases = {
    1: const [
      'pagkain',
      'pangkain',
      'food',
      'foods',
      'kain',
      'kainan',
      'lutong',
      'grocery',
    ],
    2: const [
      'pamasahe',
      'transpo',
      'transportation',
      'transport',
      'commute',
      'jeep',
      'trike',
      'bus',
      'sakay',
    ],
    3: const [
      'bills',
      'bill',
      'pills',
      'pils',
      'bayarin',
      'kuryente',
      'tubig',
      'rent',
      'upa',
    ],
    4: const [
      'gamot',
      'medicine',
      'health',
      'kalusugan',
      'ospital',
      'pharmacy',
      'botika',
    ],
    5: const [
      'others',
      'other',
      'general',
      'iba',
      'ibang',
      'pangkalahatan',
      'misc',
      'miscellaneous',
    ],
  };

  /// Saved name or Taglish/English alias (pagkain ↔ food) for history filters.
  static int? parseHistoryCategoryFilter(
    String input,
    Map<int, String> labels,
  ) {
    final heard = normalize(input);
    if (heard.isEmpty) return null;
    // Never treat "read current transaction" / "last transaction" as a category.
    if (isHistoryReadPageCommand(heard) || isHistoryLastTransactionAsk(heard)) {
      return null;
    }

    for (final entry in labels.entries) {
      final label = normalize(entry.value);
      if (label.isEmpty) continue;
      if (heard == label) return entry.key;
      if (RegExp('\\b${RegExp.escape(label)}\\b').hasMatch(heard) &&
          (_historyCategoryCue.hasMatch(heard) || wordCount(heard) <= 2)) {
        return entry.key;
      }
    }

    if (!_historyCategoryCue.hasMatch(heard) && wordCount(heard) > 2) {
      return null;
    }
    for (final entry in _historyCategoryAliases.entries) {
      for (final alias in entry.value) {
        if (RegExp('\\b${RegExp.escape(alias)}\\b').hasMatch(heard)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  /// User named a category ("tungkol sa…") that did not match a label or alias.
  static bool isUnknownHistoryCategoryAsk(
    String input,
    Map<int, String> labels,
  ) {
    final heard = normalize(input);
    if (heard.isEmpty) return false;
    if (parseHistoryCategoryFilter(heard, labels) != null) return false;
    if (isHistoryClearFiltersCommand(heard)) return false;
    final named = RegExp(
      r'(?:tungkol|patungkol)\s+(?:sa\s+)?([a-z]+)|'
      r'only about\s+([a-z]+)|'
      r'filter(?:\s+it)?\s+to\s+([a-z]+s?)|'
      r'(?:show|ipakita).+\bon\s+([a-z]+)|'
      r'(?:ung|yung)\s+([a-z]+)\s+lang',
    ).firstMatch(heard);
    if (named != null) {
      final token = [
        named.group(1),
        named.group(2),
        named.group(3),
        named.group(4),
        named.group(5),
      ].firstWhere((part) => part != null && part.isNotEmpty);
      if (RegExp(
        r'^(gastos|expenses?|transaksyon|transaction|kahapon|yesterday|'
        r'ngayon|today|lahat|all|pera|money)$',
      ).hasMatch(token!)) {
        return false;
      }
      return true;
    }
    return RegExp(
      r'\b(tungkol|patungkol|kategorya|category|categori)\b',
    ).hasMatch(heard);
  }

  static bool isHistoryTimeFilterHelpCommand(String input) {
    final heard = normalize(input);
    if (heard.isEmpty) return false;
    return RegExp(r'\b(filter|salaan|i-filter)\b').hasMatch(heard) &&
        RegExp(r'\b(time|panahon|period)\b').hasMatch(heard);
  }

  /// "Ipakita lahat" / reset — clears time and category so the user
  /// does not have to remember which filter is on.
  static bool isHistoryClearFiltersCommand(String input) {
    final heard = normalize(input);
    if (heard.isEmpty) return false;
    if (RegExp(r'^(lahat|all)$').hasMatch(heard)) return true;
    return RegExp(
      r'\b(ipakita(?:\s+mo)?(?:\s+(?:sakin|sa\s+akin))?[\s,]*lahat|'
      r'show(?:\s+me)?(?:\s+all)|clear\s+filters?|reset\s+filters?|'
      r'all\s+transactions|lahat\s+ng\s+transaksyon|'
      r'tanggalin\s+ang\s+filter|'
      r'(?:i\s+)?reset(?:\s+ang)?\s+(?:mga\s+)?(?:filter|salaan))\b',
    ).hasMatch(heard);
  }

  static bool isHistoryNextPageCommand(String input) {
    final heard = normalize(input);
    return RegExp(
      r'\b(next page|go forward|forward page|susunod na pahina|'
      r'sunod na pahina|susunod na page|next pahina|'
      r'basahin ang susunod)\b',
    ).hasMatch(heard) ||
        (RegExp(r'\bsusunod\b').hasMatch(heard) &&
            !RegExp(r'\b(linggo|buwan|taon|screen)\b').hasMatch(heard));
  }

  /// Pagination, not leave-screen. "Bumalik" still means go back.
  static bool isHistoryPreviousPageCommand(String input) {
    final heard = normalize(input);
    if (heard.isEmpty) return false;
    if (RegExp(r'\b(screen|settings|home|camera|menu)\b').hasMatch(heard) &&
        !RegExp(r'\b(page|pahina)\b').hasMatch(heard)) {
      return false;
    }
    return RegExp(
      r'\b(previous page|go back page|back page|prior page|'
      r'nakaraang pahina|nakaraang page|nakaarang page|nakaarang pahina|'
      r'previous pahina|'
      r'basahin ang nakaraang|'
      r'bumalik sa nakaraang?(?:\s+(?:page|pahina))?|'
      r'bumalik sa previous(?:\s+(?:page|pahina))?|'
      r'read(?:\s+the)?\s+previous page)\b',
    ).hasMatch(heard);
  }

  /// Short yes/no for confirmation overlays, including while the mic is held.
  static bool isOverlayConfirmYes(String input) {
    if (isConfirmYesUtterance(input)) return true;
    if (isConfirmNoUtterance(input) || isNoCommand(input)) return false;
    return wordCount(input) <= 4 && isYesCommand(input);
  }

  static bool isOverlayConfirmNo(String input) {
    if (isConfirmNoUtterance(input)) return true;
    if (isConfirmYesUtterance(input) || isYesCommand(input)) return false;
    return wordCount(input) <= 4 && isNoCommand(input);
  }

  /// "Ipakita lang" / filter — do not read items unless they also said read.
  static bool isHistoryFilterOnlyCommand(String input) {
    final heard = normalize(input);
    if (RegExp(r'\b(basahin|read)\b').hasMatch(heard)) return false;
    return RegExp(
      r'\b(ipakita|filter|show\s+only|show\s+lang)\b',
    ).hasMatch(heard);
  }

  /// Combined next/previous page + read. Free-form chaining is not supported.
  static bool isHistoryReadListCommand(String input) {
    final heard = normalize(input);
    if (isHistoryFilterOnlyCommand(heard)) return false;
    return RegExp(r'\b(basahin|read)\b').hasMatch(heard) ||
        RegExp(
          r'\b(transaksyon|transaction|transactions|history|listahan)\b',
        ).hasMatch(heard);
  }

  /// Short whole-utterance nav only — for screens that prefer text fill first.
  static bool isStrictWholeUtteranceNavCommand(String input) {
    final heard = normalize(input).trim();
    return RegExp(
      r'^(home|go home|main menu|sa simula|go back|back|bumalik|'
      r'cancel|kansela|settings|setting|camera|savings|wallet|ipon|'
      r'report|feedback|mag-?report|history|transactions|'
      r'accessibility|exit|quit|close(\s+app)?|isara(\s+ang\s+app)?)$',
    ).hasMatch(heard);
  }

  static bool isYesCommand(String input) {
    return RegExp(
      r'\b(yes|yeah|yep|confirm|ok|okay|oo|opo|sige|tuloy|go)\b',
    ).hasMatch(normalize(input));
  }

  static bool isNoCommand(String input) {
    return RegExp(
      r'\b(no|nope|cancel|stop|hindi|huwag|wag|kansela|kanselahin)\b',
    ).hasMatch(normalize(input));
  }

  /// Home/menu: "magkano pera ko" opens Savings, not Camera and not unknown.
  static bool isCurrentBalanceAsk(String input) {
    final text = normalize(input);
    if (text.isEmpty) return false;
    if (isFakeMoneyReportIntent(text)) return false;
    if (RegExp(
      r'\b(gastos|nagastos|ginastos|kahapon|yesterday|peke|pekeng|fake)\b',
    ).hasMatch(text)) {
      return false;
    }
    return RegExp(
      r'\b(magkano|pagkano|magkanu|balance|balanse|natitira|how much)\b',
    ).hasMatch(text);
  }

  /// "Gusto kong baguhin ung mga pangalan ng category" — open Rename
  /// Categories, not Settings. Reading the list is not this command.
  static bool isRenameCategoriesCommand(String input) {
    final text = normalize(input);
    if (text.isEmpty) return false;
    final wantsChange = RegExp(
      r'\b(baguhin|palitan|rename|i-?rename|change|update)\b',
    ).hasMatch(text);
    if (!wantsChange) return false;
    if (RegExp(r'\b(pangalan ko|my name|name ko)\b').hasMatch(text)) {
      return false;
    }
    if (RegExp(r'\b(kategor|categor)').hasMatch(text)) return true;
    // STT often drops the last word: "baguhin ang pangalan ng …"
    return RegExp(r'\bpangalan(\s+ng(\s+mga)?)?$').hasMatch(text);
  }

  static bool isSettingsCommand(String input) {
    final text = normalize(input);
    if (isAccessibilityCommand(text)) return false;
    final compact = text.replaceAll(' ', '');
    return RegExp(
          r'\b(settings|setting|preferences|configuration|config|'
          r'mga setting|mga settings)\b',
        ).hasMatch(text) ||
        RegExp(
          r'\b(open|go to|show|buksan|pumunta)\s+'
          r'(settings|setting|preferences|config)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'settings',
          'setting',
          'setthings',
          'setthing',
          'seatings',
          'settingpage',
          'opensettings',
          'gotosettings',
          'preferences',
          'configuration',
          'config',
        ]);
  }

  static bool isAccessibilityCommand(String input) {
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');
    return RegExp(
          r'\b(accessibility|access\s+settings?|voice\s+settings?|tts\s+settings?|'
          r'mga\s+accessibility|mga\s+setting\s+ng\s+boses)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'accessibility',
          'accessibilitysettings',
          'accessibilitysetting',
          'accesssettings',
          'voicesettings',
          'ttssettings',
        ]);
  }

  /// "Ibalik sa dati" / "balik sa default" restores values. Not navigation.
  static bool isRestorePreviousStateCommand(String input) {
    final text = normalize(input);
    if (text.isEmpty) return false;
    return RegExp(
      r'\b(?:i-?balik|ibalik|balik)(?:\s+\w+){0,4}\s+sa\s+(?:dati|default|original|una)\b|'
      r'\brestore\s+(?:to\s+)?(?:the\s+)?(?:dati|default|original)\b|'
      r'\breset(?:\s+to)?(?:\s+the)?\s+default\b|'
      r'\bset(?:\s+it)?(?:\s+to)?\s+default\b|'
      r'\bi[\s-]*reset mo uli\b|'
      r'\bi[\s-]*reset(?:\s+mo)?(?:\s+ang)?(?:\s+mga)?(?:\s+pangalan|names?)\b|'
      r'\bchange to default\b|'
      r'\breset(?:\s+(?:the\s+|all\s+)?)?(?:mga\s+)?(?:kategor|categor|names?|pangalan)\b',
    ).hasMatch(text);
  }

  /// Whole-utterance go-back. "Bumalik" / "bumalik sa nakaraang page" count.
  /// "Nakaraang pahina" is pagination, not leave-screen. "Ibalik sa dati" does not.
  static bool isGoBackCommand(String input) {
    if (isRestorePreviousStateCommand(input)) return false;
    final text = normalize(input);
    if (text.isEmpty) return false;
    if (RegExp(r'\bibalik\b').hasMatch(text)) return false;
    // "Bumalik sa nakaraang page" is pagination, not leave-screen.
    if (isHistoryPreviousPageCommand(text)) {
      return false;
    }
    if (isHistoryNextPageCommand(text) &&
        !RegExp(r'\b(bumalik|go back)\b').hasMatch(text)) {
      return false;
    }
    return RegExp(
          r'\b(go back|bumalik|pabalik)\b|'
          r'\b(?:previous|nakaraang|nakaarang)\s+screen\b',
        ).hasMatch(text) ||
        (RegExp(r'\bback\b').hasMatch(text) &&
            !RegExp(r'\b(flash|callback|backup)\b').hasMatch(text)) ||
        (RegExp(r'\bbalik\b').hasMatch(text) &&
            RegExp(r'\b(page|screen|pahina|settings|home)\b').hasMatch(text));
  }

  static bool isHomeCommand(String input) {
    if (isRestorePreviousStateCommand(input)) return false;
    if (isGoBackCommand(input) &&
        !RegExp(r'\b(home|main menu|sa simula)\b').hasMatch(normalize(input))) {
      return false;
    }
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');
    return RegExp(
          r'\b(go home|home|main menu|sa simula|'
          r'punta sa home|punta sa menu)\b',
        ).hasMatch(text) ||
        RegExp(r'\b(go|back|return|bumalik)\s+(home|menu|simula)\b')
            .hasMatch(text) ||
        _containsAny(compact, [
          'gohome',
          'home',
          'mainmenu',
          'homemenu',
          'backhome',
          'returnhome',
          'gobackhome',
          'sasimula',
        ]);
  }

  static bool isSubmitCommand(String input) {
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');
    return RegExp(
          r'\b(submit|submits|summit|isubmit|isumite|send|send report|submit report|ipadala|ipasa|finish|done)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'submit',
          'isubmit',
          'isumite',
          'sendreport',
          'submitreport',
          'ipadala',
          'finish',
          'done',
        ]);
  }

  static bool _containsAny(String text, List<String> terms) {
    for (final term in terms) {
      if (text.contains(term)) return true;
    }
    return false;
  }

  static bool _containsAnyWord(String text, List<String> words) {
    for (final word in words) {
      if (RegExp('\\b$word\\b').hasMatch(text)) return true;
    }
    return false;
  }

  static int? extractCategoryId(String input) {
    final match = RegExp(r'\b([1-5])\b').firstMatch(normalize(input));
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static int? _extractCategoryIdFlexible(String input) {
    final text = normalize(input);
    final digit = extractCategoryId(text);
    if (digit != null) return digit;

    const numberWords = <String, int>{
      'one': 1,
      'won': 1,
      'first': 1,
      'una': 1,
      'unang': 1,
      'panguna': 1,
      'umpisa': 1,
      'isa': 1,
      '1st': 1,
      'two': 2,
      'second': 2,
      'pangalawa': 2,
      'pangalawang': 2,
      '2nd': 2,
      'three': 3,
      'tree': 3,
      'third': 3,
      'pangatlo': 3,
      'pangatlong': 3,
      '3rd': 3,
      'four': 4,
      'fourth': 4,
      'pangapat': 4,
      'pang-apat': 4,
      '4th': 4,
      'five': 5,
      'fifth': 5,
      'last': 5,
      'huli': 5,
      'panglima': 5,
      'panghuli': 5,
      '5th': 5,
    };

    if (RegExp(r'\bsunod(?:\s+ng)?\s+una\b').hasMatch(text)) {
      return 2;
    }

    for (final entry in numberWords.entries) {
      if (RegExp('\\b${entry.key}\\b').hasMatch(text)) {
        return entry.value;
      }
    }

    return null;
  }

  static String? extractNameFromCommand(String input) {
    final text = normalize(input);
    final patterns = [
      RegExp(
        r'^(?:my name is|name is|name\s+is|set name(?:\s+(?:to|as|is))?|'
        r'set my name(?:\s+(?:to|as|is))?|change name(?:\s+(?:to|as|is))?|'
        r'update name(?:\s+(?:to|as|is))?|pangalan ko ay|ang pangalan ko ay|'
        r'palitan(?:\s+ang)?\s+pangalan(?:\s+(?:ko|sa))?)\s+(.+)$',
      ),
      RegExp(r'^(?:name)\s+(.+)$'),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(text);
      if (match != null) {
        final cleaned = _cleanExtractedName(match.group(1)!);
        if (cleaned == null) return null;
        return _toTitleCase(cleaned);
      }
    }

    if (text.split(' ').length == 1 &&
        text.length >= 2 &&
        !_nameCommandWords.contains(text)) {
      return _toTitleCase(text);
    }
    return null;
  }

  static String? _cleanExtractedName(String value) {
    var candidate = normalize(value);
    candidate = candidate.replaceFirst(
      RegExp(
        r'^(?:my name is|name is|set name(?:\s+(?:to|as|is))?|change name(?:\s+(?:to|as|is))?|update name(?:\s+(?:to|as|is))?)\s+',
      ),
      '',
    );
    candidate = candidate.replaceFirst(RegExp(r'^(?:to|as|is)\s+'), '');

    if (candidate.isEmpty) return null;
    if (_nameCommandWords.contains(candidate)) return null;

    return candidate;
  }

  static ({String action, int? categoryId})? parseActionCommand(String input) {
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');
    final namedCategoryId = detectNamedCategoryId(text);
    final hasPesoAmount = RegExp(
      r'\d+(?:\.\d+)?\s*(?:peso|pesos|php)|'
      r'\b(?:peso|pesos|php)\b',
    ).hasMatch(text);
    final categoryId = namedCategoryId ??
        (hasPesoAmount ? null : _extractCategoryIdFlexible(text));

    if (_containsAnyWord(text, [
          'cancel',
          'cance',
          'canel',
          'dismiss',
          'close',
          'kansela',
        ]) ||
        _containsAny(compact, [
          'cancel',
          'cance',
          'cansel',
          'canel',
          'dismiss',
          'close',
          'kansela',
        ])) {
      return (action: 'cancel', categoryId: null);
    }

    if (_containsAnyWord(text, ['save', 'deposit', 'add', 'ipon', 'dagdag']) ||
        _containsAny(compact, [
          'save',
          'safe',
          'sabe',
          'deposit',
          'deposits',
          'ipon',
          'magipon',
          'dagdag',
        ])) {
      return (action: 'deposit', categoryId: categoryId);
    }

    if (_containsAnyWord(text, [
          'withdraw',
          'expense',
          'subtract',
          'deduct',
          'spend',
          'gastos',
          'bawas',
        ]) ||
        _containsAny(compact, [
          'withdraw',
          'withdrow',
          'widraw',
          'withdrw',
          'withdra',
          'withdrawal',
          'expense',
          'subtract',
          'deduct',
          'gastos',
          'gastosan',
          'bawas',
        ])) {
      return (action: 'withdraw', categoryId: categoryId);
    }

    return null;
  }

  static const String counterfeitCategoryLabel =
      'Report Questioned / Counterfeit Currency';

  /// App-wide navigation destinations used by [handleGlobalVoiceCommand].
  static String? parseGlobalNavIntent(String input) {
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');

    // Exit must name the app — avoid mid-sentence "isara"/"quit".
    if (isExitAppCommand(text) || compact == 'sarana') {
      return 'exit';
    }

    // Name home before Back so "Bumalik sa home" opens the home menu.
    if ((isHomeCommand(text) ||
            RegExp(
              r'\b(go home|main menu|home menu|sa simula|punta sa home|'
              r'bumalik sa home)\b',
            ).hasMatch(text) ||
            _containsAny(compact, [
              'gohome',
              'mainmenu',
              'homemenu',
              'backhome',
              'returnhome',
              'gobackhome',
              'bumaliksahome',
              'bumalikhome',
              'sasimula',
            ])) &&
        !RegExp(r'\b(rename|change name)\b').hasMatch(text)) {
      return 'home';
    }

    if (isRestorePreviousStateCommand(text)) {
      return null;
    }

    if (isHistoryPreviousPageCommand(text) ||
        isHistoryClearFiltersCommand(text) ||
        isHistoryReadPageCommand(text) ||
        isHistoryLastTransactionAsk(text)) {
      return null;
    }

    if (RegExp(
          r'\b(transaction history|transactions|history|kasaysayan|'
          r'mga transaksyon|nakaraang transaksyon)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'transactionhistory',
          'transactions',
          'history',
          'kasaysayan',
          'mgatransaksyon',
        ]) ||
        isHistoryTimeFilterHelpCommand(text) ||
        (RegExp(r'\b(gastos|expenses?)\b').hasMatch(text) &&
            RegExp(
              r'\b(ipakita|show|filter|basahin)\b',
            ).hasMatch(text)) ||
        (RegExp(
              r'\b(tungkol|patungkol|only about|filter it to)\b',
            ).hasMatch(text) &&
            !isFakeMoneyReportIntent(text) &&
            !parseReportCommand(text))) {
      return 'history';
    }

    if (isFakeMoneyReportIntent(text) || parseReportCommand(text)) {
      return 'report';
    }

    if (RegExp(
          r'\b(camera|currency|detect|scan|recognize|recognise|recognition|'
          r'kuha|kunan|mag-?scan|i-?scan|kilalanin|scanner|'
          r'what money i am holding|money i am holding)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'camera',
          'currency',
          'detect',
          'detection',
          'scan',
          'recognize',
          'recognise',
          'recognition',
          'kuha',
          'kunan',
          'magscan',
          'iscan',
          'kilalanin',
          'scanner',
        ])) {
      return 'camera';
    }

    // Wallet Check chat — before bare "wallet" → savings.
    if (RegExp(
          r'\b(wallet\s*check|check\s*(?:my\s*)?wallet|suriin(?:\s+ang)?\s+wallet|'
          r'ask\s*(?:the\s*)?ai|open\s*(?:the\s*)?ai|wallet\s*ai|money\s*ai|'
          r'chat\s*bots?|ai\s*chat|ai\s*assistant|sonarsight\s*ai|'
          r'artificial\s*intelligence)\b',
        ).hasMatch(text) ||
        RegExp(r'\bai\b').hasMatch(text) ||
        _containsAny(compact, [
          'walletcheck',
          'checkwallet',
          'checkmywallet',
          'suriinangwallet',
          'suriinwallet',
          'askai',
          'asktheai',
          'openai',
          'walletai',
          'moneyai',
          'chatbot',
          'chatbots',
          'aichat',
          'aiassistant',
          'sonarsightai',
        ]) ||
        compact == 'ai') {
      return 'wallet_check';
    }

    if (isCurrentBalanceAsk(text) ||
        RegExp(
          r'\b(savings|wallet|ipon|balance|saving management|alkansya|'
          r'pitaka|ipunan|expense tracker|money tracker|gastusin)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'savings',
          'wallet',
          'ipon',
          'balance',
          'savingmanagement',
          'alkansya',
          'pitaka',
          'expensetracker',
          'moneytracker',
          'gastusin',
        ])) {
      return 'savings';
    }

    if (isAccessibilityCommand(text)) {
      return 'accessibility';
    }

    if (isRenameCategoriesCommand(text) || parseCategoryRename(text) != null) {
      return 'rename_categories';
    }

    if (isSettingsCommand(text) ||
        RegExp(r'\b(customize|labels)\b').hasMatch(text) ||
        _containsAny(compact, ['customize', 'labels'])) {
      return 'settings';
    }

    // Back is last so a later destination ("go back … open my wallet") wins.
    if (isGoBackCommand(text) ||
        _containsAny(compact, ['goback', 'bumalik', 'pabalik'])) {
      return 'back';
    }

    return null;
  }

  /// Whole-utterance destinations only. Used while dictating a report so
  /// "kunan" / "scan" inside a story cannot yank the user to Camera.
  static String? parseStrictGlobalNavIntent(String input) {
    final heard = normalize(input).trim();
    if (heard.isEmpty) return null;
    if (RegExp(r'^(camera|scan|i-?scan|mag-?scan)$').hasMatch(heard)) {
      return 'camera';
    }
    if (RegExp(r'^(home|go home|main menu|sa simula)$').hasMatch(heard)) {
      return 'home';
    }
    if (RegExp(
      r'^(wallet\s*check|check\s*wallet|suriin(?:\s+ang)?\s+wallet|'
      r'chat\s*bots?|ask\s*ai|ai)$',
    ).hasMatch(heard)) {
      return 'wallet_check';
    }
    if (RegExp(r'^(savings|wallet|ipon|alkansya|pitaka)$').hasMatch(heard)) {
      return 'savings';
    }
    if (RegExp(
      r'^(history|kasaysayan|transactions|mga transaksyon)$',
    ).hasMatch(heard)) {
      return 'history';
    }
    if (RegExp(r'^(settings|setting|mga setting)$').hasMatch(heard)) {
      return 'settings';
    }
    if (RegExp(r'^(accessibility)$').hasMatch(heard)) {
      return 'accessibility';
    }
    return null;
  }

  static ({String destination, bool exitApp})? parseNavigationCommand(
    String input,
  ) {
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');

    if (RegExp(
          r'\b(exit|quit|close|close app|quit app|sara|labas|isara)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'exit',
          'quit',
          'close',
          'closeapp',
          'quitapp',
          'sara',
          'isara',
        ])) {
      return (destination: 'exit', exitApp: true);
    }

    if (isRestorePreviousStateCommand(text)) {
      return null;
    }

    if (isGoBackCommand(text) ||
        _containsAny(compact, [
          'goback',
          'bumalik',
        ])) {
      return (destination: 'back', exitApp: false);
    }

    if (isHomeCommand(text)) {
      return (destination: 'home', exitApp: false);
    }

    if (RegExp(
          r'\b(camera|currency|detect|scan|recognize|recognise|recognition|'
          r'kuha|kunan|mag-?scan|kilalanin)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'camera',
          'currency',
          'detect',
          'detection',
          'scan',
          'recognize',
          'recognise',
          'recognition',
          'recognizecurrency',
          'recognisecurrency',
          'kuha',
          'kunan',
          'magscan',
          'kilalanin',
        ])) {
      return (destination: 'camera', exitApp: false);
    }

    if (isCurrentBalanceAsk(text) ||
        RegExp(
          r'\b(savings|saving management|summary|transaction|balance|'
          r'expense|expenses|ipon|alkansya|pitaka)\b',
        ).hasMatch(text) ||
        _containsAny(compact, [
          'savings',
          'savingmanagement',
          'summary',
          'transaction',
          'transactions',
          'balance',
          'expense',
          'expenses',
          'ipon',
          'alkansya',
          'pitaka',
        ])) {
      return (destination: 'savings', exitApp: false);
    }

    if (isRenameCategoriesCommand(text)) {
      return (destination: 'rename_categories', exitApp: false);
    }

    if (isSettingsCommand(text) ||
        RegExp(r'\b(labels|customize)\b').hasMatch(text) ||
        _containsAny(compact, [
          'settings',
          'setting',
          'setthings',
          'setthing',
          'seatings',
          'labels',
          'customize',
        ])) {
      return (destination: 'settings', exitApp: false);
    }

    return null;
  }

  static String? parseCameraCommand(String input) {
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');

    // Session verbs that contain "scan" must not become a shutter press.
    if (RegExp(
      r'\b(scan\s+another|another\s+scan|finish(?:ed)?\s+scan|done\s+(?:with\s+)?scan|'
      r'tapos(?:\s+na)?(?:\s+(?:mag-?scan|sa\s+scan))?|scan\s+more|mag-?scan\s+pa)\b',
    ).hasMatch(text)) {
      return null;
    }

    if (_containsAnyWord(text, [
          'scan',
          'capture',
          'shutter',
          'detect',
          'kuha',
          'kunan',
        ]) ||
        _containsAny(compact, [
          'scan',
          'capture',
          'shutter',
          'detect',
          'takepicture',
          'kuha',
          'kunan',
          'magscan',
        ])) {
      return 'capture';
    }

    if (_containsAnyWord(text, ['back', 'home', 'menu', 'balik', 'bumalik']) ||
        RegExp(r'\b(main menu|home menu|sa simula)\b').hasMatch(text) ||
        _containsAny(compact, [
          'back',
          'goback',
          'home',
          'mainmenu',
          'homemenu',
          'balik',
          'bumalik',
        ])) {
      return 'back';
    }

    if (_containsAnyWord(text, ['flash']) ||
        _containsAny(compact, ['flash']) ||
        RegExp(r'\b(ilaw|flashlight)\b').hasMatch(text)) {
      if (_containsAnyWord(text, [
            'off',
            'close',
            'patay',
            'patayin',
            'isara',
          ]) ||
          _containsAny(compact, [
            'flashoff',
            'turnoff',
            'closeflash',
            'patayinflash',
            'patayinmoungflash',
            'isaraflash',
            'isaramoangflash',
          ])) {
        return 'flash_off';
      }
      if (_containsAnyWord(text, ['on', 'open', 'bukas', 'buksan']) ||
          _containsAny(compact, [
            'flashon',
            'turnon',
            'openflash',
            'buksanflash',
            'buksanmoungflash',
          ])) {
        return 'flash_on';
      }
      return 'flash_toggle';
    }

    return null;
  }

  static bool parseReportCommand(String input) {
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');
    // Word boundaries only: compact "ulat" used to fire inside "nakasulat".
    return _containsAnyWord(text, [
          'report',
          'ireport',
          'irereport',
          'feedback',
          'reklamo',
          'ulat',
        ]) ||
        RegExp(
          r'\b(open|show|go to|pumunta|buksan)\s+'
          r'(report|feedback|mag-?report|reklamo|ulat)\b',
        ).hasMatch(text) ||
        RegExp(r'\b(mag-?report|may report|i-?re-?port)\b').hasMatch(text) ||
        _containsAny(compact, [
          'sendreport',
          'submitreport',
          'openreport',
          'showreport',
          'gotofeedback',
          'reportproblem',
          'magreport',
          'mayreport',
          'ireport',
          'irereport',
        ]);
  }

  static String? parseReportCategory(String input) {
    final text = normalize(input);
    final byNumber = _extractCategoryIdFlexible(text);
    if (byNumber != null && reportCategoryLabels.containsKey(byNumber)) {
      return reportCategoryLabels[byNumber];
    }

    if (_containsAnyWord(text, ['bug', 'bag', 'error', 'issue', 'problem'])) {
      return reportCategoryLabels[1];
    }
    if (_containsAnyWord(text, [
      'suggestion',
      'suhestiyon',
      'mungkahi',
      'idea',
      'ideya',
      'improve',
      'feature',
    ])) {
      return reportCategoryLabels[2];
    }
    if (_containsAnyWord(text, [
      'accessibility',
      'accessible',
      'usability',
      'voice',
      'screen reader',
      'access',
      'talkback',
      'layout',
      'button',
    ])) {
      return reportCategoryLabels[3];
    }
    if (_containsAnyWord(text, [
      'performance',
      'slow',
      'lag',
      'delay',
      'other',
      'others',
      'general',
      'misc',
    ])) {
      return reportCategoryLabels[4];
    }
    if (isFakeMoneyReportIntent(text)) {
      return counterfeitCategoryLabel;
    }

    return null;
  }

  /// True for fake-money / scam reports so we can skip the report chooser.
  ///
  /// "Meron akong irereport na pera" has no "peke" word — in this app, money
  /// plus report still means the counterfeit flow, not app feedback.
  static bool isFakeMoneyReportIntent(String input) {
    final text = normalize(input);
    if (text.isEmpty) return false;
    // Distinct from STT "scan"/"scam" — "scammed" is a counterfeit report.
    if (RegExp(r'\b(got scammed|i got scammed|scammed)\b').hasMatch(text)) {
      return true;
    }
    if (RegExp(
      r'\b('
      r'pe[kc][ei](?:ng?)?\s*(pera|perang|barya|bill|money|peso|pesos|piso)|'
      r'fake\s*(money|bill|coin|peso|pesos)|'
      r'counterfeit|questioned\s*(money|bill|currency|note)|'
      r'scam\s+(money|bill|peso|pesos|pera|barya)|'
      r'forged\s*(money|bill|peso)?'
      r')\b',
    ).hasMatch(text)) {
      return true;
    }
    final mentionsMoney = RegExp(
      r'\b(money|pera|perang|bill|coin|barya|peso|pesos|piso|currency)\b',
    ).hasMatch(text);
    final mentionsFake = _containsAnyWord(text, [
      'counterfeit',
      'fake',
      'questioned',
      'forged',
      'estafa',
    ]) ||
        // Tolerates STT drift on "peke/pekeng" (peking, pecking, peki, pakeng).
        RegExp(r'\b(pe[kc][ei](?:ng?)?|pake(?:ng?)?)\b').hasMatch(text) ||
        RegExp(r'\bhindi totoo(?:ng)?\b').hasMatch(text);
    // Bare "scam" alone is STT for "scan"; only count with money words via regex above.
    if (RegExp(r'\bscam\b').hasMatch(text) && mentionsMoney) {
      return true;
    }
    if (mentionsFake && (mentionsMoney || parseReportCommand(text))) {
      return true;
    }
    if (mentionsMoney &&
        parseReportCommand(text) &&
        !_looksLikeAppFeedbackReport(text)) {
      return true;
    }
    return false;
  }

  static bool _looksLikeAppFeedbackReport(String text) {
    return RegExp(
      r'\b('
      r'feedback|bug|app|application|suggestion|feature|'
      r'crash|layout|button|usability|accessibility|talkback'
      r')\b',
    ).hasMatch(text);
  }

  static String? reportScreenCategoryForUtterance(String input) {
    if (isFakeMoneyReportIntent(input)) return counterfeitCategoryLabel;
    final text = normalize(input);
    // Skip the chooser when the user clearly named app feedback / fake money.
    // Bare "I have a report" / "issue" still opens the type chooser.
    if (_looksLikeAppFeedbackReport(text) &&
        (parseReportCommand(text) ||
            RegExp(r'\b(app|application)\b').hasMatch(text))) {
      return parseReportCategory(input) ?? reportCategoryLabels[4];
    }
    if (parseReportCommand(text) &&
        RegExp(r'\b(app|application)\b').hasMatch(text)) {
      return parseReportCategory(input) ?? reportCategoryLabels[4];
    }
    return null;
  }

  static String? parseOtherReportCategoryDetail(String input) {
    var text = normalize(input);
    text = text.replaceFirst(RegExp(r'^(?:other|others)\b'), '').trim();
    text = text
        .replaceFirst(
          RegExp(
            r'^(?:category|problem|issue|concern|bug|it is|its|it s|is)\b',
          ),
          '',
        )
        .trim();

    if (text.isEmpty) return null;
    if (isHelpCommand(text) ||
        isSettingsCommand(text) ||
        isHomeCommand(text) ||
        isSubmitCommand(text) ||
        RegExp(
          r'\b(back|next|continue|skip|allow|don t allow|dont allow)\b',
        ).hasMatch(text)) {
      return null;
    }

    final parsedCategory = parseReportCategory(text);
    if (parsedCategory != null && parsedCategory != reportCategoryLabels[4]) {
      return null;
    }

    return _toTitleCaseWords(text);
  }

  static String _toTitleCaseWords(String input) {
    return input
        .split(' ')
        .where((word) => word.isNotEmpty)
        .map((word) => word[0].toUpperCase() + word.substring(1))
        .join(' ');
  }

  static String? parseSystemControlCommand(String input) {
    final text = normalize(input);
    final compact = text.replaceAll(' ', '');

    if (_containsAnyWord(text, ['reset', 'restart']) ||
        _containsAny(compact, [
          'reset',
          'restart',
          'resetdetection',
          'restartdetection',
        ])) {
      return 'reset';
    }

    if ((_containsAnyWord(text, [
              'turn off',
              'disable',
              'i-off',
              'patayin',
              'pataying',
            ]) ||
            _containsAny(compact, [
              'turnoff',
              'disable',
              'ioff',
              'patayin',
              'pataying',
            ])) &&
        (_containsAnyWord(text, ['tts', 'speech']) ||
            _containsAny(compact, ['tts', 'texttospeech', 'speech']))) {
      return 'tts_off';
    }

    if ((_containsAnyWord(text, [
              'turn on',
              'enable',
              'i-on',
              'ion',
              'buksan',
            ]) ||
            _containsAny(compact, ['turnon', 'enable', 'ion', 'buksan'])) &&
        (_containsAnyWord(text, ['tts', 'speech']) ||
            _containsAny(compact, [
              'tts',
              'texttospeech',
              'texttospeech',
              'speech',
            ]))) {
      return 'tts_on';
    }

    if ((_containsAnyWord(text, [
              'turn off',
              'disable',
              'i-off',
              'patayin',
              'pataying',
            ]) ||
            _containsAny(compact, [
              'turnoff',
              'disable',
              'ioff',
              'patayin',
              'pataying',
            ])) &&
        (_containsAnyWord(text, ['voice', 'command', 'commands']) ||
            _containsAny(compact, ['voicecommand', 'voicecommands']))) {
      return 'voice_off';
    }

    return null;
  }

  static ({int id, String label})? parseCategoryRename(String input) {
    final text = normalize(input);
    final patterns = <RegExp>[
      RegExp(
        r'\b(?:set|change|update)\s+(?:the\s+)?category\s+(?:number\s+)?([1-5]|one|two|three|four|five|tree|won|first|second|third|fourth|fifth|last)\s+(?:to|as|into)\s+(.+)$',
      ),
      RegExp(
        r'\bcategory\s+(?:number\s+)?([1-5]|one|two|three|four|five|tree|won|first|second|third|fourth|fifth|last)\s+(?:to|as|is)\s+(.+)$',
      ),
      RegExp(
        r'\b(?:set|change|update)\s+(?:the\s+)?(first|second|third|fourth|fifth|last|1st|2nd|3rd|4th|5th)\s+(?:category\s+)?(?:to|as|into)\s+(.+)$',
      ),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(text);
      if (match == null) continue;

      final id = _extractCategoryIdFlexible(match.group(1) ?? '');
      final label = match.group(2)?.trim();
      if (id == null || label == null || label.isEmpty) {
        continue;
      }

      return (id: id, label: _toTitleCase(label));
    }

    final tagalog = RegExp(
      r'\b(?:gawin\s+mong?|gawing|gawin\s+na)\s+'
      r'(.+?)\s+(?:nung|noong|niyung|ang|yung|ung|ng)\s+'
      r'(unang|una|panguna|umpisa|first|pangalawa|pangalawang|second|'
      r'pangatlo|pangatlong|third|pangapat|pang-apat|fourth|'
      r'panglima|fifth|huli|huling|panghuli|last|'
      r'1st|2nd|3rd|4th|5th|1|2|3|4|5|one|two|three|four|five)\b',
    ).firstMatch(text);
    if (tagalog != null) {
      final id = _extractCategoryIdFlexible(tagalog.group(2) ?? '');
      final label = tagalog.group(1)?.trim();
      if (id != null && label != null && label.isNotEmpty) {
        return (id: id, label: _toTitleCase(label));
      }
    }

    final updateOrdinal = RegExp(
      r'\b(?:i[- ]?update|update)\s+(?:mo\s+)?'
      r'(?:ung|yung|ang|the)?\s*'
      r'(unang|una|panguna|first|pangalawa|second|pangatlo|third|'
      r'pangapat|fourth|panglima|fifth|huli|last|1st|2nd|3rd|4th|5th|'
      r'1|2|3|4|5)\s+'
      r'(?:at\s+)?(?:gawin\s+mong?|gawing|to)\s+(.+)$',
    ).firstMatch(text);
    if (updateOrdinal != null) {
      final id = _extractCategoryIdFlexible(updateOrdinal.group(1) ?? '');
      final label = updateOrdinal.group(2)?.trim();
      if (id != null && label != null && label.isNotEmpty) {
        return (id: id, label: _toTitleCase(label));
      }
    }

    return null;
  }

  static int? parseCategoryChoice(String input) {
    final text = normalize(input);
    final bare = parseBareOrdinalChoice(text);
    if (bare != null) return bare;
    final named = detectNamedCategoryId(text);
    if (named != null) return named;
    final directMatch = RegExp(
      r'\b(?:category|save\s+to|withdraw\s+to|to\s+category)\s*(?:number\s+)?([1-5]|one|two|three|four|five|tree|won)\b',
    ).firstMatch(text);
    if (directMatch != null) {
      final matchedId = _extractCategoryIdFlexible(directMatch.group(1) ?? '');
      if (matchedId != null) return matchedId;
    }

    return _extractCategoryIdFlexible(text);
  }

  /// Short STT tokens used after a scan when choosing a numbered category.
  static int? parseBareOrdinalChoice(String input) {
    final text = normalize(input).trim();
    const map = <String, int>{
      'is': 1,
      'isa': 1,
      'una': 1,
      'unang': 1,
      'panguna': 1,
      'first': 1,
      'one': 1,
      'pangalawa': 2,
      'pangalawang': 2,
      'second': 2,
      'two': 2,
      'pangatlo': 3,
      'pangatlong': 3,
      'pnhgtlo': 3,
      'third': 3,
      'three': 3,
      'pangapat': 4,
      'pangapt': 4,
      'pang-apat': 4,
      'fourth': 4,
      'four': 4,
      'panglima': 5,
      'panghuli': 5,
      'fifth': 5,
      'five': 5,
      'huli': 5,
      'last': 5,
    };
    return map[text];
  }

  /// Wallet bucket from a spoken name, including STT like "pills" for Bills.
  static int? detectNamedCategoryId(String input) {
    final heard = normalize(input);
    if (heard.isEmpty) return null;
    for (final entry in _historyCategoryAliases.entries) {
      for (final alias in entry.value) {
        if (RegExp('\\b${RegExp.escape(alias)}\\b').hasMatch(heard)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  /// Read the transactions currently on this history page.
  static bool isHistoryReadPageCommand(String input) {
    final heard = normalize(input);
    if (heard.isEmpty) return false;
    return RegExp(
          r'\b(read(?:\s+the)?(?:\s+current)?\s+page|'
          r'red(?:\s+the)?(?:\s+current)?\s+page|'
          r'read this page|basahin ang pahina|'
          r'read(?:\s+the)?(?:\s+current)?\s+transactions?|'
          r'basahin ang(?:\s+mga)?\s+transaksyon|'
          r'basahin mo(?:\s+ang)?(?:\s+mga)?(?:\s+(?:transaksyon|pahina))?|'
          r'sabihin(?:\s+mo)?(?:\s+ang)?(?:\s+mga)?(?:\s+transaksyon)|'
          r'anong(?:\s+mga)?\s+transaksyon|'
          r'read(?:\s+the)?(?:\s+transactions?)|'
          r'ano(?:ng)?(?:\s+ang)?(?:\s+nasa)?(?:\s+pahina))\b',
        ).hasMatch(heard) ||
        RegExp(r'^(basahin|read|red)$').hasMatch(heard);
  }

  /// "What's my last transaction" and Taglish equivalents on the history screen.
  static bool isHistoryLastTransactionAsk(String input) {
    final heard = normalize(input);
    if (heard.isEmpty) return false;
    return RegExp(
      r'\b('
      r'(?:what(?:\s+is|\s+was)?|whats)\s+(?:my\s+)?'
      r'(?:last|latest|most recent)\s+transactions?|'
      r'(?:last|latest|most recent)\s+transactions?|'
      r'huling\s+transaksyon|pinakabagong\s+transaksyon|'
      r'ano(?:ng)?(?:\s+ang)?\s+huling\s+transaksyon'
      r')\b',
    ).hasMatch(heard);
  }

  static int? parseCategoryChoiceWithLabels(
    String input,
    Map<int, String> labels,
  ) {
    final text = normalize(input);
    final byId = parseCategoryChoice(text);
    if (byId != null) return byId;

    String? extractedCategoryTarget() {
      final match = RegExp(
        r'\b(?:save|deposit|withdraw)\s+to\s+(?:category\s+)?([a-z][a-z0-9\s]{1,30})$',
      ).firstMatch(text);
      if (match != null) {
        return normalize(match.group(1) ?? '');
      }

      final categoryMatch = RegExp(
        r'\bcategory\s+([a-z][a-z0-9\s]{1,30})$',
      ).firstMatch(text);
      if (categoryMatch != null) {
        return normalize(categoryMatch.group(1) ?? '');
      }

      return null;
    }

    final spokenTarget = extractedCategoryTarget();

    for (final entry in labels.entries) {
      final label = normalize(entry.value);
      if (label.isEmpty) continue;
      if (RegExp('\\b${RegExp.escape(label)}\\b').hasMatch(text)) {
        return entry.key;
      }
      if (spokenTarget != null && spokenTarget.isNotEmpty) {
        if (spokenTarget == label ||
            label.contains(spokenTarget) ||
            spokenTarget.contains(label)) {
          return entry.key;
        }
      }
    }

    // Category 5 is the catch-all default; keep aliases even after rename.
    const category5Aliases = <String>{
      'others',
      'other',
      'general',
      'iba',
      'ibang',
      'pangkalahatan',
      'misc',
      'miscellaneous',
    };
    if (category5Aliases.any((alias) => RegExp('\\b$alias\\b').hasMatch(text))) {
      return 5;
    }
    if (spokenTarget != null && category5Aliases.contains(spokenTarget)) {
      return 5;
    }

    return null;
  }

  static ({int id, String label})? parseCategoryRenameWithLabels(
    String input,
    Map<int, String> labels,
  ) {
    final text = normalize(input);
    final byId = parseCategoryRename(text);
    if (byId != null) return byId;

    final match = RegExp(
      r'\b(?:change|update)\s+(.+?)\s+(?:to|as|into)\s+(.+)$',
    ).firstMatch(text);
    if (match == null) return null;

    final categoryTarget = normalize(match.group(1) ?? '');
    final nextLabel = (match.group(2) ?? '').trim();
    if (categoryTarget.isEmpty || nextLabel.isEmpty) return null;

    for (final entry in labels.entries) {
      final label = normalize(entry.value);
      if (label.isEmpty) continue;
      if (categoryTarget == label ||
          categoryTarget == 'category ${entry.key}') {
        return (id: entry.key, label: _toTitleCase(nextLabel));
      }
    }

    return null;
  }

  static bool isRepeatCommand(String input) {
    final text = normalize(input);
    return RegExp(r'\b(repeat|again|say again|repeat that)\b').hasMatch(text);
  }

  static String _toTitleCase(String value) {
    final words = value.trim().split(RegExp(r'\s+'));
    return words
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
}
