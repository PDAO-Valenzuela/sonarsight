import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:async';

import '../database/database_helper.dart';
import '../models/user_profile.dart';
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
import 'report_screen.dart';
import 'start_menu_screen.dart';
import 'vision_type_screen.dart';

class NameEntryScreen extends StatefulWidget {
  const NameEntryScreen({super.key});

  @override
  State<NameEntryScreen> createState() => _NameEntryScreenState();
}

class _NameEntryScreenState extends State<NameEntryScreen> {
  final TextEditingController _nameController = TextEditingController();
  final VoiceCommandService _voice = VoiceCommandService();
  bool _isNavigating = false;
  bool _isTtsReady = false;
  bool _ttsEnabled = true;
  bool _isVoiceReady = false;
  bool _voiceCommandsEnabled = true;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  bool _defaultNameApplied = false;
  final FocusNode _headerFocusNode = FocusNode(debugLabel: 'nameEntryHeader');
  final ScrollController _pageScroll = ScrollController();
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  int _speakRequestId = 0;
  String _lastSpokenForLog = '';
  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1200);

  @override
  void initState() {
    super.initState();
    _initializeTts();
    unawaited(_initializeVoice());
    _loadSavedName();
  }

  @override
  void dispose() {
    _pageScroll.dispose();
    _headerFocusNode.dispose();
    _speakRequestId++;
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _handleNavBack() async {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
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

  Future<void> _initializeTts() async {
    try {
      await TtsService.instance.initialize();
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
      if (!_isTtsReady || !_ttsEnabled) return;
      await _speakFeedback(
        '${AppStrings.get('name_entry_title')}. '
        '${AppStrings.get('name_entry_subtitle')} '
        '${AppStrings.get('continue')}.',
        interrupt: true,
      );
    } catch (_) {
      _isTtsReady = false;
    }
  }

  Future<void> _initializeVoice() async {
    final voiceEnabled = await DatabaseHelper.instance
        .getVoiceCommandsEnabled();
    _ttsEnabled = await DatabaseHelper.instance.getTtsEnabled();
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
    var lastHeard = '';
    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: const Duration(seconds: 5),
      onResult: (result) async {
        final heard = VoiceCommandParser.normalize(result.recognizedWords);
        if (heard.isNotEmpty) {
          _heardSpeechThisPress = true;
          lastHeard = heard;
        }
        if (heard.isEmpty) return;
        if (_isPushToTalkActive) return;

        // This screen is primarily name dictation. Prefer filling the name
        // field; only allow short whole-utterance escape / continue commands.
        if (VoiceCommandParser.isHelpCommand(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'help',
            () => _speakFeedback(AppStrings.get('name_entry_help_tts')),
          );
          return;
        }

        if (RegExp(
          r'^(skip|laktawan|lakawan)(\s+na)?(\s+po)?$',
        ).hasMatch(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'skip',
            () => _skipWithDefaultName(),
          );
          return;
        }

        if (RegExp(
              r'^(continue|next|proceed|save|tuloy|sunod|sige|magpatuloy)'
              r'(\s+na)?(\s+po)?$',
            ).hasMatch(heard) ||
            VoiceCommandParser.isExplicitDictationCommitCommand(heard)) {
          await _finishLocalVoiceCommand(
            heard,
            'continue',
            () => _continueToNext(),
          );
          return;
        }

        // Strict whole-utterance nav only — do not let Taglish name phrases
        // that contain "home"/"report"/"settings" mid-sentence navigate away.
        if (VoiceCommandParser.isStrictWholeUtteranceNavCommand(heard) ||
            VoiceCommandParser.isDictationEscapeCommand(heard)) {
          if (await handleGlobalVoiceCommand(
            context,
            heard,
            isFinalResult: result.finalResult,
          )) {
            await _stopPushToTalk();
            return;
          }
          if (result.finalResult &&
              VoiceCommandParser.parseReportCommand(heard) &&
              VoiceCommandParser.isStrictWholeUtteranceNavCommand(heard)) {
            await _finishLocalVoiceCommand(
              heard,
              'report',
              () => _startReportFlow(),
            );
            return;
          }
        }

        final parsedName = _extractSpokenName(heard);
        if (parsedName != null) {
          if (!mounted) return;
          setState(() {
            _nameController.text = parsedName;
            _defaultNameApplied = false;
            _nameController.selection = TextSelection.fromPosition(
              TextPosition(offset: _nameController.text.length),
            );
          });
        }

        if (!result.finalResult) return;

        if (parsedName != null) {
          await _finishLocalVoiceCommand(heard, 'set_name', () async {
            await _speakFeedback(
              AppStrings.get(
                'name_set_confirm_tts',
                params: {'name': parsedName},
              ),
              interrupt: true,
            );
          });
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
    if (lastHeard.isNotEmpty && _nameController.text.trim().isEmpty) {
      final parsedName = _extractSpokenName(lastHeard);
      if (parsedName != null && mounted) {
        setState(() {
          _nameController.text = parsedName;
          _defaultNameApplied = false;
        });
      }
    }
    return didStart;
  }

  String? _extractSpokenName(String heard) {
    final normalized = heard.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized == 'name') return 'Name';

    final parsed = VoiceCommandParser.extractNameFromCommand(heard);
    if (parsed != null) return parsed;

    final myNameMatch = RegExp(
      r'^my\s+name(?:\s+is)?\s+(.+)$',
    ).firstMatch(normalized);
    if (myNameMatch != null) {
      return _toTitleCaseName(myNameMatch.group(1) ?? '');
    }

    final nameIsMatch = RegExp(r'^name\s+is\s+(.+)$').firstMatch(normalized);
    if (nameIsMatch != null) {
      return _toTitleCaseName(nameIsMatch.group(1) ?? '');
    }

    final nameThenValueMatch = RegExp(r'^name\s+(.+)$').firstMatch(normalized);
    if (nameThenValueMatch != null) {
      return _toTitleCaseName(nameThenValueMatch.group(1) ?? '');
    }

    final taglishNameMatch = RegExp(
      r'^(?:ako si|si|pangalan ko(?:\s+ay)?|ang pangalan ko(?:\s+ay)?)\s+(.+)$',
    ).firstMatch(normalized);
    if (taglishNameMatch != null) {
      return _toTitleCaseName(taglishNameMatch.group(1) ?? '');
    }

    final fallbackMatch = RegExp(
      r'^(?:i am|im|call me|this is)\s+(.+)$',
    ).firstMatch(heard);
    if (fallbackMatch != null) {
      return _toTitleCaseName(fallbackMatch.group(1) ?? '');
    }

    final words = heard
        .split(' ')
        .where((w) => w.trim().isNotEmpty)
        .toList(growable: false);
    if (words.isEmpty || words.length > 4) return null;

    // Only reject when the entire utterance is a known command word.
    const blockedExact = {
      'continue',
      'next',
      'proceed',
      'save',
      'report',
      'help',
      'skip',
      'laktawan',
      'back',
      'home',
      'sige',
      'tuloy',
      'sunod',
      'settings',
      'camera',
      'savings',
    };
    if (words.length == 1 && blockedExact.contains(words.first)) return null;
    if (words.every(blockedExact.contains)) return null;

    return _toTitleCaseName(words.join(' '));
  }

  String? _toTitleCaseName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.length < 2) return null;

    final parts = cleaned.split(' ');
    final titled = parts
        .map(
          (part) => part.isEmpty
              ? part
              : '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}',
        )
        .join(' ');
    return titled;
  }

  Future<void> _startReportFlow() async {
    final opening = AppStrings.get(
      'opening_screen',
      params: {'screen': AppStrings.get('report_title')},
    );
    await _speakFeedback(opening, interrupt: true);
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const ReportScreen(sourceScreen: 'Onboarding'),
      ),
    );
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

  Future<void> _loadSavedName() async {
    try {
      final existingUser = await DatabaseHelper.instance.getFirstUser();
      if (!mounted || existingUser == null) return;
      setState(() {
        _nameController.text = existingUser.name;
      });
    } catch (_) {
      // Widget tests may run without sqflite initialization.
    }
  }

  Future<void> _skipWithDefaultName() async {
    final defaultName = AppStrings.get('default_user_name');
    if (!mounted) return;
    setState(() {
      _nameController.text = defaultName;
      _defaultNameApplied = true;
    });
    await _speakFeedback(
      AppStrings.get('default_name_applied'),
      interrupt: true,
    );
    await _continueToNext(nameOverride: defaultName);
  }

  Future<void> _continueToNext({String? nameOverride}) async {
    if (_isNavigating) return;

    final name = (nameOverride ?? _nameController.text).trim();
    if (name.isEmpty) {
      final message = AppStrings.get('empty_name_error');
      showSightedSnackBar(context, message);
      await _speakFeedback(message);
      return;
    }

    _isNavigating = true;
    FocusScope.of(context).unfocus();
    await _voice.stop();

    try {
      final db = DatabaseHelper.instance;
      final existingUser = await db.getFirstUser();
      if (existingUser == null) {
        await db.insertUser(UserProfile(name: name));
      } else {
        await db.updateUser(UserProfile(id: existingUser.id, name: name));
      }
    } catch (_) {
      // Continue even if local DB is unavailable.
    }

    if (!mounted) return;

    final existingVisionType = await DatabaseHelper.instance.getVisionType();
    final hasVisionType =
        existingVisionType != null && existingVisionType.isNotEmpty;
    if (!mounted) return;

    final dest = hasVisionType
        ? AppStrings.get('dest_home')
        : AppStrings.get('dest_vision');
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message:
          '${AppStrings.get('name_saved_continue', params: {'name': name})} ${AppStrings.get('opening_screen', params: {'screen': dest})}',
      leave: () {
        if (hasVisionType) {
          navigator.pushReplacement(
            MaterialPageRoute(builder: (_) => StartMenuScreen(initialName: name)),
          );
        } else {
          navigator.pushReplacement(
            MaterialPageRoute(builder: (_) => VisionTypeScreen(userName: name)),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;
    final continueLabel = AppStrings.get('continue');

    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Focus(
            focusNode: _headerFocusNode,
            child: AppScreenHeader(title: AppStrings.get('name_entry_title')),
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
                          padding: EdgeInsets.only(
                            bottom: keyboardInset > 0 ? 10 : 0,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                AppStrings.get('name_entry_subtitle'),
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 24),
                              AppCard(
                                child: Semantics(
                                  label: talkBackText(
                                    AppStrings.get('name_field_semantics'),
                                    hint: AppStrings.get('enter_your_name'),
                                  ),
                                  textField: true,
                                  excludeSemantics: true,
                                  child: TextField(
                                    controller: _nameController,
                                    autofocus: false,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    autofillHints: const [AutofillHints.name],
                                    textInputAction: TextInputAction.done,
                                    onChanged: (_) {
                                      if (_defaultNameApplied) {
                                        setState(
                                          () => _defaultNameApplied = false,
                                        );
                                      }
                                    },
                                    onSubmitted: (_) {
                                      if (!_isNavigating) {
                                        unawaited(_continueToNext());
                                      }
                                    },
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    cursorColor: AppColors.blue,
                                    decoration: InputDecoration(
                                      labelText: AppStrings.get(
                                        'enter_your_name',
                                      ),
                                      filled: true,
                                      fillColor: AppColors.inputFill,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 18,
                                          ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: BorderSide(
                                          color: AppColors.cardBorder,
                                          width: 1.5,
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: const BorderSide(
                                          color: AppColors.blue,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (_defaultNameApplied) ...[
                                const SizedBox(height: 12),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    AppStrings.get('default_name_applied'),
                                    style: const TextStyle(
                                      color: Color(0xFF78350F),
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Semantics(
                        button: true,
                        enabled: !_isNavigating,
                        excludeSemantics: true,
                        label: talkBackText(
                          continueLabel,
                          hint: AppStrings.get('continue_hint_semantics'),
                        ),
                        onTap: _isNavigating
                            ? null
                            : () => unawaited(_continueToNext()),
                        child: AppPrimaryButton(
                          label: continueLabel,
                          height: 56,
                          onPressed: _isNavigating
                              ? null
                              : () => unawaited(_continueToNext()),
                        ),
                      ),
                      Semantics(
                        button: true,
                        enabled: !_isNavigating,
                        excludeSemantics: true,
                        label: talkBackText(
                          AppStrings.get('name_entry_skip'),
                        ),
                        onTap: _isNavigating
                            ? null
                            : () => unawaited(_skipWithDefaultName()),
                        child: TextButton(
                          onPressed: _isNavigating
                              ? null
                              : () => unawaited(_skipWithDefaultName()),
                          child: Text(
                            AppStrings.get('name_entry_skip'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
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
