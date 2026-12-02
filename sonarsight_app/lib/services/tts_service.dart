import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';

import '../database/database_helper.dart';
import '../utils/app_log.dart';
import '../utils/app_strings.dart';
import 'accessible_announce.dart';
import 'tts_message_helper.dart';

class _TtsUtterance {
  final String text;
  final Completer<void> done = Completer<void>();

  _TtsUtterance(this.text);
}

/// App-wide TTS engine with a serial speech queue.
///
/// Screens should call [speak] / [stop] / [initialize] on [instance].
/// Pass [speak]'s [interrupt] as true to stop current audio before speaking;
/// otherwise the utterance is queued behind pending speech.
class TtsService {
  TtsService._();

  static final TtsService instance = TtsService._();

  /// Flutter TTS: 0.5 is normal. Wider than the old 0.35–0.65 so 75% is audible.
  static const double minSpeechRate = 0.20;
  static const double maxSpeechRate = 1.0;
  static const double defaultSpeechRate = 0.50;
  /// Mid slider so users can raise or lower volume.
  static const double defaultVolume = 0.50;
  static const double speechRateNudge = 0.05;

  static double clampSpeechRate(double rate) =>
      rate.clamp(minSpeechRate, maxSpeechRate);

  /// Maps the 20–100% UI slider onto the native engine scale.
  ///
  /// iOS flutter_tts: 0.5 is normal. Android TextToSpeech: 1.0 is normal,
  /// so 0.50 vs 0.75 on Android used to sound the same on some Filipino
  /// voices. Multiply by 2 so 50% = normal, 75% is clearly faster.
  static double engineSpeechRate(double uiRate) {
    final clamped = clampSpeechRate(uiRate);
    final t = ((clamped - minSpeechRate) / (maxSpeechRate - minSpeechRate))
        .clamp(0.0, 1.0);
    if (Platform.isAndroid) {
      // Android 1.0 is the engine default and sounds fast. Map 50% to a
      // slower comfortable pace (~0.58).
      return 0.38 + t * 0.62;
    }
    // iOS 0.5 is "normal" in flutter_tts and still brisk for this app.
    return 0.22 + t * 0.38;
  }

  final FlutterTts _tts = FlutterTts();
  final Queue<_TtsUtterance> _queue = Queue<_TtsUtterance>();

  _TtsUtterance? _activeUtterance;
  bool _isSpeaking = false;
  bool _isDraining = false;
  bool _suppressNativeFinish = false;
  bool _isReady = false;
  bool _enabled = true;
  bool _didInitDisabled = false;
  Future<void>? _initializeFuture;
  List<dynamic>? _cachedVoices;

  /// Bumped on every [stop] so in-flight paced loops can abort.
  int _speakSession = 0;

  /// Last volume/rate applied to the native engine — re-applied before each
  /// utterance so Android TTS does not drift quieter after stop/voice changes.
  double _appliedVolume = defaultVolume;
  double _appliedRate = defaultSpeechRate;

  bool get isSpeaking => _isSpeaking;
  bool get isReady => _isReady;
  bool get isEnabled => _enabled;
  bool get hasPending => _queue.isNotEmpty;
  int get speakSession => _speakSession;

  /// Ensures the shared engine is configured. Safe to call from every screen.
  ///
  /// Pass [force] only after settings changes. Routine screen entry should use
  /// the default so an in-progress announcement is not reconfigured mid-speech.
  Future<void> initialize({bool force = false}) async {
    if (_initializeFuture != null) {
      await _initializeFuture;
      if (!force) return;
    } else if (!force && (_isReady || _didInitDisabled)) {
      return;
    }

    final future = _initializeInternal();
    _initializeFuture = future;
    try {
      await future;
    } catch (_) {
      if (identical(_initializeFuture, future)) {
        _initializeFuture = null;
      }
      rethrow;
    }
  }

  Future<void> _initializeInternal() async {
    try {
      final langCode = await DatabaseHelper.instance.getAppLanguage();
      AppStrings.activeLanguage = langCode;

      _enabled = await DatabaseHelper.instance.getTtsEnabled();
      if (!_enabled) {
        _isReady = false;
        _didInitDisabled = true;
        await _hardStopEngine();
        return;
      }

      await _configureEngineLanguage(langCode);
      final ttsRate = await DatabaseHelper.instance.getTtsRate();
      final ttsVolume = await DatabaseHelper.instance.getTtsVolume();
      _appliedRate = ttsRate;
      _appliedVolume = ttsVolume;
      await _applyOutputLevels(force: true);
      if (Platform.isAndroid) {
        // Flush previous utterances so a new speak never overlaps.
        await _tts.setQueueMode(0);
        await _tts.setAudioAttributesForNavigation();
      }
      // Plugin Future may still resolve early; native handlers gate utterance.done.
      await _tts.awaitSpeakCompletion(true);
      _tts.setCompletionHandler(() {
        _handleNativeUtteranceFinished();
      });
      _tts.setCancelHandler(() {
        _handleNativeUtteranceFinished();
      });
      _tts.setErrorHandler((dynamic msg) {
        _handleNativeUtteranceFinished();
      });
      _isReady = true;
      _didInitDisabled = false;
    } catch (e) {
      _isReady = false;
      appLog('TtsService init failed: $e');
      rethrow;
    }
  }

  /// Persists [langCode] (`'tl'` / `'en'`), updates [AppStrings.activeLanguage],
  /// and reconfigures the TTS engine language.
  ///
  /// Stops in-flight speech first. Avoids a full engine re-init so the
  /// language confirmation is not delayed by several seconds.
  Future<void> setAppLanguage(String langCode) async {
    final normalized = langCode.trim().toLowerCase() == 'en' ? 'en' : 'tl';
    await DatabaseHelper.instance.setAppLanguage(normalized);
    AppStrings.activeLanguage = normalized;
    try {
      await stop();
    } catch (_) {}
    if (!_isReady || !_enabled) {
      await initialize(force: true);
      return;
    }
    await _configureEngineLanguage(normalized);
  }

  /// Sets flutter_tts language and an explicit matching voice from the app preference.
  /// Taglish (`tl`): `fil-PH` then `tl-PH`, plus a voice whose locale/name contains `fil`/`tl`.
  /// English (`en`): `en-US`, plus a voice whose locale/name contains `en-US`/`en`.
  Future<void> _configureEngineLanguage(String langCode) async {
    final candidates = langCode == 'en'
        ? <String>['en-US']
        : <String>['fil-PH', 'tl-PH'];

    var applied = false;
    for (final language in candidates) {
      try {
        final result = await _tts.setLanguage(language);
        if (_isSupportedLanguageResult(result)) {
          applied = true;
          appLog('TtsService language set: $language (pref=$langCode)');
          break;
        }
      } catch (_) {
        // Try next fallback language.
      }
    }
    if (!applied && langCode != 'en') {
      appLog(
        'TtsService: no Filipino TTS language installed; keeping engine default',
      );
    }

    await _setMatchingVoice(langCode);
  }

  /// Picks a device voice that matches [langCode] (`tl` or `en`).
  Future<void> _setMatchingVoice(String langCode) async {
    try {
      final voices = _cachedVoices ?? await _tts.getVoices;
      if (voices is! List) return;
      _cachedVoices = voices;

      for (final raw in voices) {
        if (raw is! Map) continue;
        final name = '${raw['name'] ?? ''}';
        final locale = '${raw['locale'] ?? ''}';
        final nameLower = name.toLowerCase();
        final localeLower = locale.toLowerCase();

        final matches = langCode == 'en'
            ? localeLower.contains('en-us') ||
                localeLower == 'en' ||
                localeLower.startsWith('en-') ||
                localeLower.startsWith('en_') ||
                nameLower.contains('en-us') ||
                nameLower.contains('en-') ||
                nameLower.contains('en_')
            : localeLower.contains('fil') ||
                localeLower.contains('tl') ||
                nameLower.contains('fil') ||
                nameLower.contains('tl');

        if (!matches || name.isEmpty || locale.isEmpty) continue;

        await _tts.setVoice(<String, String>{
          'name': name,
          'locale': locale,
        });
        appLog('TtsService voice set: $name ($locale)');
        // Some Android engines reset volume after setVoice().
        await _applyOutputLevels(force: true);
        return;
      }
    } catch (e) {
      appLog('TtsService setVoice failed: $e');
    }
  }

  bool _isSupportedLanguageResult(dynamic result) {
    return result == null ||
        result == true ||
        result == 1 ||
        result == '1' ||
        result == 'true';
  }

  /// Reloads rate/volume/enabled/language from preferences (e.g. after settings change).
  Future<void> reloadSettings() async {
    await initialize(force: true);
  }

  /// Re-binds audio focus after idle gaps without full engine re-init (which
  /// can reset volume on some Android TTS engines).
  Future<void> wakeEngine() async {
    appLog('[TTS] wakeEngine (ready=$_isReady enabled=$_enabled)');
    if (!_enabled) {
      appLog('[TTS] wakeEngine skipped; TTS disabled');
      return;
    }
    try {
      if (!_isReady) {
        await initialize(force: true);
      } else {
        await _applyOutputLevels(force: true);
      }
      await _requestAudioFocus();
    } catch (e) {
      appLog('TtsService wake failed: $e');
    }
  }

  /// Re-applies persisted rate/volume so speech stays at the user's level.
  Future<void> _applyOutputLevels({bool force = false}) async {
    if (!_enabled) return;
    try {
      final rate = await DatabaseHelper.instance.getTtsRate();
      final volume = await DatabaseHelper.instance.getTtsVolume();
      // Always re-apply: Android TTS resets rate after setLanguage / stop,
      // which made the Accessibility slider look like it did nothing.
      await _tts.setSpeechRate(engineSpeechRate(rate));
      await _tts.setVolume(volume);
      await _tts.setPitch(1.0);
      _appliedRate = rate;
      _appliedVolume = volume;
    } catch (e) {
      appLog('TtsService applyOutputLevels failed: $e');
    }
  }

  Future<void> _requestAudioFocus() async {
    if (!Platform.isAndroid) return;
    try {
      await _tts.setAudioAttributesForNavigation();
    } catch (e) {
      appLog('TtsService audio focus failed: $e');
    }
  }

  Future<void> setSpeechRate(double rate) async {
    try {
      _appliedRate = TtsService.clampSpeechRate(rate);
      await _tts.setSpeechRate(engineSpeechRate(_appliedRate));
    } catch (_) {}
  }

  /// Bumps TTS speed by [delta] and persists it. Used by voice-primary guide.
  Future<double> nudgeSpeechRate(double delta) async {
    final current = await DatabaseHelper.instance.getTtsRate();
    final next = clampSpeechRate(current + delta);
    await DatabaseHelper.instance.setTtsRate(next);
    await setSpeechRate(next);
    return next;
  }

  Future<void> setVolume(double volume) async {
    try {
      _appliedVolume = volume.clamp(0.0, 1.0);
      await _tts.setVolume(_appliedVolume);
    } catch (_) {}
  }

  /// Speaks [message] through the global queue.
  ///
  /// When [interrupt] is true, stops any current/pending speech first so new
  /// announcements (e.g. screen transitions) cut in immediately. When false,
  /// the utterance is queued behind whatever is already speaking.
  ///
  /// When [awaitCompletion] is true (default), the returned future resolves
  /// only after the native OS completion/cancel/error callback fires for that
  /// utterance.
  Future<void> speak(
    String message, {
    bool interrupt = true,
    bool awaitCompletion = true,
  }) async {
    final isBusy = _isSpeaking || _activeUtterance != null || _queue.isNotEmpty;
    // Only cut current speech when the caller asked to interrupt.
    // Queued follow-up chunks must not kill the previous sentence mid-way.
    if (interrupt && isBusy) {
      await stop();
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }

    final text = compactTtsMessage(message);
    appLog("[TTS] speak(interrupt=$interrupt): '$text'");
    if (text.isEmpty) {
      appLog('[TTS] Skipping speak: empty text');
      return;
    }

    // Screen reader users get announcements via SemanticsService only.
    if (isScreenReaderEnabled()) {
      appLog('[TTS] Skipping speak: screen reader active');
      return;
    }

    if (!_enabled) {
      appLog('[TTS] Skipping speak: disabled');
      return;
    }

    if (!_isReady) {
      appLog(
        '[TTS] Engine not ready; waking '
        '(ready=$_isReady enabled=$_enabled)',
      );
      try {
        await wakeEngine();
      } catch (_) {
        return;
      }
      if (!_isReady || !_enabled) {
        appLog('[TTS] Skipping speak after wake');
        return;
      }
    }

    final utterance = _TtsUtterance(text);
    _queue.addLast(utterance);
    unawaited(_drainQueue());
    if (awaitCompletion) {
      await utterance.done.future;
    }
  }

  /// Hard-stops audio and clears the queue.
  ///
  /// Also advances [speakSession] so paced [speakAccessible] loops abort and
  /// cannot enqueue leftover onboarding sentences after navigation.
  Future<void> stop() async {
    _speakSession++;
    appLog('[TTS] stop() session=$_speakSession');
    _clearPending(completeAsDone: true);
    _suppressNativeFinish = true;
    await _hardStopEngine();
    // Complete locally. Delayed native cancel must not finish a new speak.
    final active = _activeUtterance;
    if (active != null && !active.done.isCompleted) {
      active.done.complete();
    }
    _activeUtterance = null;
    _isSpeaking = false;
  }

  void _clearPending({required bool completeAsDone}) {
    while (_queue.isNotEmpty) {
      final item = _queue.removeFirst();
      if (completeAsDone && !item.done.isCompleted) {
        item.done.complete();
      }
    }
  }

  Future<void> _hardStopEngine() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  void _handleNativeUtteranceFinished() {
    if (_suppressNativeFinish) return;
    final active = _activeUtterance;
    // Ignore stale cancel/complete callbacks from a previous stop() so they
    // cannot complete or cancel a newly started utterance.
    if (active == null) return;
    if (!active.done.isCompleted) {
      active.done.complete();
    }
    _activeUtterance = null;
    _isSpeaking = false;
  }

  Future<void> _drainQueue() async {
    if (_isDraining) return;
    _isDraining = true;
    try {
      while (_queue.isNotEmpty) {
        if (!_isReady || !_enabled) {
          _clearPending(completeAsDone: true);
          break;
        }

        final utterance = _queue.removeFirst();
        _activeUtterance = utterance;
        _isSpeaking = true;
        try {
          await _requestAudioFocus();
          await _applyOutputLevels();
          appLog("[TTS] engine.speak(): '${utterance.text}'");
          _suppressNativeFinish = false;
          // focus:false avoids Android ducking TTS when mic/audio focus shifts.
          await _tts.speak(utterance.text, focus: false);
          // Advance only after native completion/cancel/error callback.
          await utterance.done.future;
        } catch (e) {
          appLog('TtsService speak failed: $e');
          try {
            await wakeEngine();
            appLog("[TTS] retry speak: '${utterance.text}'");
            _activeUtterance = utterance;
            _isSpeaking = true;
            _suppressNativeFinish = false;
            await _applyOutputLevels(force: true);
            await _tts.speak(utterance.text, focus: false);
            await utterance.done.future;
          } catch (retryError) {
            appLog('TtsService speak retry failed: $retryError');
            _handleNativeUtteranceFinished();
          }
        }
      }
    } finally {
      _isDraining = false;
      if (_queue.isNotEmpty) {
        unawaited(_drainQueue());
      }
    }
  }
}
