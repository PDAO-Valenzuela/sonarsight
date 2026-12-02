import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../database/database_helper.dart';
import '../models/user_profile.dart';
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
import '../utils/app_ui_prefs.dart';
import '../widgets/app_chrome.dart';
import '../widgets/fit_or_scroll.dart';
import '../widgets/hold_to_speak_button.dart';
import '../widgets/responsive_content.dart';
import 'accessibility_screen.dart';
import 'rename_categories_screen.dart';

class SettingsScreen extends StatefulWidget {
  final void Function(String name)? onNameSaved;

  const SettingsScreen({super.key, this.onNameSaved});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final VoiceCommandService _voice = VoiceCommandService();
  final TextEditingController _nameController = TextEditingController();
  final FocusNode _nameFocusNode = FocusNode();
  final FocusNode _headerFocusNode = FocusNode();
  final ScrollController _pageScrollController = ScrollController();

  bool _isLoading = true;
  bool _isSavingName = false;
  bool _isClearingHistory = false;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  bool _ttsEnabled = true;
  bool _voiceCommandsEnabled = true;
  bool _showClearConfirmation = false;
  Completer<bool>? _clearHistoryCompleter;
  String? _pendingToggleConfirm; // 'voice_off' | 'tts_off'
  bool _isTtsReady = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    await _loadInitialData();
    await _initializeTts();
    if (!mounted) return;
    if (TtsOpeningGuard.shouldSkipScreenEntry()) return;
    TtsOpeningGuard.markNavigationSpoken();
    TtsOpeningGuard.protectSpeech();
    await _speakFeedback(
      AppStrings.get('open_settings'),
      interrupt: true,
    );
  }

  Future<void> _loadInitialData() async {
    try {
      final user = await DatabaseHelper.instance.getFirstUser();
      final ttsEnabled = await DatabaseHelper.instance.getTtsEnabled();
      final voiceEnabled = await DatabaseHelper.instance
          .getVoiceCommandsEnabled();
      if (!mounted) return;
      setState(() {
        _nameController.text = user?.name ?? '';
        _ttsEnabled = ttsEnabled;
        _voiceCommandsEnabled = voiceEnabled;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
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

  /// Last TTS line spoken for this turn — used by end-of-mic debug summary.
  String _lastSpokenForLog = '';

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
    if (!isScreenReaderEnabled() && (!_isTtsReady || !_ttsEnabled)) {
      return;
    }
    try {
      if (effectiveInterrupt) {
        TtsOpeningGuard.clear();
      }
      TtsOpeningGuard.beginIfOpening(text);
      await speakAccessible(
        text,
        context: context,
        interrupt: effectiveInterrupt,
      );
    } catch (_) {
      TtsOpeningGuard.clear();
    }
  }

  Future<void> _saveUserName() async {
    final newName = _nameController.text.trim();
    if (newName.isEmpty) {
      await _speakFeedback(AppStrings.get('empty_name_error'), interrupt: true);
      return;
    }

    if (mounted) setState(() => _isSavingName = true);
    try {
      final db = DatabaseHelper.instance;
      final existing = await db.getFirstUser();
      if (existing == null) {
        await db.insertUser(UserProfile(name: newName));
      } else {
        await db.updateUser(UserProfile(id: existing.id, name: newName));
      }
      widget.onNameSaved?.call(newName);
      if (mounted) setState(() {});
      await _speakFeedback(
        AppStrings.get('name_updated', params: {'newName': newName}),
        interrupt: true,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.get('name_update_failed'))),
      );
    } finally {
      if (mounted) setState(() => _isSavingName = false);
    }
  }

  Future<void> _toggleAutoFlash(bool enabled) async {
    await DatabaseHelper.instance.setAutoFlashEnabled(enabled);
    await _speakFeedback(
      enabled
          ? AppStrings.get('auto_flash_on')
          : AppStrings.get('auto_flash_off'),
      interrupt: true,
    );
  }

  void _resolveClearConfirmation(bool confirmed) {
    final completer = _clearHistoryCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(confirmed);
    }
    if (mounted) {
      setState(() => _showClearConfirmation = false);
    }
    _clearHistoryCompleter = null;
  }

  Future<void> _clearHistoryWithConfirmation() async {
    if (_isClearingHistory) return;
    if (_clearHistoryCompleter != null &&
        !_clearHistoryCompleter!.isCompleted) {
      return;
    }

    if (!mounted) return;
    _clearHistoryCompleter = Completer<bool>();
    setState(() => _showClearConfirmation = true);

    final title = '${AppStrings.get('clear_history_btn')}?';
    final message = AppStrings.get('clear_history_warning');
    final cancelLabel = AppStrings.get('no_btn');
    final confirmLabel = AppStrings.get('yes_clear');

    final speech = StringBuffer(
      confirmDialogSpeech(
        title: title,
        message: message,
        cancelLabel: cancelLabel,
        confirmLabel: confirmLabel,
      ),
    );
    // Voice hint is spoken only when voice commands are on — not shown on the card.
    if (_voiceCommandsEnabled) {
      speech.write(' ${AppStrings.get('say_yes_no_clear')}');
    }
    unawaited(_speakFeedback(speech.toString(), interrupt: true));

    final ok = await _clearHistoryCompleter!.future;

    if (!ok) {
      await _speakFeedback(
        AppStrings.get('clear_history_cancel'),
        interrupt: true,
      );
      return;
    }

    await _speakFeedback(
      AppStrings.get('clearing_history_tts'),
      interrupt: true,
    );
    if (mounted) setState(() => _isClearingHistory = true);
    try {
      await DatabaseHelper.instance.clearAllTransactions();
      final success = AppStrings.get('clear_history_success');
      await _speakFeedback(success);
      if (!mounted) return;
      showSightedSnackBar(context, success);
    } finally {
      if (mounted) setState(() => _isClearingHistory = false);
    }
  }

  Future<void> _openAccessibility() async {
    if (!mounted) return;
    // Destination speaks its own short open cue.
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const AccessibilityScreen()));
    await _loadInitialData();
    await _initializeTts();
  }

  Future<void> _openRenameCategories() async {
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const RenameCategoriesScreen()));
  }

  Future<void> _setAppLanguage(String langCode) async {
    TtsOpeningGuard.clear();
    await TtsService.instance.setAppLanguage(langCode);
    _ttsEnabled = TtsService.instance.isEnabled;
    _isTtsReady = TtsService.instance.isReady;
    if (mounted) setState(() {});
    final message = langCode == 'en'
        ? AppStrings.get('language_set_english')
        : AppStrings.get('language_set_tagalog');
    final text = compactTtsMessage(message);
    _lastSpokenForLog = text;
    // Speak directly so a stale `_isTtsReady` flag cannot swallow the
    // language-change confirmation after the engine is reconfigured.
    try {
      await speakAccessible(text, context: context, interrupt: true);
    } catch (_) {}
  }

  Future<void> _startPushToTalk() async {
    final mic = await Permission.microphone.status;
    if (!mic.isGranted) {
      await _speakFeedback(AppStrings.get('mic_required_msg'), interrupt: true);
      return;
    }
    _heardSpeechThisPress = false;
    final started = await VoiceInteractionHelper.runPushToTalkSession(
      voiceCommandsEnabled: true,
      isPushToTalkActive: () => _isPushToTalkActive,
      setPushToTalkActive: (active) {
        if (mounted) setState(() => _isPushToTalkActive = active);
      },
      voice: _voice,
      stopTts: TtsService.instance.stop,
      ensureVoiceReady: () async {
        await _voice.initialize();
        return true;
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

  Future<void> _setVoiceCommandsEnabled(bool enabled) async {
    await DatabaseHelper.instance.setVoiceCommandsEnabled(enabled);
    if (mounted) setState(() => _voiceCommandsEnabled = enabled);
    await _speakFeedback(
      enabled
          ? AppStrings.get('voice_commands_on')
          : AppStrings.get('voice_commands_off_tts'),
      interrupt: true,
    );
  }

  Future<void> _setTtsEnabled(bool enabled) async {
    await DatabaseHelper.instance.setTtsEnabled(enabled);
    if (mounted) setState(() => _ttsEnabled = enabled);
    await TtsService.instance.reloadSettings();
    if (mounted) {
      _ttsEnabled = TtsService.instance.isEnabled;
      _isTtsReady = TtsService.instance.isReady;
    }
    if (enabled) {
      await _speakFeedback(AppStrings.get('tts_on'), interrupt: true);
    } else {
      await _speakFeedback(AppStrings.get('tts_off'), interrupt: true);
      await TtsService.instance.stop();
    }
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
        await _setVoiceCommandsEnabled(false);
      } else if (pending == 'tts_off') {
        await _setTtsEnabled(false);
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

  Future<void> _adjustSpeechRate(double delta) async {
    final current = await DatabaseHelper.instance.getTtsRate();
    final next = (current + delta).clamp(
      TtsService.minSpeechRate,
      TtsService.maxSpeechRate,
    );
    await DatabaseHelper.instance.setTtsRate(next);
    await TtsService.instance.setSpeechRate(next);
    await _speakFeedback(
      AppStrings.get(
        'speech_rate_set',
        params: {'rate': (next * 100).round().toString()},
      ),
      interrupt: true,
    );
  }

  Future<void> _applySpeechRatePercent(String? raw) async {
    final n = int.tryParse((raw ?? '').trim());
    if (n == null) {
      await _speakFeedback(AppStrings.get('command_not_recognized'));
      return;
    }
    final next = TtsService.clampSpeechRate(n / 100.0);
    await DatabaseHelper.instance.setTtsRate(next);
    await TtsService.instance.setSpeechRate(next);
    await _speakFeedback(
      AppStrings.get(
        'speech_rate_set',
        params: {'rate': (next * 100).round().toString()},
      ),
      interrupt: true,
    );
  }

  Future<void> _resetSpeechDefaults() async {
    await DatabaseHelper.instance.setTtsRate(TtsService.defaultSpeechRate);
    await DatabaseHelper.instance.setTtsVolume(TtsService.defaultVolume);
    await TtsService.instance.setSpeechRate(TtsService.defaultSpeechRate);
    await TtsService.instance.setVolume(TtsService.defaultVolume);
    await _speakFeedback(AppStrings.get('speech_reset_ok'), interrupt: true);
  }

  Future<void> _adjustTtsVolume(double delta) async {
    final current = await DatabaseHelper.instance.getTtsVolume();
    final next = (current + delta).clamp(0.0, 1.0);
    await DatabaseHelper.instance.setTtsVolume(next);
    await TtsService.instance.setVolume(next);
    await _speakFeedback(
      AppStrings.get(
        'speech_volume_set',
        params: {'rate': (next * 100).round().toString()},
      ),
      interrupt: true,
    );
  }

  Future<void> _setTtsVolumePercent(int percent) async {
    final next = (percent / 100.0).clamp(0.0, 1.0);
    await DatabaseHelper.instance.setTtsVolume(next);
    await TtsService.instance.setVolume(next);
    await _speakFeedback(
      AppStrings.get(
        'speech_volume_set',
        params: {'rate': (next * 100).round().toString()},
      ),
      interrupt: true,
    );
  }

  Future<bool> _dispatchSettingsIntent(SettingsVoiceIntent intent) async {
    switch (intent.action) {
      case SettingsVoiceAction.help:
        await _speakFeedback(
          VoiceScreenGuide.help('settings'),
          interrupt: true,
        );
        return true;
      case SettingsVoiceAction.home:
        await _leaveToHome();
        return true;
      case SettingsVoiceAction.back:
        await _goBack();
        return true;
      case SettingsVoiceAction.changeName:
        final newName = intent.value?.trim();
        if (newName == null || newName.isEmpty) return false;
        _nameController.text = newName;
        await _saveUserName();
        return true;
      case SettingsVoiceAction.readCurrentName:
        await _announceCurrentName();
        return true;
      case SettingsVoiceAction.readCategoryName:
        await _announceCategoryName(intent.value);
        return true;
      case SettingsVoiceAction.listCategories:
        await _announceAllCategories();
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
        await _announceCategoryOrdinal(intent.value);
        return true;
      case SettingsVoiceAction.renameCategory:
        return await _applyCategoryRename(intent.value);
      case SettingsVoiceAction.saveName:
        await _saveUserName();
        return true;
      case SettingsVoiceAction.openRenameCategories:
        unawaited(_openRenameCategories());
        return true;
      case SettingsVoiceAction.openAccessibility:
        unawaited(_openAccessibility());
        return true;
      case SettingsVoiceAction.clearHistory:
        await _clearHistoryWithConfirmation();
        return true;
      case SettingsVoiceAction.languageTagalog:
        await _setAppLanguage('tl');
        return true;
      case SettingsVoiceAction.languageEnglish:
        await _setAppLanguage('en');
        return true;
      case SettingsVoiceAction.autoFlashOn:
        await _toggleAutoFlash(true);
        return true;
      case SettingsVoiceAction.autoFlashOff:
        await _toggleAutoFlash(false);
        return true;
      case SettingsVoiceAction.voiceOn:
        await _setVoiceCommandsEnabled(true);
        return true;
      case SettingsVoiceAction.voiceOff:
        await _requestToggleConfirm('voice_off');
        return true;
      case SettingsVoiceAction.ttsOn:
        await _setTtsEnabled(true);
        return true;
      case SettingsVoiceAction.ttsOff:
        await _requestToggleConfirm('tts_off');
        return true;
      case SettingsVoiceAction.doubleTapOn:
      case SettingsVoiceAction.doubleTapOff:
        await _speakFeedback(AppStrings.get('hold_to_speak_follows_voice'));
        return true;
      case SettingsVoiceAction.speechFaster:
        await _adjustSpeechRate(0.05);
        return true;
      case SettingsVoiceAction.speechSlower:
        await _adjustSpeechRate(-0.05);
        return true;
      case SettingsVoiceAction.speechRate:
        await _applySpeechRatePercent(intent.value);
        return true;
      case SettingsVoiceAction.resetSpeech:
        await _resetSpeechDefaults();
        return true;
      case SettingsVoiceAction.volumeUp:
        await _adjustTtsVolume(0.1);
        return true;
      case SettingsVoiceAction.volumeDown:
        await _adjustTtsVolume(-0.1);
        return true;
      case SettingsVoiceAction.volume:
        final n = int.tryParse((intent.value ?? '').trim());
        if (n == null) {
          await _speakFeedback(AppStrings.get('command_not_recognized'));
          return true;
        }
        await _setTtsVolumePercent(n);
        return true;
      case SettingsVoiceAction.darkModeOn:
        AppColors.setDarkMode(true);
        await DatabaseHelper.instance.setDarkModeEnabled(true);
        await _speakFeedback(AppStrings.get('dark_mode_on'), interrupt: true);
        return true;
      case SettingsVoiceAction.darkModeOff:
        AppColors.setDarkMode(false);
        await DatabaseHelper.instance.setDarkModeEnabled(false);
        await _speakFeedback(AppStrings.get('dark_mode_off'), interrupt: true);
        return true;
      case SettingsVoiceAction.quickNavOn:
        AppUiPrefs.setQuickNavAlways(true);
        await DatabaseHelper.instance.setQuickNavAlways(true);
        await _speakFeedback(AppStrings.get('quick_nav_on'), interrupt: true);
        return true;
      case SettingsVoiceAction.quickNavOff:
        AppUiPrefs.setQuickNavAlways(false);
        await DatabaseHelper.instance.setQuickNavAlways(false);
        await _speakFeedback(AppStrings.get('quick_nav_off'), interrupt: true);
        return true;
      case SettingsVoiceAction.autoScanOn:
        AppUiPrefs.setAutoScan(true);
        await DatabaseHelper.instance.setAutoScanEnabled(true);
        await _speakFeedback(AppStrings.get('auto_scan_on'), interrupt: true);
        return true;
      case SettingsVoiceAction.autoScanOff:
        AppUiPrefs.setAutoScan(false);
        await DatabaseHelper.instance.setAutoScanEnabled(false);
        await _speakFeedback(AppStrings.get('auto_scan_off'), interrupt: true);
        return true;
      case SettingsVoiceAction.describeScreen:
        await _speakFeedback(
          AppStrings.get('settings_screen_describe'),
          interrupt: true,
        );
        return true;
      case SettingsVoiceAction.backToSettings:
      case SettingsVoiceAction.saveCategories:
      case SettingsVoiceAction.resetCategories:
      case SettingsVoiceAction.unknown:
        return false;
    }
  }

  Future<void> _announceCurrentName() async {
    final user = await DatabaseHelper.instance.getFirstUser();
    final name = (user?.name ?? '').trim();
    if (name.isEmpty) {
      await _speakFeedback(AppStrings.get('no_saved_name'), interrupt: true);
      return;
    }
    await _speakFeedback(
      AppStrings.get('current_name_is', params: {'name': name}),
      interrupt: true,
    );
  }

  Future<void> _announceCategoryName(String? rawId) async {
    final id = int.tryParse(rawId ?? '');
    if (id == null || id < 1 || id > 5) return;
    final label = await DatabaseHelper.instance.getCategoryLabelById(id);
    await _speakFeedback(
      AppStrings.get('category_is', params: {'id': '$id', 'label': label}),
      interrupt: true,
    );
  }

  Future<void> _announceCategoryOrdinal(String? raw) async {
    final parsed = parseRenameCategoryValue(raw);
    final id = parsed?.id ?? int.tryParse((raw ?? '').split(':').first) ?? 0;
    if (id < 1 || id > 5) return;
    final label = await DatabaseHelper.instance.getCategoryLabelById(id);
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
  }

  Future<void> _announceAllCategories() async {
    final labels = await DatabaseHelper.instance.getCategoryLabels();
    if (labels.isEmpty) {
      await _speakFeedback(
        AppStrings.get('no_saved_categories'),
        interrupt: true,
      );
      return;
    }
    final parts = <String>[];
    for (final entry
        in labels.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) {
      parts.add('${entry.key}: ${entry.value}');
    }
    await _speakFeedback(
      AppStrings.get('categories_list', params: {'list': parts.join('. ')}),
      interrupt: true,
    );
  }

  Future<bool> _applyCategoryRename(String? raw) async {
    final parsed = parseRenameCategoryValue(raw);
    if (parsed == null) return false;
    await DatabaseHelper.instance.updateCategoryLabel(parsed.id, parsed.label);
    await _speakFeedback(
      AppStrings.get(
        'category_updated',
        params: {'id': '${parsed.id}', 'label': parsed.label},
      ),
      interrupt: true,
    );
    return true;
  }

  Future<bool> _startVoiceCommand() async {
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

        if (_showClearConfirmation) {
          if (heard.isEmpty) return;
          final yes = VoiceCommandParser.isOverlayConfirmYes(heard) ||
              VoiceCommandParser.isYesCommand(heard);
          final no = VoiceCommandParser.isOverlayConfirmNo(heard) ||
              VoiceCommandParser.isNoCommand(heard);
          if (!yes && !no && (_isPushToTalkActive || !result.finalResult)) {
            return;
          }
          if (!result.finalResult) return;
          handled = true;
          if (yes) {
            unawaited(_stopPushToTalk());
            _resolveClearConfirmation(true);
          } else if (no) {
            unawaited(_stopPushToTalk());
            _resolveClearConfirmation(false);
          } else {
            handled = false;
            await _speakFeedback(
              AppStrings.get('say_yes_no_clear'),
              interrupt: true,
            );
          }
          return;
        }

        if (_pendingToggleConfirm != null) {
          if (heard.isEmpty) return;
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

        if (heard.isEmpty) {
          return;
        }

        if (_nameFocusNode.hasFocus) {
          if (!result.finalResult) return;
          handled = true;
          await _stopPushToTalk();
          if (!mounted) return;

          if (VoiceCommandParser.isHelpCommand(heard) ||
              VoiceScreenGuide.isOrientationAsk(heard)) {
            await _speakFeedback(
              VoiceScreenGuide.help('settings'),
              interrupt: true,
            );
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
          }
          if (VoiceCommandParser.isExplicitDictationCommitCommand(heard) ||
              RegExp(
                r'^(save|save name|itago(\s+ang)?\s+pangalan)(\s+na)?(\s+po)?$',
              ).hasMatch(heard)) {
            await _saveUserName();
            return;
          }

          final spokenName = _extractDictatedName(heard);
          if (spokenName == null) {
            await _speakFeedback(AppStrings.get('command_not_recognized'));
            return;
          }
          setState(() {
            _nameController.text = spokenName;
            _nameController.selection = TextSelection.fromPosition(
              TextPosition(offset: spokenName.length),
            );
          });
          await _speakFeedback(
            AppStrings.get(
              'name_set_confirm_tts',
              params: {'name': spokenName},
            ),
            interrupt: true,
          );
          return;
        }

        if (!mounted) return;
        if (!result.finalResult) return;

        handled = true;
        await _stopPushToTalk();
        if (!mounted) return;

        final categoryLabels = await DatabaseHelper.instance
            .getCategoryLabels();
        if (!mounted) return;

        _lastSpokenForLog = '';
        final local = SettingsVoiceParser.parse(
          heard,
          surface: SettingsVoiceSurface.main,
          categoryLabels: categoryLabels,
        );
        if (local.isActionable) {
          await _dispatchSettingsIntent(local);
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
          surface: SettingsVoiceSurface.main,
          categoryLabels: categoryLabels,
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

  String? _extractDictatedName(String heard) {
    final fromCommand = VoiceCommandParser.extractNameFromCommand(heard);
    if (fromCommand != null) return fromCommand;

    final cleaned = heard
        .replaceFirst(
          RegExp(
            r'^(?:my name is|name is|pangalan ko ay|ang pangalan ko ay|'
            r'ako si|si|call me|i am|im)\s+',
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

  bool _isStoppingPushToTalk = false;

  Future<void> _stopPushToTalk({bool withDelay = false}) async {
    if (_isStoppingPushToTalk) return;
    _isStoppingPushToTalk = true;
    try {
      final wasActive = _isPushToTalkActive;
      if (withDelay) {
        await Future<void>.delayed(const Duration(milliseconds: 800));
      }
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
    } finally {
      _isStoppingPushToTalk = false;
    }
  }

  Future<void> _goBack() async {
    if (!mounted) return;
    if (_showClearConfirmation) {
      _resolveClearConfirmation(false);
      return;
    }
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
      leave: () {
        if (navigator.canPop()) {
          navigator.pop();
        } else {
          navigator.popUntil((route) => route.isFirst);
        }
      },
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

  @override
  void dispose() {
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    _nameController.dispose();
    _nameFocusNode.dispose();
    _headerFocusNode.dispose();
    _pageScrollController.dispose();
    super.dispose();
  }

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _pageScrollController,
      headerFocus: _headerFocusNode,
      context: context,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_goBack());
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Stack(
            children: [
              ExcludeSemantics(
                excluding: _showClearConfirmation || _pendingToggleConfirm != null,
                child: ExcludeFocus(
                  excluding: _showClearConfirmation || _pendingToggleConfirm != null,
                  child: Column(
                    children: [
                      Focus(
                        focusNode: _headerFocusNode,
                        child: AppScreenHeader(
                          title: AppStrings.get('settings'),
                          excludeTitleSemantics: true,
                          onBack: () => unawaited(_goBack()),
                        ),
                      ),
                      Expanded(
                        child: _isLoading
                            ? Center(
                                child: CircularProgressIndicator(
                                  semanticsLabel: AppStrings.get(
                                    'loading_settings',
                                  ),
                                ),
                              )
                            : FitOrScroll(
                                controller: _pageScrollController,
                                padding: EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  16,
                                  24 + bottomInset,
                                ),
                                child: ResponsiveContent(
                                  minHorizontalPadding: 0,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _SettingsSection(
                                        title: AppStrings.get(
                                          'settings_section_account',
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Semantics(
                                              textField: true,
                                              excludeSemantics: true,
                                              label: talkBackText(
                                                AppStrings.get(
                                                  'settings_name_label',
                                                ),
                                                hint: AppStrings.get(
                                                  'settings_name_hint',
                                                ),
                                              ),
                                              value: a11yText(
                                                _nameController.text
                                                        .trim()
                                                        .isEmpty
                                                    ? AppStrings.get(
                                                        'empty_value',
                                                      )
                                                    : _nameController.text
                                                          .trim(),
                                              ),
                                              child: TextField(
                                                controller: _nameController,
                                                focusNode: _nameFocusNode,
                                                textCapitalization:
                                                    TextCapitalization.words,
                                                style: TextStyle(
                                                  color: AppColors.textPrimary,
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                                cursorColor:
                                                    AppColors.textPrimary,
                                                decoration: InputDecoration(
                                                  labelText: AppStrings.get(
                                                    'settings_name_label',
                                                  ),
                                                  hintText: AppStrings.get(
                                                    'settings_name_hint',
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            Semantics(
                                              button: true,
                                              enabled: !_isSavingName,
                                              excludeSemantics: true,
                                              label: AppStrings.get(
                                                'settings_save_name',
                                              ),
                                              onTap: _isSavingName
                                                  ? null
                                                  : () => unawaited(
                                                      _saveUserName(),
                                                    ),
                                              child: AppPrimaryButton(
                                                label: AppStrings.get(
                                                  'settings_save_name',
                                                ),
                                                height: 56,
                                                onPressed: _isSavingName
                                                    ? null
                                                    : _saveUserName,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                      _SettingsSection(
                                        title: AppStrings.get(
                                          'settings_section_tools',
                                        ),
                                        child: Column(
                                          children: [
                                            _SettingsActionCard(
                                              title: AppStrings.get(
                                                'settings_rename_categories',
                                              ),
                                              subtitle: AppStrings.get(
                                                'settings_categories_sub',
                                              ),
                                              icon: Icons.category_rounded,
                                              onTap: _openRenameCategories,
                                            ),
                                            const SizedBox(height: 10),
                                            _SettingsActionCard(
                                              title: AppStrings.get(
                                                'settings_accessibility',
                                              ),
                                              subtitle: AppStrings.get(
                                                'settings_voice_sub',
                                              ),
                                              icon: Icons
                                                  .accessibility_new_rounded,
                                              onTap: _openAccessibility,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                      _SettingsSection(
                                        title: AppStrings.get(
                                          'settings_section_language',
                                        ),
                                        child: Column(
                                          children: [
                                            AppLanguageChoiceTile(
                                              label: AppStrings.get(
                                                'lang_tagalog',
                                              ),
                                              selected:
                                                  AppStrings.activeLanguage !=
                                                  'en',
                                              onTap: () => unawaited(
                                                _setAppLanguage('tl'),
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            AppLanguageChoiceTile(
                                              label: AppStrings.get(
                                                'lang_english',
                                              ),
                                              selected:
                                                  AppStrings.activeLanguage ==
                                                  'en',
                                              onTap: () => unawaited(
                                                _setAppLanguage('en'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                      _SettingsSection(
                                        title: AppStrings.get(
                                          'settings_section_danger',
                                        ),
                                        child: Semantics(
                                          button: true,
                                          enabled: !_isClearingHistory,
                                          excludeSemantics: true,
                                          label: AppStrings.get(
                                            'clear_history_btn',
                                          ),
                                          onTap: _isClearingHistory
                                              ? null
                                              : () => unawaited(
                                                  _clearHistoryWithConfirmation(),
                                                ),
                                          child: SizedBox(
                                            height: 56,
                                            child: ElevatedButton(
                                              onPressed: _isClearingHistory
                                                  ? null
                                                  : _clearHistoryWithConfirmation,
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor:
                                                    AppColors.danger,
                                                foregroundColor: Colors.white,
                                                minimumSize: const Size(56, 56),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                ),
                                                textStyle: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              child: Text(
                                                _isClearingHistory
                                                    ? AppStrings.get(
                                                        'clearing_status',
                                                      )
                                                    : AppStrings.get(
                                                        'clear_history_btn',
                                                      ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable:
                            DatabaseHelper.voiceCommandsEnabledNotifier,
                        builder: (context, voiceOn, _) => SizedBox(
                          height: AppBottomChrome.reserved(
                            includeMic: voiceOn,
                            context: context,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_showClearConfirmation)
                Positioned.fill(
                  child: Column(
                    children: [
                      Expanded(
                        child: ColoredBox(
                          color: AppColors.barrier,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                              child: FocusScope(
                                autofocus: true,
                                child: AppConfirmDialog(
                                  title:
                                      '${AppStrings.get('clear_history_btn')}?',
                                  message:
                                      AppStrings.get('clear_history_warning'),
                                  cancelLabel: AppStrings.get('no_btn'),
                                  confirmLabel: AppStrings.get('yes_clear'),
                                  tone: AppConfirmTone.danger,
                                  icon: Icons.delete_forever_rounded,
                                  announceAsLiveRegion: true,
                                  onCancel: () =>
                                      _resolveClearConfirmation(false),
                                  onConfirm: () =>
                                      _resolveClearConfirmation(true),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable:
                            DatabaseHelper.voiceCommandsEnabledNotifier,
                        builder: (context, voiceOn, _) => SizedBox(
                          height: AppBottomChrome.reserved(
                            includeMic: voiceOn,
                            context: context,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_pendingToggleConfirm != null)
                Positioned.fill(
                  child: Column(
                    children: [
                      Expanded(
                        child: ColoredBox(
                          color: AppColors.barrier,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                              child: FocusScope(
                                autofocus: true,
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
                                  onCancel: () => unawaited(
                                    _resolvePendingToggleConfirm('hindi'),
                                  ),
                                  onConfirm: () => unawaited(
                                    _resolvePendingToggleConfirm('oo'),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable:
                            DatabaseHelper.voiceCommandsEnabledNotifier,
                        builder: (context, voiceOn, _) => SizedBox(
                          height: AppBottomChrome.reserved(
                            includeMic: voiceOn,
                            context: context,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              // Slim nav + Hold to Speak pinned to bottom (mic stays primary).
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AppBottomChrome(
                  onBack: () => unawaited(_goBack()),
                  onHome: () => unawaited(_leaveToHome()),
                  onBackToTop: () => unawaited(_scrollToTop()),
                  mic: _voiceCommandsEnabled
                      ? HoldToSpeakButton(
                    isActive: _isPushToTalkActive,
                    isEnabled: _voiceCommandsEnabled,
                    disabledLabel: AppStrings.get('talk_off'),
                    disabledHint: AppStrings.get('talk_off_hint'),
                    onLongPressStart: (_) => unawaited(_startPushToTalk()),
                    onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
                    onLongPressCancel: () => unawaited(_stopPushToTalk()),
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

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.child});

  final String title;
  final Widget child;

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
        child,
      ],
    );
  }
}

class _SettingsActionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  const _SettingsActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: talkBackText(title, hint: subtitle),
      onTap: onTap,
      child: AppActionRow(
        title: title,
        subtitle: subtitle,
        icon: icon,
        onTap: onTap,
      ),
    );
  }
}
