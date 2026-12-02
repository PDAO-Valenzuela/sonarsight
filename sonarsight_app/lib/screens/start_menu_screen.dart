import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../database/database_helper.dart';
import '../services/accessible_announce.dart';
import '../services/goal_celebration_service.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/global_voice_router.dart';
import '../services/voice_command_service.dart';
import '../services/voice_screen_guide.dart';
import '../services/report_service.dart';
import '../services/voice_interaction_helper.dart';
import '../services/tflite_currency_detector.dart';
import '../navigation/app_route_observer.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../widgets/app_chrome.dart';
import '../widgets/hold_to_speak_button.dart';
import 'report_screen.dart';
import 'camera_screen.dart';
import 'rename_categories_screen.dart';
import 'settings_screen.dart';
import 'savings_screen.dart';

class StartMenuScreen extends StatefulWidget {
  final String? initialName;

  const StartMenuScreen({super.key, this.initialName});

  @override
  State<StartMenuScreen> createState() => _StartMenuScreenState();
}

class _StartMenuScreenState extends State<StartMenuScreen>
    with WidgetsBindingObserver, RouteAware {
  String userName = 'User';
  final VoiceCommandService _voice = VoiceCommandService();
  bool _isTtsReady = false;
  bool _ttsEnabled = true;
  bool _isVoiceReady = false;
  bool _voiceCommandsEnabled = true;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  bool _isHomeWelcomeSpeaking = false;
  bool _isNavigating = false;
  bool _hasMicStatusSnapshot = false;
  bool _lastMicGranted = false;
  String? _homeFallbackText;
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  String _lastSpokenForLog = '';
  int _speakRequestId = 0;
  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1200);
  final FocusNode _headerFocusNode = FocusNode(debugLabel: 'homeHeader');
  final ScrollController _pageScroll = ScrollController();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  void _logVoice(String message) {
    debugPrint('[VOICE][StartMenu] $message');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    userName = widget.initialName?.trim().isNotEmpty == true
        ? widget.initialName!.trim()
        : 'User';
    unawaited(_initThenLoad());
    unawaited(_refreshMicrophoneStatusSnapshot());
    unawaited(_initializeVoice());
    unawaited(_preloadOnDeviceModel());
    _initializeReportSyncListener();
  }

  /// Warm TFLite on Home so opening Camera does not spike CPU/RAM as hard
  /// (that spike often drops wireless ADB / Flutter logs).
  Future<void> _preloadOnDeviceModel() async {
    try {
      await TfliteCurrencyDetector.instance.ensureLoaded();
      debugPrint(
        'Home: TFLite preload ready=${TfliteCurrencyDetector.instance.isReady}',
      );
    } catch (e) {
      debugPrint('Home: TFLite preload failed: $e');
    }
  }

  Future<void> _initThenLoad() async {
    await _initializeTts();
    await loadSavedUser();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is ModalRoute<void>) {
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    _pageScroll.dispose();
    _headerFocusNode.dispose();
    appRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySubscription?.cancel();
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    super.dispose();
  }

  @override
  void didPopNext() {
    // Returning from Camera/Ipon/Settings already said "Bumabalik sa home."
    // Only speak the full welcome when that skip flag is not set.
    unawaited(_announceHomeLocation());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_announceMicrophonePermissionChange());
      unawaited(_initializeTts());
      // Refresh name only — do not re-speak the full home welcome on resume.
      unawaited(loadSavedUser(announce: false));
    }
  }

  Future<void> _refreshMicrophoneStatusSnapshot() async {
    final status = await Permission.microphone.status;
    _lastMicGranted = status.isGranted;
    _hasMicStatusSnapshot = true;
  }

  Future<void> _announceMicrophonePermissionChange() async {
    final status = await Permission.microphone.status;
    final isGrantedNow = status.isGranted;

    if (_hasMicStatusSnapshot && !_lastMicGranted && isGrantedNow) {
      await _speakFeedback(AppStrings.get('voice_access_confirmed'));
    }

    _lastMicGranted = isGrantedNow;
    _hasMicStatusSnapshot = true;
  }

  void _initializeReportSyncListener() {
    unawaited(ReportService.instance.retryQueuedReports());
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      final online = results.any((result) => result != ConnectivityResult.none);
      if (!online) return;
      unawaited(ReportService.instance.retryQueuedReports());
    });
  }

  Future<void> _initializeTts() async {
    try {
      await TtsService.instance.initialize();
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
      // Announced after user profile loads to greet with the correct name.
    } catch (_) {
      _isTtsReady = false;
    }
  }

  String _buildHomeTtsMessage(String name) {
    // Visible header is "SonarSight"; TTS still greets by saved name.
    if (name == AppStrings.get('default_user_name')) {
      return AppStrings.get('welcome', params: {'name': name});
    }
    return AppStrings.get('home_welcome_tts', params: {'name': name});
  }

  Future<void> _announceHomeLocation() async {
    if (!mounted) return;
    if (_isHomeWelcomeSpeaking) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    // Returning from Camera already announced "Bumabalik sa Home Menu."
    // Stopping TTS here used to kill that line, leaving the user in silence.
    if (TtsOpeningGuard.consumeSkipHomeWelcome()) return;
    if (TtsOpeningGuard.shouldProtectSpeech()) return;
    // Claim the slot before the delay so didPopNext + await-after-push
    // cannot double-fire the welcome.
    _isHomeWelcomeSpeaking = true;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 280));
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (TtsOpeningGuard.consumeSkipHomeWelcome()) return;
      if (TtsOpeningGuard.shouldProtectSpeech()) return;
      final baseMessage = _buildHomeTtsMessage(userName);
      final showMenuIntro = !(await DatabaseHelper.instance
          .getHomeMenuIntroPlayed());
      var message = '$baseMessage ${AppStrings.get('guide_home')}';
      if (showMenuIntro) {
        message = '$message ${AppStrings.get('home_menu_intro_tts')}';
      } else if (_homeFallbackText != null) {
        message = '$baseMessage. $_homeFallbackText';
      }
      // Kill any leftover onboarding/name/vision speech before home speaks.
      await TtsService.instance.stop();
      if (!mounted) return;
      await _speakFeedback(
        message,
        interrupt: true,
        allowWelcomeInterruption: true,
      );
      if (showMenuIntro) {
        await DatabaseHelper.instance.setHomeMenuIntroPlayed(true);
      }
      await _announceMicrophoneRecoveryIfBlocked();
      await _announceGoalCelebrationIfPending();
    } finally {
      _isHomeWelcomeSpeaking = false;
    }
  }

  Future<void> _announceGoalCelebrationIfPending() async {
    await DatabaseHelper.instance.evaluateAndNotifyGoalProgress();
    final celebration = GoalCelebrationService.take();
    if (celebration == null) return;
    if (celebration.goal.id != null && !celebration.restarted) {
      await DatabaseHelper.instance
          .markGoalCelebrationShown(celebration.goal.id!);
    }
    final message = celebration.restarted
        ? AppStrings.get(
            'wallet_goal_complete_restarted',
            params: {'title': celebration.goal.displayTitle},
          )
        : AppStrings.get(
            'wallet_goal_complete_cheer',
            params: {'title': celebration.goal.displayTitle},
          );
    await _speakFeedback(message, interrupt: false);
    if (!celebration.restarted) {
      await _speakFeedback(
        AppStrings.get('wallet_goal_set_next_prompt'),
        interrupt: false,
      );
    }
  }

  Future<void> _announceMicrophoneRecoveryIfBlocked() async {
    final status = await Permission.microphone.status;
    if (!(status.isPermanentlyDenied || status.isRestricted)) {
      return;
    }

    _lastMicGranted = status.isGranted;
    _hasMicStatusSnapshot = true;

    await _speakFeedback(
      AppStrings.get('mic_permission_blocked'),
      interrupt: true,
    );
  }

  Future<void> _initializeVoice() async {
    final voiceEnabled = await DatabaseHelper.instance
        .getVoiceCommandsEnabled();
    _ttsEnabled = await DatabaseHelper.instance.getTtsEnabled();
    _voiceCommandsEnabled = voiceEnabled;
    if (!voiceEnabled) {
      _isVoiceReady = false;
      await _voice.stop();
      if (mounted) {
        setState(() {});
      }
      return;
    }

    _isVoiceReady = await _voice.initialize();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _startPushToTalk() async {
    _isHomeWelcomeSpeaking = false;
    _heardSpeechThisPress = false;
    _logVoice('start push-to-talk requested');
    final started = await VoiceInteractionHelper.runPushToTalkSession(
      voiceCommandsEnabled: _voiceCommandsEnabled,
      isPushToTalkActive: () => _isPushToTalkActive,
      setPushToTalkActive: (active) {
        if (mounted) {
          setState(() => _isPushToTalkActive = active);
        }
      },
      voice: _voice,
      stopTts: TtsService.instance.stop,
      ensureVoiceReady: () async {
        if (_isVoiceReady) return true;
        final ok = await _voice.initialize(
          onPermissionExplain: _handleMicrophonePermissionExplain,
        );
        if (mounted) {
          setState(() => _isVoiceReady = ok);
        }
        return ok;
      },
      listenOnce: _startVoiceNavigation,
      isMounted: () => mounted,
    );
    _logVoice(
      'start push-to-talk finished: started=$started active=$_isPushToTalkActive',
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
    final isBlocked =
        status == PermissionStatus.permanentlyDenied ||
        status == PermissionStatus.restricted;

    if (isBlocked) {
      if (!mounted) return;
      final shouldOpenSettings = await showAppConfirmDialog(
        context: context,
        title: AppStrings.get('mic_required_title'),
        message: AppStrings.get('mic_permission_blocked'),
        cancelLabel: AppStrings.get('not_now_btn'),
        confirmLabel: AppStrings.get('open_settings_btn'),
        icon: Icons.mic_rounded,
        speak: (speech) => _speakFeedback(speech, interrupt: true),
      );
      if (shouldOpenSettings) {
        await openAppSettings();
      }
      return;
    }

    await _speakFeedback(AppStrings.get('mic_needed_allow'), interrupt: true);
  }

  Future<void> _stopPushToTalk({bool withDelay = false}) async {
    _logVoice(
      'stop push-to-talk requested: withDelay=$withDelay active=$_isPushToTalkActive listening=${_voice.isListening}',
    );
    final wasActive = _isPushToTalkActive;
    await VoiceInteractionHelper.endPushToTalkSession(
      wasActive: wasActive,
      setPushToTalkActive: (active) {
        if (mounted) {
          setState(() => _isPushToTalkActive = active);
        }
      },
      stopVoice: _voice.stop,
      voice: _voice,
      heardSpeechThisPress: _heardSpeechThisPress,
      speakNoSpeech: () =>
          _speakFeedback(AppStrings.get('no_speech_detected')),
      onResetHeardSpeech: () => _heardSpeechThisPress = false,
    );
    _logVoice(
      'stop push-to-talk finished: active=$_isPushToTalkActive listening=${_voice.isListening}',
    );
  }

  Future<void> _handleDisabledHoldToSpeakTap() async {
    await _speakFeedback(
      AppStrings.get('voice_commands_off_open_settings'),
      interrupt: true,
    );
  }

  Future<bool> _startVoiceNavigation() async {
    if (!_isVoiceReady) {
      _logVoice('voice navigation start skipped because voice is not ready');
      return false;
    }

    var handled = false;
    var lastHeard = '';
    _logVoice('voice navigation listenOnce starting');
    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: VoiceInteractionHelper.singleShotPauseFor,
      onResult: (result) async {
        if (handled) return;
        final heard = VoiceCommandParser.normalize(result.recognizedWords);
        final stitched = VoiceCommandParser.normalize(_voice.lastRecognizedWords);
        final usable = heard.isNotEmpty
            ? heard
            : stitched;
        _logVoice(
          'result received: final=${result.finalResult} heard="$heard"',
        );
        if (usable.isNotEmpty) {
          lastHeard = usable;
          _heardSpeechThisPress = true;
          _logVoice('speech heard');
        }
        if (usable.isEmpty) {
          return;
        }
        if (_isPushToTalkActive) {
          return;
        }

        handled = await _dispatchHomeVoiceUtterance(
          usable,
          isFinalResult: result.finalResult,
        );
      },
    );

    if (!handled && mounted) {
      final leftover = VoiceCommandParser.normalize(
        lastHeard.isNotEmpty ? lastHeard : _voice.lastRecognizedWords,
      );
      if (leftover.isNotEmpty) {
        _logVoice('dispatching leftover after listenOnce: "$leftover"');
        handled = await _dispatchHomeVoiceUtterance(
          leftover,
          isFinalResult: true,
        );
      }
    }

    _logVoice('voice navigation listenOnce completed: didStart=$didStart');
    return didStart;
  }

  Future<bool> _dispatchHomeVoiceUtterance(
    String heard, {
    required bool isFinalResult,
  }) async {
    if (VoiceCommandParser.isHelpCommand(heard) ||
        VoiceScreenGuide.isOrientationAsk(heard)) {
      await _stopPushToTalk();
      _lastSpokenForLog = '';
      await _speakFeedback(VoiceScreenGuide.help('home'));
      VoiceCommandLog.summary(
        input: heard,
        routeType: 'LOCAL_REGEX',
        action: 'help',
        response: _lastSpokenForLog,
      );
      return true;
    }

    if (await handleGlobalVoiceCommand(
      context,
      heard,
      isFinalResult: isFinalResult,
      allowCloud: false,
    )) {
      await _stopPushToTalk();
      return true;
    }

    if (VoiceCommandParser.parseReportCommand(heard)) {
      await _stopPushToTalk();
      final isFakeMoney =
          VoiceCommandParser.isFakeMoneyReportIntent(heard);
      unawaited(_openReportScreen(heard));
      VoiceCommandLog.summary(
        input: heard,
        routeType: 'LOCAL_REGEX',
        action: isFakeMoney ? 'counterfeit' : 'report',
        response: isFakeMoney
            ? AppStrings.get('report_entry_counterfeit')
            : AppStrings.get('report_entry_chooser'),
      );
      return true;
    }

    final nav = VoiceCommandParser.parseNavigationCommand(heard);
    _logVoice(
      'navigation parse result=${nav?.destination ?? (nav?.exitApp == true ? 'exit' : 'null')}',
    );

    if (nav != null) {
      await _stopPushToTalk();
      _lastSpokenForLog = '';

      if (nav.exitApp) {
        await _speakFeedback(AppStrings.get('exiting_app'), interrupt: true);
        VoiceCommandLog.summary(
          input: heard,
          routeType: 'LOCAL_REGEX',
          action: 'exit',
          response: _lastSpokenForLog,
        );
        await SystemNavigator.pop();
        return true;
      }

      switch (nav.destination) {
        case 'camera':
          unawaited(_openCurrencyRecognition());
          VoiceCommandLog.summary(
            input: heard,
            routeType: 'LOCAL_REGEX',
            action: 'camera',
            response: _lastSpokenForLog.isNotEmpty
                ? _lastSpokenForLog
                : 'Opening camera',
          );
          break;
        case 'savings':
          unawaited(_openSavingsOverview(heard));
          VoiceCommandLog.summary(
            input: heard,
            routeType: 'LOCAL_REGEX',
            action: 'savings',
            response: _lastSpokenForLog.isNotEmpty
                ? _lastSpokenForLog
                : 'Opening savings',
          );
          break;
        case 'settings':
          unawaited(_openSettings());
          VoiceCommandLog.summary(
            input: heard,
            routeType: 'LOCAL_REGEX',
            action: 'settings',
            response: _lastSpokenForLog.isNotEmpty
                ? _lastSpokenForLog
                : 'Opening settings',
          );
          break;
        case 'rename_categories':
          unawaited(_openRenameCategories());
          VoiceCommandLog.summary(
            input: heard,
            routeType: 'LOCAL_REGEX',
            action: 'rename_categories',
            response: _lastSpokenForLog.isNotEmpty
                ? _lastSpokenForLog
                : 'Opening rename categories',
          );
          break;
        case 'back':
          await _speakFeedback(AppStrings.get('already_at_home'));
          VoiceCommandLog.summary(
            input: heard,
            routeType: 'LOCAL_REGEX',
            action: 'back',
            response: _lastSpokenForLog,
          );
          break;
      }
      return true;
    }

    if (!isFinalResult) return false;

    if (await handleCloudNavFallback(context, heard)) {
      await _stopPushToTalk();
      return true;
    }

    await _stopPushToTalk();
    _lastSpokenForLog = '';
    await _speakFeedback(AppStrings.get('command_not_recognized'));
    VoiceCommandLog.summary(
      input: heard,
      routeType: 'UNKNOWN',
      action: 'unknown',
      response: _lastSpokenForLog,
    );
    return true;
  }

  Future<void> _openReportScreen([String? heard]) async {
    await _voice.stop();
    _isPushToTalkActive = false;
    _isVoiceReady = false;
    _isHomeWelcomeSpeaking = false;
    if (!mounted) return;
    await ReportScreen.openFromVoice(
      context,
      sourceScreen: 'Home',
      utterance: heard,
    );
    if (!mounted) return;
    unawaited(_initializeVoice());
    await _initializeTts();
    // didPopNext already announces home — do not speak welcome twice.
  }

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _pageScroll,
      headerFocus: _headerFocusNode,
      context: context,
    );
  }

  Future<void> _speakFeedback(
    String message, {
    bool interrupt = true,
    bool allowWelcomeInterruption = false,
  }) async {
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
    if (!isScreenReaderEnabled() && (!_isTtsReady || !_ttsEnabled)) return;
    debugPrint('[VOICE][StartMenu] app responds="$text"');
    if (_isHomeWelcomeSpeaking && !allowWelcomeInterruption) return;

    final now = DateTime.now();
    if (_lastSpokenMessage == text &&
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
      // Keep UI stable even when TTS is unavailable.
    }
  }

  Future<void> loadSavedUser({bool announce = true}) async {
    try {
      final db = DatabaseHelper.instance;
      final savedUser = await db.getFirstUser();

      if (!mounted) return;

      _applyResolvedName(savedUser?.name);
      if (announce) await _announceHomeLocation();
    } catch (_) {
      // Keep initial/fallback name if local DB is unavailable.
      if (!mounted) return;
      _applyResolvedName(null);
      if (announce) await _announceHomeLocation();
    }
  }

  void _applyResolvedName(String? rawName) {
    final savedName = rawName?.trim();
    final resolvedName = (savedName != null && savedName.isNotEmpty)
        ? savedName
        : 'User';
    setState(() {
      userName = resolvedName;
      // Spoken welcome still uses the saved name; the visible header is SonarSight.
      _homeFallbackText = null;
    });
  }

  Future<void> _setAppLanguage(String langCode) async {
    final normalized = langCode == 'en' ? 'en' : 'tl';
    if (AppStrings.activeLanguage == normalized) {
      final message = normalized == 'en'
          ? AppStrings.get('language_set_english')
          : AppStrings.get('language_set_tagalog');
      await _speakFeedback(message, interrupt: true);
      return;
    }
    TtsOpeningGuard.clear();
    await TtsService.instance.setAppLanguage(normalized);
    _ttsEnabled = TtsService.instance.isEnabled;
    _isTtsReady = TtsService.instance.isReady;
    if (!mounted) return;
    setState(() {});
    final message = normalized == 'en'
        ? AppStrings.get('language_set_english')
        : AppStrings.get('language_set_tagalog');
    await _speakFeedback(message, interrupt: true);
  }

  Future<void> _openCurrencyRecognition() async {
    if (_isNavigating) return;
    setState(() => _isNavigating = true);

    await _voice.stop();
    _isPushToTalkActive = false;
    _isVoiceReady = false;
    _isHomeWelcomeSpeaking = false;
    if (!mounted) return;
    // Destination speaks "Recognize currency." — do not mark skip here
    // (that raced and muted the camera open cue).

    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SonarSightCameraScreen()))
        .whenComplete(() {
          if (mounted) setState(() => _isNavigating = false);
        });
    if (!mounted) return;
    unawaited(_initializeVoice());
    await _initializeTts();
  }

  Future<void> _openRenameCategories() async {
    if (_isNavigating) return;
    setState(() => _isNavigating = true);

    await _voice.stop();
    if (!mounted) return;
    _isPushToTalkActive = false;
    _isVoiceReady = false;
    _isHomeWelcomeSpeaking = false;
    if (!mounted) return;

    await Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => const RenameCategoriesScreen(parentIsHome: true),
          ),
        )
        .whenComplete(() {
          if (mounted) setState(() => _isNavigating = false);
        });

    if (!mounted) return;
    unawaited(_initializeVoice());
    await _initializeTts();
  }

  Future<void> _openSettings() async {
    if (_isNavigating) return;
    setState(() => _isNavigating = true);

    await _voice.stop();
    if (!mounted) return;
    _isPushToTalkActive = false;
    _isVoiceReady = false;
    _isHomeWelcomeSpeaking = false;
    if (!mounted) return;

    await Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => SettingsScreen(
              onNameSaved: (name) {
                if (!mounted) return;
                _applyResolvedName(name);
              },
            ),
          ),
        )
        .whenComplete(() {
          if (mounted) setState(() => _isNavigating = false);
        });

    if (!mounted) return;
    await loadSavedUser(announce: false);
    unawaited(_initializeVoice());
    await _initializeTts();
  }

  Future<void> _openSavingsOverview([String? heard]) async {
    if (_isNavigating) return;
    setState(() => _isNavigating = true);

    await _voice.stop();
    _isPushToTalkActive = false;
    _isVoiceReady = false;
    _isHomeWelcomeSpeaking = false;
    if (!mounted) return;
    await Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => SavingsScreen(
              pendingFollowup: heard != null
                  ? voiceFollowupFor('savings', heard)
                  : null,
              initialUtterance: heard,
            ),
          ),
        )
        .whenComplete(() {
          if (mounted) setState(() => _isNavigating = false);
        });
    if (!mounted) return;
    unawaited(_initializeVoice());
    await _initializeTts();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppColors.statusBarLightIcons,
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SafeArea(
                top: false,
                bottom: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Focus(
                      focusNode: _headerFocusNode,
                      child: AppScreenHeader(
                        title: AppStrings.get('sonarsight_label'),
                        excludeTitleSemantics: true,
                        titleWidget: Row(
                          children: [
                            ExcludeSemantics(
                              child: Image.asset(
                                'assets/images/logo.png',
                                width: 44,
                                height: 44,
                                fit: BoxFit.contain,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                AppStrings.get('sonarsight_label'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.onBrandFill,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppLanguageSegmentedToggle(
                              selectedCode: AppStrings.activeLanguage == 'en'
                                  ? 'en'
                                  : 'tl',
                              onChanged: (code) =>
                                  unawaited(_setAppLanguage(code)),
                            ),
                            const SizedBox(height: 14),
                            Expanded(
                              flex: 13,
                              child: _HomeMenuButton(
                                label: AppStrings.get('recognize_currency'),
                                icon: Icons.camera_alt_rounded,
                                emphasized: true,
                                onPressed: _openCurrencyRecognition,
                                onSpeak: _speakFeedback,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Expanded(
                              flex: 10,
                              child: _HomeMenuButton(
                                label: AppStrings.get('savings'),
                                icon: Icons.account_balance_wallet_rounded,
                                onPressed: _openSavingsOverview,
                                onSpeak: _speakFeedback,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Expanded(
                              flex: 10,
                              child: _HomeMenuButton(
                                label: AppStrings.get('report_hub_label'),
                                icon: Icons.campaign_rounded,
                                onPressed: () =>
                                    unawaited(_openReportScreen()),
                                onSpeak: _speakFeedback,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Expanded(
                              flex: 10,
                              child: _HomeMenuButton(
                                label: AppStrings.get('settings'),
                                icon: Icons.settings_rounded,
                                onPressed: _openSettings,
                                onSpeak: _speakFeedback,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: AppBottomChrome(
          onBack: () => unawaited(
            _speakFeedback(AppStrings.get('already_at_home')),
          ),
          onHome: () => unawaited(
            _speakFeedback(AppStrings.get('already_at_home')),
          ),
          onBackToTop: () => unawaited(_scrollToTop()),
          mic: _voiceCommandsEnabled
              ? HoldToSpeakButton(
                  isActive: _isPushToTalkActive,
                  isEnabled: _voiceCommandsEnabled,
                  width: double.infinity,
                  disabledLabel: AppStrings.get('voice_commands_off_label'),
                  disabledHint: AppStrings.get('voice_commands_off_hint'),
                  onDisabledTap: () =>
                      unawaited(_handleDisabledHoldToSpeakTap()),
                  onLongPressStart: (details) =>
                      unawaited(_startPushToTalk()),
                  onLongPressEnd: (details) => unawaited(_stopPushToTalk()),
                  onLongPressCancel: () =>
                      unawaited(_stopPushToTalk(withDelay: false)),
                )
              : null,
        ),
      ),
    );
  }
}

class _HomeMenuButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool emphasized;
  final Future<void> Function(String message, {bool interrupt}) onSpeak;

  const _HomeMenuButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    required this.onSpeak,
    this.emphasized = false,
  });

  @override
  Widget build(BuildContext context) {
    final background = emphasized ? AppColors.navy : AppColors.surface;
    final foreground = emphasized ? Colors.white : AppColors.onSurfaceBrand;
    final badgeFill = emphasized
        ? const Color(0x33FFFFFF)
        : AppColors.accentSoft;
    final radius = BorderRadius.circular(22);

    return SizedBox.expand(
      child: Semantics(
        button: true,
        label: a11yText(label),
        excludeSemantics: true,
        onTap: onPressed,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: radius,
            border: emphasized
                ? null
                : Border.all(color: AppColors.cardBorder, width: 1.5),
            boxShadow: emphasized
                ? AppColors.chromeDropShadow
                : AppColors.cardShadow,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
              onTap: onPressed,
              borderRadius: radius,
              // Avoid extra TTS while TalkBack already announces the focused control.
              onLongPress: isScreenReaderEnabled()
                  ? null
                  : () {
                      unawaited(onSpeak(label, interrupt: true));
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: badgeFill,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(icon, size: 28, color: foreground),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 28,
                      color: foreground.withValues(alpha: 0.85),
                    ),
                  ],
                ),
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }
}
