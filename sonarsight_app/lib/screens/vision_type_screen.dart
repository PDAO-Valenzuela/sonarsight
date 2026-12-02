import 'dart:async';

import 'package:flutter/material.dart';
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
import 'start_menu_screen.dart';

class VisionTypeScreen extends StatefulWidget {
  final String userName;

  const VisionTypeScreen({super.key, required this.userName});

  @override
  State<VisionTypeScreen> createState() => _VisionTypeScreenState();
}

class _VisionTypeScreenState extends State<VisionTypeScreen> {
  final VoiceCommandService _voice = VoiceCommandService();
  bool _isTtsReady = false;
  bool _ttsEnabled = true;
  bool _isNavigating = false;
  bool _isVoiceReady = false;
  bool _voiceCommandsEnabled = true;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  String? _selectedVisionType;
  final FocusNode _headerFocusNode = FocusNode(debugLabel: 'visionHeader');
  final ScrollController _pageScroll = ScrollController();
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  int _speakRequestId = 0;
  String _lastSpokenForLog = '';
  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1200);

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _pageScroll.dispose();
    _headerFocusNode.dispose();
    _speakRequestId++;
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await _initializeTts();
    await _initializeVoice();
    await _speakFeedback(
      '${AppStrings.get('tell_us_vision')}. '
      '${AppStrings.get('vision_description')} '
      '${AppStrings.get('totally_blind')}. ${AppStrings.get('blind_desc')} '
      '${AppStrings.get('partially_blind')}. ${AppStrings.get('low_vision_desc')} '
      '${AppStrings.get('prefer_not_say')}. ${AppStrings.get('prefer_not_say_desc')} '
      '${AppStrings.get('continue')}.',
      interrupt: true,
    );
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
    final voiceEnabled = await DatabaseHelper.instance
        .getVoiceCommandsEnabled();
    _voiceCommandsEnabled = voiceEnabled;
    if (!voiceEnabled) {
      _isVoiceReady = false;
      await _voice.stop();
      if (mounted) setState(() {});
      return;
    }
    _isVoiceReady = await _voice.initialize();
    if (mounted) setState(() {});
  }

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
      if (effectiveInterrupt) TtsOpeningGuard.clear();
      if (!mounted || !_isTtsReady || requestId != _speakRequestId) return;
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

  Future<void> _startPushToTalk() async {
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
      listenOnce: _startVoiceListening,
      isMounted: () => mounted,
    );
    if (!mounted) return;
    await _stopPushToTalk();
    if (!started) {
      await _speakFeedback(AppStrings.get('mic_start_failed'), interrupt: true);
    }
  }

  Future<void> _stopPushToTalk() async {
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

  Future<void> _handleMicrophonePermissionExplain(
    PermissionStatus status,
  ) async {
    await _speakFeedback(AppStrings.get('mic_required_msg'), interrupt: true);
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

  Future<bool> _startVoiceListening() async {
    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: const Duration(seconds: 5),
      onResult: (result) async {
        final heard = VoiceCommandParser.normalize(result.recognizedWords);
        if (heard.isNotEmpty) {
          _heardSpeechThisPress = true;
        }
        if (heard.isEmpty) return;
        if (_isPushToTalkActive) return;

        if (VoiceCommandParser.isHelpCommand(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'help',
            () => _speakFeedback(AppStrings.get('vision_type_help_tts')),
          );
          return;
        }

        if (!result.finalResult) return;

        if (await handleGlobalVoiceCommand(
          context,
          heard,
          isFinalResult: result.finalResult,
        )) {
          await _stopPushToTalk();
          return;
        }

        if (heard.contains('totally') ||
            heard.contains('ganap') ||
            (heard.contains('blind') &&
                !heard.contains('partial') &&
                !heard.contains('low') &&
                !heard.contains('hindi lubos'))) {
          await _finishLocalVoiceCommand(
            heard,
            'totally_blind',
            () => _selectVisionType('Totally Blind'),
          );
          return;
        }

        if (heard.contains('partial') ||
            heard.contains('low vision') ||
            heard.contains('lowvision') ||
            heard.contains('low-vision') ||
            heard.contains('hindi lubos') ||
            (heard.contains('blind') && heard.contains('partial'))) {
          await _finishLocalVoiceCommand(
            heard,
            'partially_blind',
            () => _selectVisionType('Low Vision'),
          );
          return;
        }

        if (RegExp(
          r'\b(prefer not|not say|undisclosed|ayaw|huwag|wag sabihin|skip)\b',
        ).hasMatch(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'prefer_not_say',
            () => _selectVisionType('Prefer not to say'),
          );
          return;
        }

        if (RegExp(
          r'\b(continue|next|proceed|confirm|tuloy|sunod|sige|magpatuloy)\b',
        ).hasMatch(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'continue',
            () => _continueToApp(),
          );
          return;
        }

        if (RegExp(
          r'\b(back|go back|previous|bumalik|balik)\b',
        ).hasMatch(heard)) {
          await _finishLocalVoiceCommand(heard, 'back', () => _goBackToName());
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

  String _visionTypeLabel(String type) {
    if (type == 'Totally Blind') return AppStrings.get('totally_blind');
    if (type == 'Partially Blind' || type == 'Low Vision') {
      return AppStrings.get('partially_blind');
    }
    if (type == 'Prefer not to say') return AppStrings.get('prefer_not_say');
    return type;
  }

  Future<void> _selectVisionType(String type) async {
    if (_isNavigating) return;
    setState(() => _selectedVisionType = type);
    await _speakFeedback(
      '${_visionTypeLabel(type)}. ${AppStrings.get('continue')}.',
      interrupt: true,
    );
  }

  Future<void> _goBackToName() async {
    if (_isNavigating) return;
    _isNavigating = true;
    await _voice.stop();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message: AppStrings.get(
        'going_back_to',
        params: {'parent': AppStrings.get('dest_name')},
      ),
      leave: () {
        navigator.pushReplacement(
          MaterialPageRoute(builder: (_) => const NameEntryScreen()),
        );
      },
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

  Future<void> _continueToApp() async {
    if (_isNavigating) return;
    if (_selectedVisionType == null) {
      await _speakFeedback(
        AppStrings.get('vision_select_then_continue'),
        interrupt: true,
      );
      return;
    }
    _isNavigating = true;
    await DatabaseHelper.instance.setVisionType(_selectedVisionType!);
    if (!mounted) return;
    await _voice.stop();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message:
          '${AppStrings.get('vision_saved_continue', params: {'type': _visionTypeLabel(_selectedVisionType!)})} ${AppStrings.get('opening_screen', params: {'screen': AppStrings.get('dest_home')})}',
      leave: () {
        navigator.pushReplacement(
          MaterialPageRoute(
            builder: (_) => StartMenuScreen(initialName: widget.userName),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Focus(
            focusNode: _headerFocusNode,
            child: AppScreenHeader(
              title: AppStrings.get('tell_us_vision'),
              onBack: _isNavigating ? null : () => unawaited(_goBackToName()),
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: ResponsiveContent(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: FitOrScroll(
                          controller: _pageScroll,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                AppStrings.get('vision_description'),
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 24),
                              _VisionOption(
                                label: AppStrings.get('totally_blind'),
                                description: AppStrings.get('blind_desc'),
                                selected:
                                    _selectedVisionType == 'Totally Blind',
                                onTap: () => unawaited(
                                  _selectVisionType('Totally Blind'),
                                ),
                              ),
                              const SizedBox(height: 14),
                              _VisionOption(
                                label: AppStrings.get('partially_blind'),
                                description: AppStrings.get('low_vision_desc'),
                                selected:
                                    _selectedVisionType == 'Partially Blind' ||
                                    _selectedVisionType == 'Low Vision',
                                onTap: () => unawaited(
                                  _selectVisionType('Low Vision'),
                                ),
                              ),
                              const SizedBox(height: 14),
                              _VisionOption(
                                label: AppStrings.get('prefer_not_say'),
                                description: AppStrings.get(
                                  'prefer_not_say_desc',
                                ),
                                selected:
                                    _selectedVisionType == 'Prefer not to say',
                                onTap: () => unawaited(
                                  _selectVisionType('Prefer not to say'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Semantics(
                        button: true,
                        enabled: !_isNavigating,
                        excludeSemantics: true,
                        label: AppStrings.get('continue'),
                        onTap: _isNavigating
                            ? null
                            : () => unawaited(_continueToApp()),
                        child: AppPrimaryButton(
                          label: AppStrings.get('continue'),
                          height: 56,
                          onPressed: _isNavigating
                              ? null
                              : () => unawaited(_continueToApp()),
                        ),
                      ),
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
        onBack: () => unawaited(_goBackToName()),
        onHome: () => unawaited(_handleNavHome()),
        onBackToTop: () => unawaited(_scrollToTop()),
        mic: _voiceCommandsEnabled
            ? HoldToSpeakButton(
                isActive: _isPushToTalkActive,
                isEnabled: _voiceCommandsEnabled,
                width: double.infinity,
                label: AppStrings.get('tap_to_speak'),
                onLongPressStart: (_) => unawaited(_startPushToTalk()),
                onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
                onLongPressCancel: () => unawaited(_stopPushToTalk()),
              )
            : null,
      ),
    );
  }
}

class _VisionOption extends StatelessWidget {
  final String label;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  const _VisionOption({
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final state = selected
        ? AppStrings.get('vision_option_selected')
        : AppStrings.get('vision_option_unselected');
    final semanticsLabel = AppStrings.get(
      'vision_option_semantics',
      params: {'label': label, 'desc': description, 'state': state},
    );

    return Semantics(
      button: true,
      selected: selected,
      label: talkBackText(semanticsLabel),
      excludeSemantics: true,
      child: Material(
        color: selected ? AppColors.iconTile : AppColors.cardFill,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            constraints: const BoxConstraints(minHeight: 88),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? AppColors.blue : AppColors.cardBorder,
                width: selected ? 2.4 : 1.5,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: selected
                              ? AppColors.onSurfaceBrand
                              : AppColors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.onSurfaceBrand,
                    size: 28,
                  )
                else
                  const SizedBox(width: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
