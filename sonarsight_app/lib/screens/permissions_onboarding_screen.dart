import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '../database/database_helper.dart';
import '../services/accessible_announce.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/global_voice_router.dart';
import '../services/voice_command_service.dart';
import '../services/voice_interaction_helper.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../widgets/app_chrome.dart';
import '../widgets/fit_or_scroll.dart';
import '../widgets/hold_to_speak_button.dart';
import '../widgets/responsive_content.dart';
import 'name_entry_screen.dart';
import 'report_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Public widget (renamed from OnboardingTutorialScreen)
// ─────────────────────────────────────────────────────────────────────────────
class PermissionsOnboardingScreen extends StatefulWidget {
  const PermissionsOnboardingScreen({super.key});

  @override
  State<PermissionsOnboardingScreen> createState() =>
      _PermissionsOnboardingScreenState();
}

// ─────────────────────────────────────────────────────────────────────────────
// Stage types
// ─────────────────────────────────────────────────────────────────────────────
/// Intro slides come before permission stages.
enum _IntroSlide { welcome, features }

/// Permission stages follow the intro slides.
enum _PermissionStage { microphone, camera, privacy }

// ─────────────────────────────────────────────────────────────────────────────
// State
// ─────────────────────────────────────────────────────────────────────────────
class _PermissionsOnboardingScreenState
    extends State<PermissionsOnboardingScreen>
    with WidgetsBindingObserver {
  final VoiceCommandService _voice = VoiceCommandService();

  bool _isTtsReady = false;
  bool _ttsEnabled = true;
  bool _isBusy = false;
  bool _isAwaitingSystemPrompt = false;

  bool _voiceCommandsEnabled = true;
  bool _isVoiceReady = false;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  final FocusNode _headerFocusNode = FocusNode(debugLabel: 'onboardingHeader');
  final ScrollController _pageScroll = ScrollController();

  bool _microphoneGranted = false;
  bool _microphoneBlocked = false;
  bool _microphoneDeniedOnce = false;
  bool _cameraDeniedOnce = false;

  // Info only (no practice tutorial), then permissions.
  // Each entry is (isIntro, enumIndex)
  static const List<(bool, int)> _flow = [
    (true, 0), // welcome
    (true, 1), // features
    (false, 0), // microphone
    (false, 1), // camera
    (false, 2), // privacy
  ];
  int _flowIndex = 0;

  String? _inlineStatusMessage;
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  int _speakRequestId = 0;
  String _lastSpokenForLog = '';

  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1200);

  bool get _isIntroPhase => _flow[_flowIndex].$1;
  _IntroSlide? get _currentIntroSlide =>
      _isIntroPhase ? _IntroSlide.values[_flow[_flowIndex].$2] : null;

  _PermissionStage? get _currentPermStage =>
      !_isIntroPhase ? _PermissionStage.values[_flow[_flowIndex].$2] : null;

  int get _totalFlowSteps => _flow.length;

  // ── Titles ────────────────────────────────────────────────────────────────

  String get _slideTitle {
    final intro = _currentIntroSlide;
    if (intro != null) {
      switch (intro) {
        case _IntroSlide.welcome:
          return AppStrings.get('welcome_sonarsight');
        case _IntroSlide.features:
          return AppStrings.get('onboarding_features_title');
      }
    }
    final perm = _currentPermStage!;
    switch (perm) {
      case _PermissionStage.microphone:
        return AppStrings.get('onboarding_voice_access_title');
      case _PermissionStage.camera:
        return AppStrings.get('onboarding_camera_access_title');
      case _PermissionStage.privacy:
        return AppStrings.get('onboarding_privacy_title');
    }
  }

  String get _slideDescription {
    final intro = _currentIntroSlide;
    if (intro != null) {
      switch (intro) {
        case _IntroSlide.welcome:
          return AppStrings.get('onboarding_welcome_desc');
        case _IntroSlide.features:
          return AppStrings.get('onboarding_features_desc');
      }
    }
    final perm = _currentPermStage!;
    switch (perm) {
      case _PermissionStage.microphone:
        return AppStrings.get('onboarding_mic_desc');
      case _PermissionStage.camera:
        return AppStrings.get('onboarding_camera_desc');
      case _PermissionStage.privacy:
        return AppStrings.get('onboarding_privacy_desc');
    }
  }

  String get _primaryButtonLabel {
    final intro = _currentIntroSlide;
    if (intro != null) {
      return AppStrings.get('onboarding_get_started');
    }
    final perm = _currentPermStage!;
    switch (perm) {
      case _PermissionStage.microphone:
        return AppStrings.get('onboarding_allow_mic');
      case _PermissionStage.camera:
        return AppStrings.get('onboarding_allow_camera');
      case _PermissionStage.privacy:
        return AppStrings.get('onboarding_allow_continue');
    }
  }

  String get _primaryButtonSemanticsLabel {
    if (_isAwaitingSystemPrompt) {
      return AppStrings.get('permission_prompt_open');
    }
    if (_isBusy) {
      return AppStrings.get('please_wait');
    }
    return _primaryButtonLabel;
  }

  Color get _slideAccent {
    final perm = _currentPermStage;
    if (perm == _PermissionStage.privacy) {
      return AppColors.success;
    }
    return AppColors.blue;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Lifecycle
  // ─────────────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _pageScroll.dispose();
    _headerFocusNode.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _speakRequestId++;
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshPermissionStatus());
      unawaited(_initializeVoice());
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Initialization
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _bootstrap() async {
    await _initializeTts();
    await _refreshPermissionStatus();
    await _initializeVoice();

    // Small delay so the audio session fully initialises before the first TTS.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;

    // Detect screen reader on first launch and give an accessibility intro.
    final isScreenReaderOn = _isScreenReaderActive();
    if (isScreenReaderOn) {
      await _announceScreenReaderWelcome();
    } else {
      await _announceCurrentSlide(intro: true);
    }
  }

  bool _isScreenReaderActive() {
    try {
      return PlatformDispatcher
          .instance
          .accessibilityFeatures
          .accessibleNavigation;
    } catch (_) {
      return false;
    }
  }

  Future<void> _announceScreenReaderWelcome() async {
    await _speakFeedback(
      AppStrings.get('onboarding_screen_reader_welcome'),
      interrupt: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await _announceCurrentSlide(intro: true);
  }

  Future<void> _initializeTts() async {
    try {
      await TtsService.instance.initialize();
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
    } catch (_) {
      _isTtsReady = false;
    }
  }

  Future<void> _initializeVoice() async {
    _voiceCommandsEnabled = await DatabaseHelper.instance
        .getVoiceCommandsEnabled();
    if (!_voiceCommandsEnabled || !_microphoneGranted) {
      _isVoiceReady = false;
      await _voice.stop();
      if (mounted) setState(() {});
      return;
    }
    _isVoiceReady = await _voice.initialize();
    if (mounted) setState(() {});
  }

  Future<void> _refreshPermissionStatus() async {
    final micStatus = await Permission.microphone.status;
    final wasGranted = _microphoneGranted;
    if (!mounted) return;
    setState(() {
      _microphoneGranted = micStatus.isGranted;
      _microphoneBlocked =
          micStatus.isPermanentlyDenied || micStatus.isRestricted;
    });
    if (!wasGranted && micStatus.isGranted) {
      await _speakFeedback(AppStrings.get('voice_access_confirmed'));
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // TTS
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _speakFeedback(String message, {bool interrupt = true}) async {
    final text = compactTtsMessage(message);
    final effectiveInterrupt =
        interrupt || TtsOpeningGuard.consumeUserInteractionInterrupt();
    if (TtsOpeningGuard.shouldSuppress(
      text: text,
      interrupt: effectiveInterrupt,
    )) {
      return;
    }
    if (text.isEmpty) return;
    _lastSpokenForLog = text;
    if (!isScreenReaderEnabled() && (!_isTtsReady || !_ttsEnabled)) return;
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
        _lastSpokenMessage = null;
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

  // ─────────────────────────────────────────────────────────────────────────
  // Announcements
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _announceCurrentSlide({bool intro = false}) async {
    // TTS must match on-screen text exactly (same string keys as the UI).
    final introSlide = _currentIntroSlide;
    if (introSlide != null) {
      switch (introSlide) {
        case _IntroSlide.welcome:
          await _speakFeedback(
            '${AppStrings.get('welcome_sonarsight')} '
            '${AppStrings.get('onboarding_welcome_desc')} '
            '${AppStrings.get('onboarding_get_started')}.',
            interrupt: true,
          );
          break;
        case _IntroSlide.features:
          await _speakFeedback(
            '${AppStrings.get('onboarding_features_title')} '
            '${AppStrings.get('onboarding_feature_camera')} '
            '${AppStrings.get('onboarding_feature_savings')} '
            '${AppStrings.get('onboarding_feature_report')} '
            '${AppStrings.get('onboarding_feature_settings')} '
            '${AppStrings.get('onboarding_get_started')}.',
            interrupt: true,
          );
          break;
      }
      return;
    }
    final perm = _currentPermStage!;
    switch (perm) {
      case _PermissionStage.microphone:
        await _speakFeedback(
          '${AppStrings.get('onboarding_voice_access_title')}. '
          '${AppStrings.get('onboarding_mic_desc')}',
          interrupt: true,
        );
        break;
      case _PermissionStage.camera:
        await _speakFeedback(
          '${AppStrings.get('onboarding_camera_access_title')}. '
          '${AppStrings.get('onboarding_camera_desc')}',
          interrupt: true,
        );
        break;
      case _PermissionStage.privacy:
        await _speakFeedback(
          '${AppStrings.get('onboarding_privacy_title')}. '
          '${AppStrings.get('onboarding_privacy_desc')} '
          '${AppStrings.get('onboarding_privacy_metadata')} '
          '${AppStrings.get('onboarding_allow_continue')}. '
          '${AppStrings.get('onboarding_do_not_allow')}.',
          interrupt: true,
        );
        break;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Navigation
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _moveToNextSlide() async {
    if (_flowIndex >= _totalFlowSteps - 1) return;
    if (!mounted) return;
    setState(() {
      _flowIndex += 1;
      _inlineStatusMessage = null;
    });
    _lastSpokenMessage = null;
    await TtsService.instance.stop();
    if (!mounted) return;
    await _announceCurrentSlide(intro: true);
  }

  Future<void> _goBackSlide() async {
    if (_isBusy || _flowIndex == 0) return;
    setState(() {
      _flowIndex -= 1;
      _inlineStatusMessage = null;
    });
    // Always re-speak when returning — stop any in-flight utterance first.
    _lastSpokenMessage = null;
    await TtsService.instance.stop();
    if (!mounted) return;
    await _announceCurrentSlide(intro: true);
  }

  Future<void> _handleNavBack() async {
    if (_flowIndex > 0 && !_isBusy && !_isAwaitingSystemPrompt) {
      await _goBackSlide();
      return;
    }
    if (!mounted) return;
    await _speakFeedback(
      AppStrings.get('already_at_first_step'),
      interrupt: true,
    );
  }

  Future<void> _handleNavHome() async {
    await _speakFeedback(
      AppStrings.get('finish_setup_for_home'),
      interrupt: true,
    );
  }

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _pageScroll,
      headerFocus: _headerFocusNode,
      context: context,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Permission handlers — updated TTS messages
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _handleMicrophoneAction() async {
    final currentStatus = await Permission.microphone.status;
    if (currentStatus.isGranted) {
      if (mounted) {
        setState(() {
          _microphoneGranted = true;
          _microphoneBlocked = false;
          _inlineStatusMessage = AppStrings.get('mic_permission_confirmed');
        });
      }
      unawaited(_initializeVoice());
      await _speakFeedback(
        AppStrings.get('mic_permission_allowed'),
        interrupt: true,
      );
      await _moveToNextSlide();
      return;
    }

    final blockedNow =
        currentStatus.isPermanentlyDenied || currentStatus.isRestricted;
    if (blockedNow || _microphoneDeniedOnce) {
      if (mounted) {
        setState(() {
          _microphoneBlocked = true;
          _inlineStatusMessage = AppStrings.get(
            'permission_blocked_open_settings',
          );
        });
      }
      await _openSettingsWithFeedback(AppStrings.get('mic_permission_blocked'));
      return;
    }

    // Stop speech first so the system dialog can appear immediately.
    await TtsService.instance.stop();
    if (mounted) {
      setState(() {
        _isAwaitingSystemPrompt = true;
        _inlineStatusMessage = AppStrings.get('permission_prompt_open');
      });
    }
    final result = await Permission.microphone.request();
    if (mounted) {
      setState(() => _isAwaitingSystemPrompt = false);
    }
    if (result.isGranted) {
      if (mounted) {
        setState(() {
          _microphoneGranted = true;
          _microphoneBlocked = false;
          _inlineStatusMessage = AppStrings.get('mic_permission_allowed');
        });
      }
      unawaited(_initializeVoice());
      await _speakFeedback(
        AppStrings.get('mic_permission_allowed'),
        interrupt: true,
      );
      await _moveToNextSlide();
      return;
    }

    final nowBlocked = result.isPermanentlyDenied || result.isRestricted;
    if (mounted) {
      setState(() {
        _microphoneGranted = false;
        _microphoneBlocked = nowBlocked;
        _microphoneDeniedOnce = true;
        _inlineStatusMessage = nowBlocked
            ? AppStrings.get('permission_blocked_tap_settings')
            : AppStrings.get('mic_permission_denied_retry');
      });
    }
    await _speakFeedback(
      nowBlocked
          ? AppStrings.get('mic_permission_denied_settings')
          : AppStrings.get('onboarding_continue_without_mic'),
      interrupt: true,
    );
    await _moveToNextSlide();
  }

  Future<void> _handleCameraAction() async {
    final currentStatus = await Permission.camera.status;
    if (currentStatus.isGranted) {
      if (mounted) {
        setState(() {
          _inlineStatusMessage = AppStrings.get('cam_permission_confirmed');
        });
      }
      await _speakFeedback(
        AppStrings.get('cam_permission_allowed'),
        interrupt: true,
      );
      await _moveToNextSlide();
      return;
    }

    final blockedNow =
        currentStatus.isPermanentlyDenied || currentStatus.isRestricted;
    if (blockedNow || _cameraDeniedOnce) {
      if (mounted) {
        setState(() {
          _inlineStatusMessage = AppStrings.get(
            'permission_blocked_open_settings',
          );
        });
      }
      await _openSettingsWithFeedback(AppStrings.get('camera_access_blocked'));
      return;
    }

    await TtsService.instance.stop();
    if (mounted) {
      setState(() {
        _isAwaitingSystemPrompt = true;
        _inlineStatusMessage = AppStrings.get('permission_prompt_open');
      });
    }
    final result = await Permission.camera.request();
    if (mounted) {
      setState(() => _isAwaitingSystemPrompt = false);
    }
    if (result.isGranted) {
      if (mounted) {
        setState(() {
          _inlineStatusMessage = AppStrings.get('cam_permission_allowed');
        });
      }
      await _speakFeedback(
        AppStrings.get('cam_permission_allowed'),
        interrupt: true,
      );
      await _moveToNextSlide();
      return;
    }

    final nowBlocked = result.isPermanentlyDenied || result.isRestricted;
    if (mounted) {
      setState(() {
        _cameraDeniedOnce = true;
        _inlineStatusMessage = nowBlocked
            ? AppStrings.get('permission_blocked_tap_settings')
            : AppStrings.get('cam_permission_denied_retry');
      });
    }
    await _speakFeedback(
      nowBlocked
          ? AppStrings.get('cam_permission_denied_settings')
          : AppStrings.get('onboarding_continue_without_camera'),
      interrupt: true,
    );
    await _moveToNextSlide();
  }

  Future<void> _handlePrivacyAction() async {
    await DatabaseHelper.instance.setPermissionPrivacyConsentAccepted(true);
    await DatabaseHelper.instance.setOnboardingCompleted(true);
    if (!mounted) return;
    final message = AppStrings.get('privacy_consent_saved');
    setState(() => _inlineStatusMessage = message);
    await _speakFeedback(message, interrupt: true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const NameEntryScreen()),
    );
  }

  Future<void> _handlePrivacyDecline() async {
    if (_isBusy || _isAwaitingSystemPrompt) return;
    setState(() => _isBusy = true);
    try {
      await DatabaseHelper.instance.setPermissionPrivacyConsentAccepted(false);
      await DatabaseHelper.instance.setOnboardingCompleted(true);
      if (!mounted) return;
      final message = AppStrings.get('privacy_no_metadata');
      setState(() => _inlineStatusMessage = message);
      await _speakFeedback(message, interrupt: true);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const NameEntryScreen()),
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _handlePrimaryAction() async {
    if (_isBusy || _isAwaitingSystemPrompt) return;

    // Intro slides: advance without locking the button behind a spinner.
    final intro = _currentIntroSlide;
    if (intro != null) {
      await _moveToNextSlide();
      return;
    }

    final perm = _currentPermStage!;
    if (perm == _PermissionStage.privacy) {
      // Brief busy only for the DB write, not for TTS.
      if (mounted) setState(() => _isBusy = true);
      try {
        await _handlePrivacyAction();
      } finally {
        if (mounted) setState(() => _isBusy = false);
      }
      return;
    }

    // Permission request: keep button label readable; show status text instead.
    try {
      switch (perm) {
        case _PermissionStage.microphone:
          await _handleMicrophoneAction();
          break;
        case _PermissionStage.camera:
          await _handleCameraAction();
          break;
        case _PermissionStage.privacy:
          break;
      }
    } finally {
      if (mounted && _isAwaitingSystemPrompt) {
        setState(() => _isAwaitingSystemPrompt = false);
      }
    }
  }

  Future<void> _openSettingsWithFeedback(String reason) async {
    await _speakFeedback(reason, interrupt: true);
    await openAppSettings();
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Voice / HoldToSpeak
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _handleDisabledHoldToSpeakTap() async {
    if (!_microphoneGranted) {
      await _speakFeedback(AppStrings.get('mic_required_msg'), interrupt: true);
      return;
    }
    await _speakFeedback(
      AppStrings.get('voice_commands_off_settings'),
      interrupt: true,
    );
  }

  Future<void> _startPushToTalk() async {
    if (_isBusy || !_microphoneGranted) return;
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
      listenOnce: _startVoiceCommandListener,
      isMounted: () => mounted,
    );
    if (!mounted) return;
    await _stopPushToTalk();
    if (!started) {
      await _speakFeedback(AppStrings.get('mic_start_failed'), interrupt: true);
    }
  }

  Future<void> _handleMicrophonePermissionExplain(
    PermissionStatus status,
  ) async {
    await _speakFeedback(AppStrings.get('mic_required_msg'), interrupt: true);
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

  Future<void> _openReportScreen() async {
    await _speakFeedback(
      AppStrings.get(
        'opening_screen',
        params: {'screen': AppStrings.get('report_title')},
      ),
      interrupt: true,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const ReportScreen(sourceScreen: 'Onboarding'),
      ),
    );
  }

  void _logLocalVoiceSummary(
    String input,
    String action, {
    String routeType = 'LOCAL_REGEX',
  }) {
    VoiceCommandLog.summary(
      input: input,
      routeType: routeType,
      action: action,
      response: _lastSpokenForLog.isNotEmpty
          ? _lastSpokenForLog
          : '(no TTS reply)',
    );
  }

  Future<void> _finishLocalVoiceCommand(
    String heard,
    String action,
    Future<void> Function() work, {
    String routeType = 'LOCAL_REGEX',
  }) async {
    await _stopPushToTalk();
    if (!mounted) return;
    _lastSpokenForLog = '';
    await work();
    _logLocalVoiceSummary(heard, action, routeType: routeType);
  }

  Future<bool> _startVoiceCommandListener() async {
    if (!_isVoiceReady || _isBusy) return false;

    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: const Duration(seconds: 5),
      onResult: (result) async {
        final heard = VoiceCommandParser.normalize(result.recognizedWords);
        if (heard.isNotEmpty) _heardSpeechThisPress = true;
        if (heard.isEmpty) {
          if (result.finalResult) {
            await _finishLocalVoiceCommand(
              '',
              'unknown',
              () => _speakFeedback(AppStrings.get('command_not_recognized')),
              routeType: 'UNKNOWN',
            );
          }
          return;
        }
        if (_isPushToTalkActive) return;

        if (VoiceCommandParser.isHelpCommand(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'help',
            () => _speakFeedback(
              AppStrings.get('onboarding_voice_commands_help'),
            ),
          );
          return;
        }

        if (await handleGlobalVoiceCommand(
          context,
          heard,
          isFinalResult: result.finalResult,
        )) {
          await _stopPushToTalk();
          return;
        }

        if (VoiceCommandParser.parseReportCommand(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'report',
            () => _openReportScreen(),
          );
          return;
        }

        if (RegExp(r'\b(back|previous|bumalik|balikan)\b').hasMatch(heard)) {
          await _finishLocalVoiceCommand(heard, 'back', () => _goBackSlide());
          return;
        }

        if (RegExp(r'\b(ulit|ulitin|repeat|basahin ulit)\b').hasMatch(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'repeat',
            () => _announceCurrentSlide(intro: true),
          );
          return;
        }

        if (RegExp(r'\b(settings|open settings)\b').hasMatch(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'settings',
            () => _openSettingsWithFeedback(
              AppStrings.get('opening_app_settings'),
            ),
          );
          return;
        }

        if (!result.finalResult) return;

        if (RegExp(
          r'\b(continue|next|allow|grant|grant access|sunod|tuloy|sige|magpatuloy|payagan|magsimula)\b',
        ).hasMatch(heard)) {
          await _finishLocalVoiceCommand(heard, 'continue', () async {
            await _handlePrimaryAction();
          });
          return;
        }

        if (_currentPermStage == _PermissionStage.privacy &&
            RegExp(
              r'\b(do not allow|dont allow|huwag payagan|decline|not now|hindi muna)\b',
            ).hasMatch(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'privacy_decline',
            () => _handlePrivacyDecline(),
          );
          return;
        }

        await _finishLocalVoiceCommand(
          heard,
          'unknown',
          () => _speakFeedback(AppStrings.get('command_not_recognized')),
          routeType: 'UNKNOWN',
        );
      },
    );
    return didStart;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Build
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildStageProgress() {
    return Semantics(
      label: talkBackText(
        AppStrings.get(
          'onboarding_step_of',
          params: {'current': '${_flowIndex + 1}', 'total': '$_totalFlowSteps'},
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(_totalFlowSteps, (index) {
          final active = index == _flowIndex;
          final done = index < _flowIndex;
          return ExcludeSemantics(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              height: 10,
              width: active ? 32 : 10,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: done
                    ? AppColors.success
                    : active
                    ? _slideAccent
                    : AppColors.hairline,
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildFeaturesList() {
    const items = <(IconData, String)>[
      (Icons.camera_alt_rounded, 'onboarding_feature_camera'),
      (Icons.account_balance_wallet_rounded, 'onboarding_feature_savings'),
      (Icons.campaign_rounded, 'onboarding_feature_report'),
      (Icons.settings_rounded, 'onboarding_feature_settings'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _OnboardingFeatureTile(
            icon: items[i].$1,
            text: AppStrings.get(items[i].$2),
          ),
        ],
      ],
    );
  }

  Widget _buildWelcomeBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Center(
          child: Semantics(
            label: AppStrings.get('sonarsight_logo_semantics'),
            image: true,
            child: SizedBox(
              width: 128,
              height: 128,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.logoPlate,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Padding(
                  // Keep full eye mark inside the plate (no edge crop).
                  padding: const EdgeInsets.all(18),
                  child: ExcludeSemantics(
                    child: Image.asset(
                      'assets/images/logo.png',
                      fit: BoxFit.contain,
                      alignment: Alignment.center,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          _slideDescription,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final showHoldButton = _voiceCommandsEnabled && _microphoneGranted;
    final primaryEnabled = !_isBusy && !_isAwaitingSystemPrompt;
    final primaryLabel = _isAwaitingSystemPrompt
        ? AppStrings.get('permission_prompt_open')
        : _primaryButtonLabel;
    final isFeatures = _currentIntroSlide == _IntroSlide.features;
    final isWelcome = _currentIntroSlide == _IntroSlide.welcome;

    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Focus(
            focusNode: _headerFocusNode,
            child: AppScreenHeader(
              title: _slideTitle,
              onBack: _flowIndex > 0 && !_isBusy && !_isAwaitingSystemPrompt
                  ? () => unawaited(_goBackSlide())
                  : null,
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: ResponsiveContent(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildStageProgress(),
                      const SizedBox(height: 20),
                      Expanded(
                        child: FitOrScroll(
                          controller: _pageScroll,
                          child: isWelcome
                              ? _buildWelcomeBody()
                              : isFeatures
                              ? _buildFeaturesList()
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      _slideDescription,
                                      style: TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        height: 1.4,
                                      ),
                                    ),
                                    if (_currentPermStage ==
                                        _PermissionStage.privacy) ...[
                                      const SizedBox(height: 16),
                                      Text(
                                        AppStrings.get(
                                          'onboarding_privacy_metadata',
                                        ),
                                        style: const TextStyle(
                                          color: AppColors.success,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          height: 1.35,
                                        ),
                                      ),
                                    ],
                                    if (_inlineStatusMessage != null) ...[
                                      const SizedBox(height: 16),
                                      Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          _inlineStatusMessage!,
                                          style: const TextStyle(
                                            color: Color(0xFF78350F),
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Semantics(
                        button: true,
                        enabled: primaryEnabled,
                        excludeSemantics: true,
                        label: _primaryButtonSemanticsLabel,
                        onTap: primaryEnabled ? _handlePrimaryAction : null,
                        child: AppPrimaryButton(
                          label: primaryLabel,
                          height: 56,
                          backgroundColor: _slideAccent,
                          onPressed: primaryEnabled
                              ? _handlePrimaryAction
                              : null,
                        ),
                      ),
                      if (_currentPermStage == _PermissionStage.privacy)
                        Semantics(
                          button: true,
                          enabled: !(_isBusy || _isAwaitingSystemPrompt),
                          excludeSemantics: true,
                          label: talkBackText(
                            AppStrings.get('onboarding_do_not_allow'),
                          ),
                          onTap: (_isBusy || _isAwaitingSystemPrompt)
                              ? null
                              : _handlePrivacyDecline,
                          child: TextButton(
                            onPressed: (_isBusy || _isAwaitingSystemPrompt)
                                ? null
                                : _handlePrivacyDecline,
                            child: Text(
                              AppStrings.get('onboarding_do_not_allow'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: AppBottomChrome(
        onBack: () => unawaited(_handleNavBack()),
        onHome: () => unawaited(_handleNavHome()),
        onBackToTop: () => unawaited(_scrollToTop()),
        mic: showHoldButton
            ? HoldToSpeakButton(
                isActive: _isPushToTalkActive,
                isEnabled: _voiceCommandsEnabled && _microphoneGranted,
                width: double.infinity,
                label: AppStrings.get('tap_to_speak'),
                disabledLabel: AppStrings.get('voice_permission_required'),
                disabledHint: _microphoneBlocked
                    ? AppStrings.get('open_settings_btn')
                    : AppStrings.get('mic_required_msg'),
                onDisabledTap: () =>
                    unawaited(_handleDisabledHoldToSpeakTap()),
                onLongPressStart: (_) => unawaited(_startPushToTalk()),
                onLongPressEnd: (_) =>
                    unawaited(_stopPushToTalk(withDelay: true)),
                onLongPressCancel: () => unawaited(_stopPushToTalk()),
              )
            : null,
      ),
    );
  }
}

class _OnboardingFeatureTile extends StatelessWidget {
  final IconData icon;
  final String text;

  const _OnboardingFeatureTile({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      readOnly: true,
      excludeSemantics: true,
      label: a11yText(text),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.iconTile,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: AppColors.onSurfaceBrand, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: AppColors.onSurfaceBrand,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
