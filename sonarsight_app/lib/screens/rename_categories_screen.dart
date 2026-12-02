import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../database/database_helper.dart';
import '../services/accessible_announce.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/global_voice_router.dart';
import '../services/settings_voice_parser.dart';
import '../services/settings_voice_resolver.dart';
import '../services/voice_command_service.dart';
import '../services/voice_interaction_helper.dart';
import '../services/voice_screen_guide.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../widgets/app_chrome.dart';
import '../widgets/fit_or_scroll.dart';
import '../widgets/hold_to_speak_button.dart';
import '../widgets/responsive_content.dart';

class RenameCategoriesScreen extends StatefulWidget {
  const RenameCategoriesScreen({
    super.key,
    this.parentIsHome = false,
  });

  /// True when this screen was pushed from Home Menu, so Back names Home.
  final bool parentIsHome;

  @override
  State<RenameCategoriesScreen> createState() => _RenameCategoriesScreenState();
}

class _RenameCategoriesScreenState extends State<RenameCategoriesScreen> {
  bool _isLoading = true;
  bool _isSaving = false;
  bool _voiceCommandsEnabled = true;
  bool _isVoiceReady = false;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  bool _isTtsReady = false;
  bool _ttsEnabled = true;
  bool _showUnsavedDecision = false;
  Completer<String>? _unsavedDecisionCompleter;
  bool _showResetConfirmation = false;
  Completer<bool>? _resetConfirmationCompleter;

  final VoiceCommandService _voice = VoiceCommandService();
  final ScrollController _pageScrollController = ScrollController();
  final FocusNode _headerFocusNode = FocusNode();
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  int _speakRequestId = 0;
  String _lastSpokenForLog = '';
  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1200);

  Map<int, String> _categoryLabels = const {
    1: 'Food',
    2: 'Transportation',
    3: 'Bills',
    4: 'Health',
    5: 'General',
  };
  final Map<int, TextEditingController> _controllers = {
    for (final id in [1, 2, 3, 4, 5]) id: TextEditingController(),
  };
  final Map<int, FocusNode> _focusNodes = {
    for (final id in [1, 2, 3, 4, 5]) id: FocusNode(),
  };

  int? get _focusedCategoryId {
    for (final entry in _focusNodes.entries) {
      if (entry.value.hasFocus) return entry.key;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _syncControllersWithLabels();
    _loadCategoryLabels();
    unawaited(_initializeVoice());
    unawaited(_initializeTts());
    unawaited(_announceScreenEntry());
  }

  Future<void> _announceScreenEntry() async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    if (TtsOpeningGuard.shouldSkipScreenEntry()) return;
    TtsOpeningGuard.markNavigationSpoken();
    TtsOpeningGuard.protectSpeech();
    await _speakFeedback(
      AppStrings.get('open_rename'),
      interrupt: true,
    );
  }

  @override
  void dispose() {
    _pageScrollController.dispose();
    _headerFocusNode.dispose();
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _pageScrollController,
      headerFocus: _headerFocusNode,
      context: context,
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

  Future<void> _speakFeedback(String message, {bool interrupt = true}) async {
    final text = compactTtsMessage(message);
    final effectiveInterrupt =
        interrupt || TtsOpeningGuard.consumeUserInteractionInterrupt();
    if (text.isEmpty) return;
    _lastSpokenForLog = text;
    if (TtsOpeningGuard.shouldSuppress(
      text: text,
      interrupt: effectiveInterrupt,
    )) {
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
      if (!TtsService.instance.isReady) {
        await TtsService.instance.initialize();
      }
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
      if (!isScreenReaderEnabled() && !_ttsEnabled) return;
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
      // Keep flow stable when TTS is unavailable.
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
      final shouldOpenSettings = await showAppConfirmDialog(
        context: context,
        title: AppStrings.get('mic_required_title'),
        message: AppStrings.get('mic_required_msg'),
        cancelLabel: AppStrings.get('not_now_btn'),
        confirmLabel: AppStrings.get('open_settings_btn'),
        icon: Icons.mic_rounded,
        speak: (speech) => _speakFeedback(speech, interrupt: true),
      );
      if (shouldOpenSettings) {
        await openAppSettings();
      }
    }
  }

  void _syncControllersWithLabels() {
    for (final entry in _categoryLabels.entries) {
      final controller = _controllers[entry.key];
      if (controller == null) continue;
      if (controller.text != entry.value) {
        controller.text = entry.value;
      }
    }
  }

  Future<void> _loadCategoryLabels() async {
    try {
      final labels = await DatabaseHelper.instance.getCategoryLabels();
      if (!mounted) return;
      setState(() {
        if (labels.isNotEmpty) {
          _categoryLabels = labels;
        }
        _syncControllersWithLabels();
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _saveAllCategoryLabels() async {
    final nextLabels = <int, String>{};
    for (final entry in _controllers.entries) {
      final clean = entry.value.text.trim();
      if (clean.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppStrings.get(
                'category_empty_error',
                params: {'id': '${entry.key}'},
              ),
            ),
          ),
        );
        return;
      }
      nextLabels[entry.key] = clean;
    }

    if (_isSaving) return;

    setState(() {
      _isSaving = true;
    });

    try {
      for (final entry in nextLabels.entries) {
        await DatabaseHelper.instance.updateCategoryLabel(
          entry.key,
          entry.value,
        );
      }

      if (!mounted) return;
      setState(() {
        _categoryLabels = nextLabels;
        _syncControllersWithLabels();
      });

      final announcement = AppStrings.get('category_labels_saved');
      await _speakFeedback(announcement, interrupt: true);
    } catch (_) {
      if (!mounted) return;
      final failed = AppStrings.get('unable_update_categories');
      showSightedSnackBar(context, failed);
      await _speakFeedback(failed, interrupt: true);
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  bool _hasUnsavedChanges() {
    for (final entry in _controllers.entries) {
      final current = entry.value.text.trim();
      final saved = (_categoryLabels[entry.key] ?? '').trim();
      if (current.toLowerCase() != saved.toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  void _resolveUnsavedDecision(String decision) {
    final completer = _unsavedDecisionCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(decision);
    }
    unawaited(_voice.stop());
    if (mounted) {
      setState(() {
        _showUnsavedDecision = false;
      });
    }
  }

  void _resolveResetConfirmation(bool result) {
    final completer = _resetConfirmationCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(result);
    }
    if (mounted) {
      setState(() {
        _showResetConfirmation = false;
      });
    }
  }

  Future<String> _confirmDiscardOrSaveBackNavigation() async {
    if (_unsavedDecisionCompleter != null &&
        !_unsavedDecisionCompleter!.isCompleted) {
      return _unsavedDecisionCompleter!.future;
    }

    _unsavedDecisionCompleter = Completer<String>();
    if (mounted) {
      setState(() {
        _showUnsavedDecision = true;
      });
    }

    unawaited(
      _speakFeedback(
        confirmDialogSpeech(
          title: AppStrings.get('unsaved_changes_title'),
          message: AppStrings.get('unsaved_changes_body'),
          cancelLabel: AppStrings.get('discard_btn'),
          confirmLabel: AppStrings.get('save'),
        ),
        interrupt: true,
      ),
    );
    return _unsavedDecisionCompleter!.future;
  }

  bool _applyUnsavedDecisionHeard(String heard) {
    if (RegExp(
      r'\b(save|i-?save|itago|yes|yeah|confirm|oo|opo|sige)\b',
    ).hasMatch(heard)) {
      _resolveUnsavedDecision('save');
      return true;
    }
    if (RegExp(
      r'\b(discard|dont save|do not save|huwag i-?save|wag i-?save|'
      r'huwag i-?save|dontkeep|do not keep)\b',
    ).hasMatch(heard)) {
      _resolveUnsavedDecision('discard');
      return true;
    }
    if (RegExp(
      r'\b(cancel|kansela|stay|wag muna|hindi muna|huwag muna)\b',
    ).hasMatch(heard)) {
      _resolveUnsavedDecision('stay');
      return true;
    }
    return false;
  }

  Future<void> _handleBackNavigation() => _leaveScreen(toHome: false);

  Future<void> _leaveScreen({required bool toHome}) async {
    if (_hasUnsavedChanges()) {
      final decision = await _confirmDiscardOrSaveBackNavigation();
      if (decision == 'save') {
        await _saveAllCategoryLabels();
      } else if (decision != 'discard') {
        return;
      }
    }
    if (!mounted) return;
    if (toHome) {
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
      return;
    }
    final navigator = Navigator.of(context);
    final parent = widget.parentIsHome
        ? AppStrings.get('dest_home')
        : AppStrings.get('dest_settings');
    await leaveThenAnnounce(
      message: AppStrings.get('going_back_to', params: {'parent': parent}),
      leave: navigator.pop,
    );
  }

  Future<void> _startPushToTalk() async {
    _heardSpeechThisPress = false;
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
      listenOnce: _startVoiceCommand,
      isMounted: () => mounted,
    );
    if (!mounted) return;
    await _stopPushToTalk();
    if (!started) {
      await _speakFeedback(AppStrings.get('mic_start_failed'), interrupt: true);
    }
  }

  Future<void> _stopPushToTalk({bool withDelay = false}) async {
    if (!_voiceCommandsEnabled) return;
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
  }

  Future<bool> _dispatchSettingsIntent(SettingsVoiceIntent intent) async {
    switch (intent.action) {
      case SettingsVoiceAction.help:
        await _speakFeedback(VoiceScreenGuide.help('rename_categories'));
        return true;
      case SettingsVoiceAction.back:
      case SettingsVoiceAction.backToSettings:
        unawaited(_leaveScreen(toHome: false));
        return true;
      case SettingsVoiceAction.home:
        unawaited(_leaveScreen(toHome: true));
        return true;
      case SettingsVoiceAction.renameCategory:
        final parsed = parseRenameCategoryValue(intent.value);
        if (parsed == null) return false;
        setState(() {
          _controllers[parsed.id]?.text = parsed.label;
          _controllers[parsed.id]?.selection = TextSelection.fromPosition(
            TextPosition(offset: parsed.label.length),
          );
        });
        await _speakFeedback(
          AppStrings.get(
            'category_is',
            params: {'id': '${parsed.id}', 'label': parsed.label},
          ),
        );
        return true;
      case SettingsVoiceAction.saveCategories:
      case SettingsVoiceAction.saveName:
        await _saveAllCategoryLabels();
        return true;
      case SettingsVoiceAction.resetCategories:
        unawaited(_resetToDefaults());
        return true;
      case SettingsVoiceAction.readCategoryName:
        final id = int.tryParse(intent.value ?? '');
        if (id == null || id < 1 || id > 5) return false;
        final label = _categoryLabels[id] ?? AppStrings.get('category_general');
        await _speakFeedback(
          AppStrings.get('category_is', params: {'id': '$id', 'label': label}),
          interrupt: true,
        );
        return true;
      case SettingsVoiceAction.explainRenameWhat:
        await _speakFeedback(
          AppStrings.get('rename_what_can_change'),
          interrupt: true,
        );
        return true;
      case SettingsVoiceAction.countCategories:
        await _speakFeedback(
          AppStrings.get('rename_how_many'),
          interrupt: true,
        );
        return true;
      case SettingsVoiceAction.readCategoryOrdinal:
        final raw = intent.value ?? '';
        final parsed = parseRenameCategoryValue(raw);
        final id = parsed?.id ?? int.tryParse(raw.split(':').first) ?? 0;
        if (id < 1 || id > 5) return false;
        final label = _categoryLabels[id] ??
            ((parsed?.label.isNotEmpty ?? false)
                ? parsed!.label
                : AppStrings.get('category_general'));
        await _speakFeedback(
          AppStrings.get(
            'category_slot_is',
            params: {
              'label': label,
              'slot': SettingsVoiceParser.spokenOrdinalSlot(id),
            },
          ),
          interrupt: true,
        );
        return true;
      case SettingsVoiceAction.listCategories:
        await _speakFeedback(
          AppStrings.get(
            'categories_list',
            params: {'list': _spokenCategoryList()},
          ),
          interrupt: true,
        );
        return true;
      case SettingsVoiceAction.describeScreen:
        if (_showUnsavedDecision) {
          await _speakFeedback(
            AppStrings.get('unsaved_changes_body'),
            interrupt: true,
          );
          return true;
        }
        if (_showResetConfirmation) {
          await _speakFeedback(
            AppStrings.get('reset_confirm_suffix'),
            interrupt: true,
          );
          return true;
        }
        await _speakFeedback(
          AppStrings.get(
            'rename_screen_describe',
            params: {'list': _spokenCategoryList()},
          ),
          interrupt: true,
        );
        return true;
      case SettingsVoiceAction.openRenameCategories:
        await _speakFeedback(
          AppStrings.get(
            'rename_screen_describe',
            params: {'list': _spokenCategoryList()},
          ),
          interrupt: true,
        );
        return true;
      default:
        return false;
    }
  }

  String _spokenCategoryList() {
    final parts = _categoryLabels.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return parts.map((e) => '${e.key} ${e.value}').join(' ');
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
        if (heard.isNotEmpty) {
          _heardSpeechThisPress = true;
        }
        if (_isPushToTalkActive) return;

        if (_showUnsavedDecision) {
          if (!result.finalResult) return;
          if (heard.isEmpty) return;
          handled = true;
          unawaited(_stopPushToTalk());
          if (_applyUnsavedDecisionHeard(heard)) return;
          handled = false;
          await _speakFeedback(
            AppStrings.get('unsaved_changes_body'),
            interrupt: true,
          );
          return;
        }

        if (_showResetConfirmation) {
          if (!result.finalResult) return;
          if (heard.isEmpty) return;
          handled = true;
          if (VoiceCommandParser.isYesCommand(heard) ||
              RegExp(r'\breset\b').hasMatch(heard)) {
            unawaited(_stopPushToTalk());
            _resolveResetConfirmation(true);
          } else if (VoiceCommandParser.isNoCommand(heard)) {
            unawaited(_stopPushToTalk());
            _resolveResetConfirmation(false);
          } else {
            handled = false;
            await _speakFeedback(
              AppStrings.get('reset_confirm_suffix'),
              interrupt: true,
            );
          }
          return;
        }

        if (heard.isEmpty) {
          return;
        }

        final focusedId = _focusedCategoryId;
        if (focusedId != null) {
          if (!result.finalResult) return;
          handled = true;
          await _stopPushToTalk();
          if (!mounted) return;

          if (VoiceCommandParser.isHelpCommand(heard)) {
            await _speakFeedback(
              AppStrings.get('rename_help_tts'),
              interrupt: true,
            );
            return;
          }
          final commandIntent = SettingsVoiceParser.parse(
            heard,
            surface: SettingsVoiceSurface.renameCategories,
            categoryLabels: _categoryLabels,
          );
          if (commandIntent.isActionable) {
            final ok = await _dispatchSettingsIntent(commandIntent);
            if (!ok && mounted) {
              await _speakFeedback(AppStrings.get('command_not_recognized'));
            }
            return;
          }
          if (VoiceCommandParser.isDictationEscapeCommand(heard) ||
              VoiceCommandParser.isStrictWholeUtteranceNavCommand(heard)) {
            if (await handleGlobalVoiceCommand(
              context,
              heard,
              isFinalResult: true,
            )) {
              return;
            }
            if (VoiceCommandParser.isRestorePreviousStateCommand(heard)) {
              await _dispatchSettingsIntent(
                const SettingsVoiceIntent(SettingsVoiceAction.resetCategories),
              );
              return;
            }
            if (VoiceCommandParser.isGoBackCommand(heard)) {
              await _dispatchSettingsIntent(
                const SettingsVoiceIntent(SettingsVoiceAction.back),
              );
              return;
            }
          }
          if (VoiceCommandParser.isExplicitDictationCommitCommand(heard) ||
              RegExp(
                r'^(save|save categories|i-?save(\s+ang)?\s+(mga\s+)?kategorya)'
                r'(\s+na)?(\s+po)?$',
              ).hasMatch(heard)) {
            await _dispatchSettingsIntent(
              const SettingsVoiceIntent(SettingsVoiceAction.saveCategories),
            );
            return;
          }

          final label = _extractDictatedCategoryLabel(heard);
          if (label == null) {
            await _speakFeedback(AppStrings.get('command_not_recognized'));
            return;
          }
          setState(() {
            _controllers[focusedId]?.text = label;
            _controllers[focusedId]?.selection = TextSelection.fromPosition(
              TextPosition(offset: label.length),
            );
            _categoryLabels = {..._categoryLabels, focusedId: label};
          });
          await _speakFeedback(
            AppStrings.get(
              'category_is',
              params: {'id': '$focusedId', 'label': label},
            ),
            interrupt: true,
          );
          return;
        }

        if (!result.finalResult) return;

        handled = true;
        await _stopPushToTalk();
        if (!mounted) return;

        _lastSpokenForLog = '';
        if (VoiceScreenGuide.isImpossibleAsk(heard)) {
          await _speakFeedback(
            VoiceScreenGuide.cantDoHere('rename_categories'),
            interrupt: true,
          );
          VoiceCommandLog.summary(
            input: heard,
            routeType: 'LOCAL_REGEX',
            action: 'cant_do',
            response: _lastSpokenForLog,
          );
          return;
        }
        final local = SettingsVoiceParser.parse(
          heard,
          surface: SettingsVoiceSurface.renameCategories,
          categoryLabels: _categoryLabels,
        );
        if (local.isActionable) {
          final ok = await _dispatchSettingsIntent(local);
          if (!ok && mounted) {
            await _speakFeedback(AppStrings.get('command_not_recognized'));
          }
          VoiceCommandLog.summary(
            input: heard,
            routeType: 'LOCAL_REGEX',
            action: local.action.name,
            response: _lastSpokenForLog.isNotEmpty
                ? _lastSpokenForLog
                : '(no TTS reply)',
          );
          return;
        }

        if (await handleGlobalVoiceCommand(
          context,
          heard,
          isFinalResult: true,
        )) {
          return;
        }

        final resolved = await SettingsVoiceResolver.resolveDetailed(
          heard,
          surface: SettingsVoiceSurface.renameCategories,
          categoryLabels: _categoryLabels,
        );
        if (resolved.intent.isActionable) {
          await _dispatchSettingsIntent(resolved.intent);
        } else if (resolved.route != SettingsVoiceRoute.stale) {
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

  String? _extractDictatedCategoryLabel(String heard) {
    final cleaned = heard
        .replaceFirst(
          RegExp(
            r'^(?:change(?:\s+to)?|rename(?:\s+to)?|set(?:\s+to)?|'
            r'gawing|palitan(?:\s+sa)?|to)\s+',
          ),
          '',
        )
        .trim();
    if (cleaned.isEmpty) return null;
    if (VoiceCommandParser.isStrictWholeUtteranceNavCommand(cleaned) ||
        VoiceCommandParser.isExplicitDictationCommitCommand(cleaned) ||
        VoiceCommandParser.isHelpCommand(cleaned)) {
      return null;
    }
    final words = cleaned.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty || words.length > 4) return null;
    return words
        .map(
          (part) => part.isEmpty
              ? part
              : '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}',
        )
        .join(' ');
  }

  Future<void> _resetToDefaults() async {
    if (!mounted) return;
    _resetConfirmationCompleter = Completer<bool>();
    setState(() => _showResetConfirmation = true);
    unawaited(
      _speakFeedback(
        confirmDialogSpeech(
          title: AppStrings.get('reset_changes'),
          message: AppStrings.get('reset_confirm_suffix'),
          cancelLabel: AppStrings.get('cancel'),
          confirmLabel: AppStrings.get('reset_changes'),
        ),
        interrupt: true,
      ),
    );

    final shouldReset = await _resetConfirmationCompleter!.future;

    if (shouldReset != true) {
      await _speakFeedback(
        AppStrings.get('reset_categories_cancelled'),
        interrupt: true,
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      await DatabaseHelper.instance.resetCategoryLabelsToDefault();
      final labels = await DatabaseHelper.instance.getCategoryLabels();

      if (!mounted) return;
      setState(() {
        _categoryLabels = labels;
        _syncControllersWithLabels();
      });

      await _speakFeedback(
        AppStrings.get('category_labels_reset'),
        interrupt: true,
      );
    } catch (_) {
      if (!mounted) return;
      await _speakFeedback(
        AppStrings.get('unable_reset_categories'),
        interrupt: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const items = [1, 2, 3, 4, 5];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_handleBackNavigation());
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: SafeArea(
          top: false,
          child: Stack(
            children: [
              ExcludeSemantics(
                excluding: _showUnsavedDecision || _showResetConfirmation,
                child: ExcludeFocus(
                  excluding: _showUnsavedDecision || _showResetConfirmation,
                  child: Column(
                    children: [
                      Focus(
                        focusNode: _headerFocusNode,
                        child: AppScreenHeader(
                        title: AppStrings.get('rename_categories_title'),
                        excludeTitleSemantics: true,
                        onBack: () => unawaited(_handleBackNavigation()),
                      ),
                      ),
                      Expanded(
                        child: _isLoading
                            ? const Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                ),
                              )
                            : FitOrScroll(
                                controller: _pageScrollController,
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  8,
                                ),
                                child: ResponsiveContent(
                                  minHorizontalPadding: 0,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (final id in items)
                                        _InlineCategoryEditorCard(
                                          id: id,
                                          controller: _controllers[id]!,
                                          focusNode: _focusNodes[id]!,
                                          isDefault: id == 5,
                                          voiceListening: _isPushToTalkActive,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              button: true,
                              enabled: !_isSaving,
                              excludeSemantics: true,
                              label: talkBackText(
                                AppStrings.get('rename_save_all'),
                              ),
                              onTap: _isSaving
                                  ? null
                                  : () => unawaited(_saveAllCategoryLabels()),
                              child: AppPrimaryButton(
                                label: AppStrings.get('rename_save_all'),
                                icon: Icons.save_rounded,
                                height: 48,
                                onPressed: _isSaving
                                    ? null
                                    : _saveAllCategoryLabels,
                              ),
                            ),
                            Semantics(
                              button: true,
                              enabled: !_isSaving,
                              excludeSemantics: true,
                              label: talkBackText(
                                AppStrings.get('reset_changes'),
                              ),
                              onTap: _isSaving
                                  ? null
                                  : () => unawaited(_resetToDefaults()),
                              child: TextButton(
                                onPressed:
                                    _isSaving ? null : _resetToDefaults,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.navy,
                                  minimumSize: const Size.fromHeight(40),
                                ),
                                child: Text(
                                  AppStrings.get('reset_changes'),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: AppBottomChrome.reserved(
                          includeMic: _voiceCommandsEnabled,
                          context: context,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_showUnsavedDecision)
                _micSafeOverlay(
                  child: AppConfirmDialog(
                    title: AppStrings.get('unsaved_changes_title'),
                    message: AppStrings.get('unsaved_changes_body'),
                    cancelLabel: AppStrings.get('discard_btn'),
                    confirmLabel: AppStrings.get('save'),
                    icon: Icons.save_outlined,
                    announceAsLiveRegion: true,
                    onCancel: () => _resolveUnsavedDecision('discard'),
                    onConfirm: () => _resolveUnsavedDecision('save'),
                  ),
                ),
              if (_showResetConfirmation)
                _micSafeOverlay(
                  child: AppConfirmDialog(
                    title: AppStrings.get('reset_changes'),
                    message: AppStrings.get('reset_confirm_suffix'),
                    cancelLabel: AppStrings.get('cancel'),
                    confirmLabel: AppStrings.get('reset_changes'),
                    tone: AppConfirmTone.danger,
                    icon: Icons.restart_alt_rounded,
                    announceAsLiveRegion: true,
                    onCancel: () => _resolveResetConfirmation(false),
                    onConfirm: () => _resolveResetConfirmation(true),
                  ),
                ),
              Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AppBottomChrome(
                    onBack: () => unawaited(_handleBackNavigation()),
                    onHome: () => unawaited(_leaveScreen(toHome: true)),
                    onBackToTop: () => unawaited(_scrollToTop()),
                    mic: _voiceCommandsEnabled
                        ? HoldToSpeakButton(
                            isActive: _isPushToTalkActive,
                            isEnabled: _voiceCommandsEnabled,
                            onLongPressStart: (_) =>
                                unawaited(_startPushToTalk()),
                            onLongPressEnd: (_) => unawaited(
                              _stopPushToTalk(
                                withDelay: !_showUnsavedDecision &&
                                    !_showResetConfirmation,
                              ),
                            ),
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
                  child: FocusScope(autofocus: false, child: child),
                ),
              ),
            ),
          ),
          SizedBox(height: bottomReserve),
        ],
      ),
    );
  }
}

class _InlineCategoryEditorCard extends StatelessWidget {
  final int id;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool isDefault;
  final bool voiceListening;

  const _InlineCategoryEditorCard({
    required this.id,
    required this.controller,
    required this.focusNode,
    this.isDefault = false,
    this.voiceListening = false,
  });

  @override
  Widget build(BuildContext context) {
    final current = controller.text.trim().isEmpty
        ? AppStrings.get('empty_value')
        : controller.text.trim();
    final label = AppStrings.get('category_row_label', params: {'id': '$id'});

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        textField: true,
        excludeSemantics: true,
        label: talkBackText(
          isDefault
              ? '$label. ${AppStrings.get('rename_default_badge')}'
              : label,
          hint: AppStrings.get('enter_category_name'),
        ),
        value: a11yText(current),
        child: AppCard(
          radius: 16,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.navy,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$id',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  readOnly: voiceListening,
                  textInputAction: TextInputAction.next,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                  cursorColor: AppColors.blue,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: label,
                    hintText: AppStrings.get('enter_category_name'),
                    suffixText: isDefault
                        ? AppStrings.get('rename_default_badge')
                        : null,
                    suffixStyle: TextStyle(
                      color: AppColors.onSurfaceBrand,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
