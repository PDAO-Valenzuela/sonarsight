import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../database/database_helper.dart';
import '../services/accessible_announce.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/voice_interaction_helper.dart';
import '../services/voice_screen_guide.dart';
import '../services/global_voice_router.dart';
import '../services/settings_voice_parser.dart';
import '../services/settings_voice_resolver.dart';
import '../services/voice_command_service.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../utils/app_ui_prefs.dart';
import '../widgets/app_chrome.dart';
import '../widgets/fit_or_scroll.dart';
import '../widgets/hold_to_speak_button.dart';
import '../widgets/responsive_content.dart';

class AccessibilityScreen extends StatefulWidget {
  const AccessibilityScreen({super.key});

  @override
  State<AccessibilityScreen> createState() => _AccessibilityScreenState();
}

class _AccessibilityScreenState extends State<AccessibilityScreen> {
  bool _isLoading = true;
  bool _voiceCommandsEnabled = true;
  bool _ttsEnabled = true;
  bool _autoFlashEnabled = true;
  bool _darkModeEnabled = false;
  bool _quickNavAlways = false;
  bool _autoScanEnabled = false;
  double _ttsRate = 0.50;
  double _ttsVolume = TtsService.defaultVolume;
  bool _isVoiceToggleSaving = false;
  bool _isTtsToggleSaving = false;
  bool _isAutoFlashToggleSaving = false;
  bool _isDarkModeToggleSaving = false;
  bool _isQuickNavToggleSaving = false;
  bool _isAutoScanToggleSaving = false;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  final ScrollController _pageScrollController = ScrollController();
  final FocusNode _headerFocusNode = FocusNode();
  String? _pendingToggleConfirm; // 'voice_off' | 'tts_off'

  final VoiceCommandService _voice = VoiceCommandService();
  bool _isTtsReady = false;
  bool _isVoiceReady = false;
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  int _speakRequestId = 0;
  String _lastSpokenForLog = '';
  String? _statusMessage;
  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1200);

  @override
  void initState() {
    super.initState();
    _initializeTts();
    unawaited(_initializeVoice());
  }

  @override
  void dispose() {
    _pageScrollController.dispose();
    _headerFocusNode.dispose();
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    super.dispose();
  }

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _pageScrollController,
      headerFocus: _headerFocusNode,
      context: context,
    );
  }

  Future<void> _leaveToHome() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message: AppStrings.get(
        'going_back_to',
        params: {'parent': AppStrings.get('dest_home')},
      ),
      beforeLeave: () {
        TtsOpeningGuard.markSkipNextHomeWelcome();
        TtsOpeningGuard.markNavigationSpoken();
      },
      leave: () => navigator.popUntil((route) => route.isFirst),
    );
  }

  Future<void> _initializeTts() async {
    try {
      _ttsRate = await DatabaseHelper.instance.getTtsRate();
      _ttsVolume = await DatabaseHelper.instance.getTtsVolume();
      _autoFlashEnabled = await DatabaseHelper.instance.getAutoFlashEnabled();
      _darkModeEnabled = await DatabaseHelper.instance.getDarkModeEnabled();
      _quickNavAlways = await DatabaseHelper.instance.getQuickNavAlways();
      _autoScanEnabled = await DatabaseHelper.instance.getAutoScanEnabled();
      AppColors.setDarkMode(_darkModeEnabled);
      AppUiPrefs.setQuickNavAlways(_quickNavAlways);
      AppUiPrefs.setAutoScan(_autoScanEnabled);
      await TtsService.instance.initialize();
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
      if (mounted) setState(() => _isLoading = false);
      if (!_isTtsReady || !_ttsEnabled) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      if (TtsOpeningGuard.shouldSkipScreenEntry()) return;
      TtsOpeningGuard.markNavigationSpoken();
      TtsOpeningGuard.protectSpeech();
      await _speakFeedback(
        AppStrings.get('guide_accessibility'),
        interrupt: true,
      );
    } catch (_) {
      _isTtsReady = false;
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _goBackToSettings() async {
    await _voice.stop();
    _isPushToTalkActive = false;
    _isVoiceReady = false;
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message: AppStrings.get(
        'going_back_to',
        params: {'parent': AppStrings.get('dest_settings')},
      ),
      leave: navigator.pop,
    );
  }

  Future<void> _initializeVoice() async {
    final voiceEnabled = await DatabaseHelper.instance
        .getVoiceCommandsEnabled();
    _voiceCommandsEnabled = voiceEnabled;
    if (!voiceEnabled) {
      _isVoiceReady = false;
      await _voice.stop();
      if (mounted) setState(() {});
      return;
    }
    _isVoiceReady = await _voice.initialize(
      onPermissionExplain: _handleMicrophonePermissionExplain,
    );
    if (mounted) setState(() {});
  }

  Future<void> _handleMicrophonePermissionExplain(
    PermissionStatus status,
  ) async {
    final isBlocked =
        status == PermissionStatus.permanentlyDenied ||
        status == PermissionStatus.restricted;
    if (isBlocked) {
      if (!mounted) return;
      final open = await showAppConfirmDialog(
        context: context,
        title: AppStrings.get('mic_required_title'),
        message: AppStrings.get('mic_required_msg'),
        cancelLabel: AppStrings.get('not_now_btn'),
        confirmLabel: AppStrings.get('open_settings_btn'),
        icon: Icons.mic_rounded,
        speak: (speech) => _speakFeedback(speech, interrupt: true),
      );
      if (open) await openAppSettings();
      return;
    }
    await _speakFeedback(AppStrings.get('mic_required_msg'), interrupt: true);
  }

  Future<void> _speakFeedback(String message, {bool interrupt = true}) async {
    final text = compactTtsMessage(message);
    final effectiveInterrupt =
        interrupt || TtsOpeningGuard.consumeUserInteractionInterrupt();
    if (TtsOpeningGuard.shouldSuppress(
      text: text,
      interrupt: effectiveInterrupt,
    ))
      return;
    if (text.isEmpty) return;
    _lastSpokenForLog = text;
    final ttsSilent =
        !isScreenReaderEnabled() && (!_isTtsReady || !_ttsEnabled);
    if (ttsSilent) {
      if (mounted) setState(() => _statusMessage = text);
      return;
    }
    final now = DateTime.now();
    if (!effectiveInterrupt &&
        _lastSpokenMessage == text &&
        _lastSpokenAt != null &&
        now.difference(_lastSpokenAt!) < _ttsDuplicateCooldown) {
      return;
    }
    final requestId = ++_speakRequestId;
    try {
      if (effectiveInterrupt) {
        TtsOpeningGuard.clear();
      }
      if (!mounted || requestId != _speakRequestId) return;
      if (!isScreenReaderEnabled() && !_isTtsReady) return;
      TtsOpeningGuard.beginIfOpening(text);
      await speakAccessible(
        text,
        context: context,
        interrupt: effectiveInterrupt,
      );
      if (requestId != _speakRequestId) return;
      _lastSpokenMessage = text;
      _lastSpokenAt = DateTime.now();
    } catch (_) {
      TtsOpeningGuard.clear();
    }
  }

  Future<void> _toggleVoiceCommands(bool enabled) async {
    if (_isVoiceToggleSaving) return;
    setState(() => _isVoiceToggleSaving = true);
    try {
      await DatabaseHelper.instance.setVoiceCommandsEnabled(enabled);
      _voiceCommandsEnabled = enabled;
      if (enabled) {
        unawaited(_initializeVoice());
        await _speakFeedback(AppStrings.get('voice_commands_on'));
      } else {
        _isVoiceReady = false;
        _isPushToTalkActive = false;
        await _voice.stop();
        await _speakFeedback(AppStrings.get('voice_commands_off_tts'));
      }
    } finally {
      if (mounted) setState(() => _isVoiceToggleSaving = false);
    }
  }

  Future<void> _toggleTts(bool enabled) async {
    if (_isTtsToggleSaving) return;
    if (isScreenReaderEnabled()) {
      await _speakFeedback(
        AppStrings.get('tts_off_because_screen_reader'),
        interrupt: true,
      );
      return;
    }
    setState(() => _isTtsToggleSaving = true);
    try {
      await DatabaseHelper.instance.setTtsEnabled(enabled);
      if (!enabled) {
        await _speakFeedback(AppStrings.get('tts_off'));
        _ttsEnabled = enabled;
        await TtsService.instance.reloadSettings();
        _ttsEnabled = TtsService.instance.isEnabled;
        _isTtsReady = TtsService.instance.isReady;
        await TtsService.instance.stop();
      } else {
        _ttsEnabled = enabled;
        await TtsService.instance.reloadSettings();
        _ttsEnabled = TtsService.instance.isEnabled;
        _isTtsReady = TtsService.instance.isReady;
        if (mounted) setState(() => _statusMessage = null);
        await _speakFeedback(AppStrings.get('tts_on'));
      }
    } finally {
      if (mounted) setState(() => _isTtsToggleSaving = false);
    }
  }

  Future<void> _updateTtsRate(double value) async {
    final next = TtsService.clampSpeechRate(value);
    setState(() => _ttsRate = next);
    await DatabaseHelper.instance.setTtsRate(next);
    if (_isTtsReady && _ttsEnabled) {
      await TtsService.instance.setSpeechRate(next);
    }
  }

  Future<void> _updateTtsVolume(double value) async {
    final next = value.clamp(0.0, 1.0);
    setState(() => _ttsVolume = next);
    await DatabaseHelper.instance.setTtsVolume(next);
    if (_isTtsReady && _ttsEnabled) await TtsService.instance.setVolume(next);
  }

  Future<void> _toggleAutoFlash(bool enabled) async {
    if (_isAutoFlashToggleSaving) return;
    setState(() {
      _isAutoFlashToggleSaving = true;
      _autoFlashEnabled = enabled;
    });
    try {
      await DatabaseHelper.instance.setAutoFlashEnabled(enabled);
    } finally {
      if (mounted) setState(() => _isAutoFlashToggleSaving = false);
    }
    unawaited(
      _speakFeedback(
        enabled
            ? AppStrings.get('auto_flash_on')
            : AppStrings.get('auto_flash_off'),
        interrupt: true,
      ),
    );
  }

  Future<void> _toggleDarkMode(bool enabled) async {
    if (_isDarkModeToggleSaving) return;
    setState(() {
      _isDarkModeToggleSaving = true;
      _darkModeEnabled = enabled;
    });
    AppColors.setDarkMode(enabled);
    try {
      await DatabaseHelper.instance.setDarkModeEnabled(enabled);
    } finally {
      if (mounted) setState(() => _isDarkModeToggleSaving = false);
    }
    // Speak after releasing the lock so another tap is not blocked by TTS.
    unawaited(
      _speakFeedback(
        enabled
            ? AppStrings.get('dark_mode_on')
            : AppStrings.get('dark_mode_off'),
        interrupt: true,
      ),
    );
  }

  Future<void> _toggleQuickNav(bool enabled) async {
    if (_isQuickNavToggleSaving) return;
    setState(() {
      _isQuickNavToggleSaving = true;
      _quickNavAlways = enabled;
    });
    AppUiPrefs.setQuickNavAlways(enabled);
    try {
      await DatabaseHelper.instance.setQuickNavAlways(enabled);
    } finally {
      if (mounted) setState(() => _isQuickNavToggleSaving = false);
    }
    unawaited(
      _speakFeedback(
        enabled
            ? AppStrings.get('quick_nav_on')
            : AppStrings.get('quick_nav_off'),
        interrupt: true,
      ),
    );
  }

  Future<void> _toggleAutoScan(bool enabled) async {
    if (_isAutoScanToggleSaving) return;
    setState(() {
      _isAutoScanToggleSaving = true;
      _autoScanEnabled = enabled;
    });
    AppUiPrefs.setAutoScan(enabled);
    try {
      await DatabaseHelper.instance.setAutoScanEnabled(enabled);
    } finally {
      if (mounted) setState(() => _isAutoScanToggleSaving = false);
    }
    unawaited(
      _speakFeedback(
        enabled
            ? AppStrings.get('auto_scan_on')
            : AppStrings.get('auto_scan_off'),
        interrupt: true,
      ),
    );
  }

  Future<void> _startPushToTalk({bool skipListeningPrompt = false}) async {
    _heardSpeechThisPress = false;
    final started = await VoiceInteractionHelper.runPushToTalkSession(
      voiceCommandsEnabled: _voiceCommandsEnabled,
      isPushToTalkActive: () => _isPushToTalkActive,
      setPushToTalkActive: (active) {
        if (mounted) setState(() => _isPushToTalkActive = active);
      },
      voice: _voice,
      stopTts: TtsService.instance.stop,
      ensureVoiceReady: () async {
        if (_isVoiceReady) return true;
        final ok = await _voice.initialize(
          onPermissionExplain: _handleMicrophonePermissionExplain,
        );
        if (mounted) setState(() => _isVoiceReady = ok);
        return ok;
      },
      listenOnce: _startVoiceCommand,
      isMounted: () => mounted,
      skipListeningPrompt: skipListeningPrompt,
    );
    if (!mounted) return;
    await _stopPushToTalk();
    if (!started) {
      await _speakFeedback(AppStrings.get('mic_start_failed'), interrupt: true);
    }
  }

  Future<void> _stopPushToTalk({bool withDelay = false}) async {
    final wasActive = _isPushToTalkActive;
    await VoiceInteractionHelper.endPushToTalkSession(
      wasActive: wasActive,
      setPushToTalkActive: (active) {
        if (mounted) setState(() => _isPushToTalkActive = active);
      },
      stopVoice: _voice.stop,
      voice: _voice,
      heardSpeechThisPress: _heardSpeechThisPress,
      speakNoSpeech: () =>
          _speakFeedback(AppStrings.get('no_speech_detected')),
      onResetHeardSpeech: () => _heardSpeechThisPress = false,
    );
  }

  Future<bool> _dispatchSettingsIntent(SettingsVoiceIntent intent) async {
    switch (intent.action) {
      case SettingsVoiceAction.help:
        await _speakFeedback(VoiceScreenGuide.help('accessibility'));
        return true;
      case SettingsVoiceAction.back:
      case SettingsVoiceAction.backToSettings:
        await _goBackToSettings();
        return true;
      case SettingsVoiceAction.home:
        await _voice.stop();
        if (!mounted) return true;
        await handleGlobalNavDestination(context, 'home');
        return true;
      case SettingsVoiceAction.voiceOn:
        await _toggleVoiceCommands(true);
        return true;
      case SettingsVoiceAction.voiceOff:
        await _requestToggleConfirm('voice_off');
        return true;
      case SettingsVoiceAction.ttsOn:
        await _toggleTts(true);
        return true;
      case SettingsVoiceAction.ttsOff:
        await _requestToggleConfirm('tts_off');
        return true;
      case SettingsVoiceAction.doubleTapOn:
      case SettingsVoiceAction.doubleTapOff:
        await _speakFeedback(AppStrings.get('hold_to_speak_follows_voice'));
        return true;
      case SettingsVoiceAction.speechFaster:
        await _updateTtsRate(_ttsRate + 0.05);
        await _speakRateChanged();
        return true;
      case SettingsVoiceAction.speechSlower:
        await _updateTtsRate(_ttsRate - 0.05);
        await _speakRateChanged();
        return true;
      case SettingsVoiceAction.speechRate:
        await _applySpeechRatePercent(intent.value);
        return true;
      case SettingsVoiceAction.resetSpeech:
        await _resetSpeechDefaults();
        return true;
      case SettingsVoiceAction.volumeUp:
        await _updateTtsVolume(_ttsVolume + 0.1);
        await _speakVolumeChanged();
        return true;
      case SettingsVoiceAction.volumeDown:
        await _updateTtsVolume(_ttsVolume - 0.1);
        await _speakVolumeChanged();
        return true;
      case SettingsVoiceAction.volume:
        final n = int.tryParse((intent.value ?? '').trim());
        if (n == null) {
          await _speakFeedback(AppStrings.get('command_not_recognized'));
          return true;
        }
        await _updateTtsVolume(n / 100.0);
        await _speakVolumeChanged();
        return true;
      case SettingsVoiceAction.autoFlashOn:
        await _toggleAutoFlash(true);
        return true;
      case SettingsVoiceAction.autoFlashOff:
        await _toggleAutoFlash(false);
        return true;
      case SettingsVoiceAction.autoScanOn:
        await _toggleAutoScan(true);
        return true;
      case SettingsVoiceAction.autoScanOff:
        await _toggleAutoScan(false);
        return true;
      case SettingsVoiceAction.darkModeOn:
        await _toggleDarkMode(true);
        return true;
      case SettingsVoiceAction.darkModeOff:
        await _toggleDarkMode(false);
        return true;
      case SettingsVoiceAction.quickNavOn:
        await _toggleQuickNav(true);
        return true;
      case SettingsVoiceAction.quickNavOff:
        await _toggleQuickNav(false);
        return true;
      case SettingsVoiceAction.openAccessibility:
        await _speakFeedback(AppStrings.get('settings_accessibility'));
        return true;
      case SettingsVoiceAction.describeScreen:
        await _speakFeedback(
          AppStrings.get('access_screen_describe'),
          interrupt: true,
        );
        return true;
      default:
        return false;
    }
  }

  Future<void> _speakRateChanged() async {
    final percent = (_ttsRate * 100).round();
    await _speakFeedback(
      AppStrings.get('speech_rate_set', params: {'rate': '$percent'}),
      interrupt: true,
    );
  }

  Future<void> _speakVolumeChanged() async {
    final percent = (_ttsVolume * 100).round();
    await _speakFeedback(
      AppStrings.get('speech_volume_set', params: {'rate': '$percent'}),
      interrupt: true,
    );
  }

  Future<void> _applySpeechRatePercent(String? raw) async {
    final n = int.tryParse((raw ?? '').trim());
    if (n == null) {
      await _speakFeedback(AppStrings.get('command_not_recognized'));
      return;
    }
    await _updateTtsRate(n / 100.0);
    await _speakRateChanged();
  }

  Future<void> _resetSpeechDefaults() async {
    await _updateTtsRate(TtsService.defaultSpeechRate);
    await _updateTtsVolume(TtsService.defaultVolume);
    await _speakFeedback(AppStrings.get('speech_reset_ok'), interrupt: true);
  }

  Future<void> _requestToggleConfirm(String action) async {
    if (mounted) setState(() => _pendingToggleConfirm = action);
    await _speakFeedback(
      AppStrings.get(
        action == 'tts_off' ? 'confirm_tts_off' : 'confirm_voice_off',
      ),
      interrupt: true,
    );
  }

  Future<bool> _resolvePendingToggleConfirm(String heard) async {
    final pending = _pendingToggleConfirm;
    if (pending == null) return false;
    if (VoiceCommandParser.isOverlayConfirmYes(heard)) {
      if (mounted) setState(() => _pendingToggleConfirm = null);
      if (pending == 'voice_off') {
        await _toggleVoiceCommands(false);
      } else if (pending == 'tts_off') {
        await _toggleTts(false);
      }
      return true;
    }
    if (VoiceCommandParser.isOverlayConfirmNo(heard)) {
      if (mounted) setState(() => _pendingToggleConfirm = null);
      await _speakFeedback(AppStrings.get('action_cancelled'), interrupt: true);
      return true;
    }
    await _speakFeedback(AppStrings.get('say_yes_no_confirm'), interrupt: true);
    return true;
  }

  Future<bool> _startVoiceCommand() async {
    if (!_isVoiceReady) return false;
    var handled = false;
    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: VoiceInteractionHelper.singleShotPauseFor,
      onResult: (result) async {
        if (handled) return;
        final heard = VoiceCommandParser.normalize(result.recognizedWords);
        if (heard.isNotEmpty) _heardSpeechThisPress = true;

        if (heard.isEmpty) return;

        if (_pendingToggleConfirm != null) {
          final yes = VoiceCommandParser.isOverlayConfirmYes(heard);
          final no = VoiceCommandParser.isOverlayConfirmNo(heard);
          if (!yes && !no && (_isPushToTalkActive || !result.finalResult)) {
            return;
          }
          handled = true;
          await _stopPushToTalk();
          if (!mounted) return;
          await _resolvePendingToggleConfirm(heard);
          return;
        }

        if (_isPushToTalkActive) return;

        if (!result.finalResult) return;

        // Resolve accessibility intents before global nav so "set speech
        // speed to 100%" is not treated as a mere +10% nudge / settings hop.
        _lastSpokenForLog = '';
        final resolved = await SettingsVoiceResolver.resolveDetailed(
          heard,
          surface: SettingsVoiceSurface.accessibility,
        );
        if (resolved.intent.isActionable) {
          handled = true;
          await _stopPushToTalk();
          if (!mounted) return;
          await _dispatchSettingsIntent(resolved.intent);
          VoiceCommandLog.summary(
            input: heard,
            routeType: resolved.routeLabel,
            action: resolved.actionLabel,
            response: _lastSpokenForLog.isNotEmpty
                ? _lastSpokenForLog
                : '(no TTS reply)',
          );
          return;
        }

        if (!mounted) return;
        if (await handleGlobalVoiceCommand(
          context,
          heard,
          isFinalResult: result.finalResult,
        )) {
          handled = true;
          unawaited(_stopPushToTalk());
          return;
        }

        handled = true;
        await _stopPushToTalk();
        if (!mounted) return;

        if (resolved.route != SettingsVoiceRoute.stale) {
          await _speakFeedback(AppStrings.get('command_not_recognized'));
        }

        VoiceCommandLog.summary(
          input: heard,
          routeType: resolved.routeLabel,
          action: resolved.actionLabel,
          response: _lastSpokenForLog.isNotEmpty
              ? _lastSpokenForLog
              : '(no TTS reply)',
        );
      },
    );
    return didStart;
  }

  Future<void> _confirmPendingToggle(bool confirmed) async {
    final pending = _pendingToggleConfirm;
    if (pending == null) return;
    if (mounted) setState(() => _pendingToggleConfirm = null);
    if (!confirmed) {
      await _speakFeedback(AppStrings.get('action_cancelled'), interrupt: true);
      return;
    }
    if (pending == 'voice_off') {
      await _toggleVoiceCommands(false);
    } else if (pending == 'tts_off') {
      await _toggleTts(false);
    }
  }

  Widget _micSafeOverlay({required Widget child}) {
    final bottomReserve = AppBottomChrome.reserved(
      includeMic: _voiceCommandsEnabled,
      context: context,
    );
    return Positioned.fill(
      child: Column(
        children: [
          Expanded(
            child: ColoredBox(
              color: AppColors.barrier,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                  child: FocusScope(autofocus: true, child: child),
                ),
              ),
            ),
          ),
          SizedBox(height: bottomReserve),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottomInset = media.viewPadding.bottom;
    final screenReaderOn = media.accessibleNavigation;
    final effectiveTtsOn = _ttsEnabled && !screenReaderOn;
    final bottomReserve = AppBottomChrome.reserved(
      includeMic: _voiceCommandsEnabled,
      context: context,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(() async {
          await _goBackToSettings();
        }());
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Stack(
            children: [
              ExcludeSemantics(
                excluding: _pendingToggleConfirm != null,
                child: ExcludeFocus(
                  excluding: _pendingToggleConfirm != null,
                  child: Column(
            children: [
              Focus(
                focusNode: _headerFocusNode,
                child: AppScreenHeader(
                title: AppStrings.get('settings_accessibility'),
                excludeTitleSemantics: true,
                onBack: () => unawaited(_goBackToSettings()),
              ),
              ),
              // ── Scrollable content ────────────────────────────────────
              Expanded(
                child: _isLoading
                    ? Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          semanticsLabel: AppStrings.get('loading_settings'),
                        ),
                      )
                    : FitOrScroll(
                        controller: _pageScrollController,
                        padding: EdgeInsets.fromLTRB(
                          16,
                          16,
                          16,
                          24 + bottomInset + bottomReserve,
                        ),
                        child: ResponsiveContent(
                          minHorizontalPadding: 0,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_statusMessage != null &&
                                  (!effectiveTtsOn || !_isTtsReady)) ...[
                                AppStatusBanner(message: _statusMessage!),
                                const SizedBox(height: 12),
                              ],
                              _AccessSection(
                                title: AppStrings.get('access_section_voice'),
                                children: [
                                  _AccessToggleCard(
                                    label: AppStrings.get(
                                      'voice_commands_label',
                                    ),
                                    hint: AppStrings.get('app_listens_hint'),
                                    value: _voiceCommandsEnabled,
                                    saving: _isVoiceToggleSaving,
                                    onChanged: _toggleVoiceCommands,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              _AccessSection(
                                title: AppStrings.get('access_section_speech'),
                                children: [
                                  _AccessToggleCard(
                                    label: AppStrings.get(
                                      'text_to_speech_label',
                                    ),
                                    hint: AppStrings.get(
                                      screenReaderOn
                                          ? 'tts_off_because_screen_reader'
                                          : 'turn_announcements_hint',
                                    ),
                                    value: effectiveTtsOn,
                                    saving: _isTtsToggleSaving,
                                    onChanged: _toggleTts,
                                  ),
                                  const SizedBox(height: 10),
                                  _AccessSliderCard(
                                    label: AppStrings.get('speech_rate'),
                                    percent: (_ttsRate * 100).round(),
                                    slider: Semantics(
                                      slider: true,
                                      excludeSemantics: true,
                                      label: talkBackText(
                                        AppStrings.get('speech_rate'),
                                      ),
                                      value: a11yText(
                                        '${(_ttsRate * 100).round()} ${AppStrings.get('percent_label')}',
                                      ),
                                      increasedValue: a11yText(
                                        '${((_ttsRate + 0.05).clamp(TtsService.minSpeechRate, TtsService.maxSpeechRate) * 100).round()} ${AppStrings.get('percent_label')}',
                                      ),
                                      decreasedValue: a11yText(
                                        '${((_ttsRate - 0.05).clamp(TtsService.minSpeechRate, TtsService.maxSpeechRate) * 100).round()} ${AppStrings.get('percent_label')}',
                                      ),
                                      onIncrease: () => unawaited(
                                        _updateTtsRate(
                                          (_ttsRate + 0.05).clamp(
                                            TtsService.minSpeechRate,
                                            TtsService.maxSpeechRate,
                                          ),
                                        ),
                                      ),
                                      onDecrease: () => unawaited(
                                        _updateTtsRate(
                                          (_ttsRate - 0.05).clamp(
                                            TtsService.minSpeechRate,
                                            TtsService.maxSpeechRate,
                                          ),
                                        ),
                                      ),
                                      child: Slider(
                                        value: TtsService.clampSpeechRate(_ttsRate),
                                        min: TtsService.minSpeechRate,
                                        max: TtsService.maxSpeechRate,
                                        divisions: 16,
                                        onChanged: (value) =>
                                            unawaited(_updateTtsRate(value)),
                                        onChangeEnd: (_) => unawaited(
                                          _speakRateChanged(),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  _AccessSliderCard(
                                    label: AppStrings.get('speech_volume'),
                                    percent: (_ttsVolume * 100).round(),
                                    slider: Semantics(
                                      slider: true,
                                      excludeSemantics: true,
                                      label: talkBackText(
                                        AppStrings.get('speech_volume'),
                                      ),
                                      value: a11yText(
                                        '${(_ttsVolume * 100).round()} ${AppStrings.get('percent_label')}',
                                      ),
                                      increasedValue: a11yText(
                                        '${((_ttsVolume + 0.05).clamp(0.0, 1.0) * 100).round()} ${AppStrings.get('percent_label')}',
                                      ),
                                      decreasedValue: a11yText(
                                        '${((_ttsVolume - 0.05).clamp(0.0, 1.0) * 100).round()} ${AppStrings.get('percent_label')}',
                                      ),
                                      onIncrease: () => unawaited(
                                        _updateTtsVolume(
                                          (_ttsVolume + 0.05).clamp(0.0, 1.0),
                                        ),
                                      ),
                                      onDecrease: () => unawaited(
                                        _updateTtsVolume(
                                          (_ttsVolume - 0.05).clamp(0.0, 1.0),
                                        ),
                                      ),
                                      child: Slider(
                                        value: _ttsVolume,
                                        min: 0.0,
                                        max: 1.0,
                                        divisions: 20,
                                        onChanged: (value) =>
                                            unawaited(_updateTtsVolume(value)),
                                        onChangeEnd: (_) =>
                                            unawaited(_speakVolumeChanged()),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Semantics(
                                    button: true,
                                    excludeSemantics: true,
                                    label: talkBackText(
                                      AppStrings.get('access_reset_speech'),
                                    ),
                                    onTap: () =>
                                        unawaited(_resetSpeechDefaults()),
                                    child: AppOutlinedButton(
                                      label: AppStrings.get(
                                        'access_reset_speech',
                                      ),
                                      icon: Icons.restart_alt_rounded,
                                      onPressed: _resetSpeechDefaults,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              _AccessSection(
                                title: AppStrings.get('access_section_display'),
                                children: [
                                  _AccessToggleCard(
                                    label: AppStrings.get('dark_mode_label'),
                                    hint: AppStrings.get('dark_mode_hint'),
                                    value: _darkModeEnabled,
                                    saving: _isDarkModeToggleSaving,
                                    onChanged: _toggleDarkMode,
                                  ),
                                  const SizedBox(height: 10),
                                  _AccessToggleCard(
                                    label: AppStrings.get('quick_nav_label'),
                                    hint: AppStrings.get('quick_nav_hint'),
                                    value: _quickNavAlways,
                                    saving: _isQuickNavToggleSaving,
                                    onChanged: _toggleQuickNav,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              _AccessSection(
                                title: AppStrings.get('access_section_camera'),
                                children: [
                                  _AccessToggleCard(
                                    label: AppStrings.get(
                                      'settings_auto_flash',
                                    ),
                                    hint: AppStrings.get('settings_flash_sub'),
                                    value: _autoFlashEnabled,
                                    saving: _isAutoFlashToggleSaving,
                                    onChanged: _toggleAutoFlash,
                                  ),
                                  const SizedBox(height: 10),
                                  _AccessToggleCard(
                                    label: AppStrings.get('auto_scan_label'),
                                    hint: AppStrings.get('auto_scan_hint'),
                                    value: _autoScanEnabled,
                                    saving: _isAutoScanToggleSaving,
                                    onChanged: _toggleAutoScan,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
              ],
              ),
              ),
              ),
              if (_pendingToggleConfirm != null)
                _micSafeOverlay(
                  child: AppConfirmDialog(
                    title: AppStrings.get(
                      _pendingToggleConfirm == 'tts_off'
                          ? 'text_to_speech_label'
                          : 'voice_commands_label',
                    ),
                    message: AppStrings.get(
                      _pendingToggleConfirm == 'tts_off'
                          ? 'confirm_tts_off'
                          : 'confirm_voice_off',
                    ),
                    cancelLabel: AppStrings.get('no_btn'),
                    confirmLabel: AppStrings.get('yes_btn'),
                    tone: AppConfirmTone.danger,
                    icon: _pendingToggleConfirm == 'tts_off'
                        ? Icons.volume_off_rounded
                        : Icons.mic_off_rounded,
                    announceAsLiveRegion: true,
                    onCancel: () => unawaited(_confirmPendingToggle(false)),
                    onConfirm: () => unawaited(_confirmPendingToggle(true)),
                  ),
                ),
              Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AppBottomChrome(
                    onBack: () => unawaited(_goBackToSettings()),
                    onHome: () => unawaited(_leaveToHome()),
                    onBackToTop: () => unawaited(_scrollToTop()),
                    mic: _voiceCommandsEnabled
                        ? HoldToSpeakButton(
                            isActive: _isPushToTalkActive,
                            isEnabled: _voiceCommandsEnabled,
                            onLongPressStart: (_) =>
                                unawaited(_startPushToTalk()),
                            onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
                            onLongPressCancel: () =>
                                unawaited(_stopPushToTalk()),
                          )
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccessSection extends StatelessWidget {
  const _AccessSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppHeading(
          title,
          color: AppColors.onSurfaceBrand,
          fontSize: 18,
          fontWeight: FontWeight.w900,
        ),
        const SizedBox(height: 10),
        ...children,
      ],
    );
  }
}

class _AccessToggleCard extends StatelessWidget {
  const _AccessToggleCard({
    required this.label,
    required this.hint,
    required this.value,
    required this.saving,
    required this.onChanged,
  });

  final String label;
  final String hint;
  final bool value;
  final bool saving;
  final Future<void> Function(bool) onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      enabled: !saving,
      excludeSemantics: true,
      label: talkBackText(label, hint: hint),
      onTap: saving ? null : () => unawaited(onChanged(!value)),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.cardBorder, width: 2),
            ),
            child: SwitchListTile(
              value: value,
              onChanged: saving ? null : (next) => unawaited(onChanged(next)),
              contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              title: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                hint,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccessSliderCard extends StatelessWidget {
  const _AccessSliderCard({
    required this.label,
    required this.percent,
    required this.slider,
  });

  final String label;
  final int percent;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Text(
              '$label, $percent%',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          slider,
        ],
      ),
    );
  }
}
