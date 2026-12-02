import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:permission_handler/permission_handler.dart';

import '../database/database_helper.dart';
import '../services/accessible_announce.dart';
import '../services/global_voice_router.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/voice_command_parser.dart';
import '../services/voice_command_service.dart';
import '../services/voice_interaction_helper.dart';
import '../services/voice_screen_guide.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../widgets/app_chrome.dart';
import '../widgets/hold_to_speak_button.dart';

class ManualEntryResult {
  final double amount;
  final int categoryId;
  final DateTime when;
  final String type;
  final String? note;

  const ManualEntryResult({
    required this.amount,
    required this.categoryId,
    required this.when,
    required this.type,
    this.note,
  });
}

/// Full-screen manual income/expense form that stays on one screen.
///
/// The keypad stays visible with TalkBack. Swipe order is close, title,
/// header save (shortcut), then the form, then the large Save at the bottom.
class ManualEntryScreen extends StatefulWidget {
  final bool initiallyDeposit;
  final Map<int, String> categoryLabels;
  final double? initialAmount;
  final int? initialCategoryId;

  const ManualEntryScreen({
    super.key,
    required this.initiallyDeposit,
    required this.categoryLabels,
    this.initialAmount,
    this.initialCategoryId,
  });

  @override
  State<ManualEntryScreen> createState() => _ManualEntryScreenState();
}

class _ManualEntryScreenState extends State<ManualEntryScreen> {
  static const Color _income = Color(0xFF047857);
  static const Color _incomeSoft = Color(0xFFD1FAE5);
  static const Color _expense = Color(0xFFB91C1C);
  static const Color _expenseSoft = Color(0xFFFECACA);

  late bool _isDeposit;
  int _categoryId = 5;
  DateTime _when = DateTime.now();
  String _amountText = '0';
  bool _amountTouched = false;

  final VoiceCommandService _voice = VoiceCommandService();
  bool _voiceCommandsEnabled = true;
  bool _isVoiceReady = false;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  bool _isTtsReady = false;
  bool _ttsEnabled = true;
  bool _isSubmitting = false;
  int _speakRequestId = 0;
  final FocusNode _headerFocusNode = FocusNode(debugLabel: 'manualEntryHeader');
  final ScrollController _pageScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _isDeposit = widget.initiallyDeposit;
    final seededAmount = widget.initialAmount;
    if (seededAmount != null && seededAmount > 0) {
      _amountText = seededAmount == seededAmount.roundToDouble()
          ? seededAmount.toStringAsFixed(0)
          : seededAmount.toStringAsFixed(2);
      _amountTouched = true;
    }
    final seededCategory = widget.initialCategoryId;
    if (seededCategory != null) {
      _categoryId = seededCategory;
    }
    unawaited(_initializeTts());
    unawaited(_initializeVoice());
    unawaited(_announceScreenEntry());
  }

  @override
  void dispose() {
    _pageScroll.dispose();
    _headerFocusNode.dispose();
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    super.dispose();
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

  Future<void> _announceScreenEntry() async {
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;
    final seededAmount = widget.initialAmount;
    final opening = seededAmount != null && seededAmount > 0
        ? AppStrings.get(
            'manual_entry_amount_set',
            params: {
              'amount': seededAmount.toStringAsFixed(0),
              'label': _resolvedLabel(_categoryId),
            },
          )
        : (!widget.initiallyDeposit
            ? AppStrings.get('manual_entry_opened_expense')
            : AppStrings.get('manual_entry_opened_add'));
    await _speakFeedback(opening, interrupt: true);
  }

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _pageScroll,
      headerFocus: _headerFocusNode,
      context: context,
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
      if (mounted) setState(() {});
      return;
    }
    _isVoiceReady = await _voice.initialize();
    if (mounted) setState(() {});
  }

  ThemeData get _lightTheme {
    return ThemeData(
      brightness: Brightness.light,
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.blue,
        brightness: Brightness.light,
      ),
      scaffoldBackgroundColor: AppColors.pageBackground,
    );
  }

  String _resolvedLabel(int id) {
    return widget.categoryLabels[id] ??
        (id == 5
            ? AppStrings.get('category_general')
            : AppStrings.get('category_fallback', params: {'id': '$id'}));
  }

  String _formatWhen(DateTime date) {
    return formatWhenDateTime(date);
  }

  void _pressKey(String key) {
    var current = _amountText == '0' ? '' : _amountText;
    if (key == '.') {
      if (current.contains('.')) return;
      current = current.isEmpty ? '0.' : '$current.';
    } else {
      if (current.contains('.')) {
        final decimals = current.split('.')[1];
        if (decimals.length >= 2) return;
      }
      final digits = current.replaceAll('.', '');
      if (digits.length >= 7) return;
      current = '$current$key';
    }
    setState(() {
      _amountText = current.isEmpty ? '0' : current;
      _amountTouched = true;
    });
  }

  void _backspace() {
    if (_amountText.isEmpty || _amountText == '0') return;
    final next = _amountText.substring(0, _amountText.length - 1);
    setState(() {
      _amountText = next.isEmpty ? '0' : next;
      _amountTouched = true;
    });
  }

  Future<void> _pickDateTime() async {
    final title = AppStrings.get('picker_when_title');
    unawaited(
      _speakFeedback(
        AppStrings.get('picker_opened', params: {'title': title}),
        interrupt: true,
      ),
    );
    final picked = await showAccessibleDateTimePicker(
      context: context,
      initialDateTime: _when,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null || !mounted) return;
    setState(() => _when = picked);
    await _speakFeedback(
      AppStrings.get(
        'manual_entry_date_semantics',
        params: {'when': _formatWhen(_when)},
      ),
      interrupt: true,
    );
  }

  Future<void> _pickCategory() async {
    final closeLabel = AppStrings.get('report_close_button_semantics');
    final title = AppStrings.get('manual_entry_pick_category');
    final labels = <String>[
      for (var id = 1; id <= 5; id++) _resolvedLabel(id),
    ];
    final choices = joinSpokenList(labels);
    final openCue = AppStrings.get('picker_opened', params: {'title': title});
    final speech = choices.isEmpty
        ? openCue
        : '$openCue ${AppStrings.get('picker_choices', params: {'list': choices})}';
    unawaited(_speakFeedback(speech, interrupt: true));
    final selected = await showAppModalSheet<int>(
      context: context,
      semanticLabel: title,
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            controller: PrimaryScrollController.maybeOf(sheetContext),
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSheetTitleBar(
                  title: title,
                  onClose: () => Navigator.of(sheetContext).pop(),
                  closeLabel: closeLabel,
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    children: [
                      for (var id = 1; id <= 5; id++)
                        _buildCategoryOption(sheetContext, id),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    setState(() => _categoryId = selected);
    await _speakFeedback(
      AppStrings.get(
        'manual_entry_category_set',
        params: {'id': '$selected', 'label': _resolvedLabel(selected)},
      ),
      interrupt: true,
    );
  }

  Widget _buildCategoryOption(BuildContext sheetContext, int id) {
    final selected = _categoryId == id;
    final label = _resolvedLabel(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        excludeSemantics: true,
        label: talkBackItemPosition(label: label, index: id, count: 5),
        onTap: () => Navigator.of(sheetContext).pop(id),
        child: Material(
          color: selected ? AppColors.iconTile : AppColors.inputFill,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => Navigator.of(sheetContext).pop(id),
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? AppColors.navy : AppColors.hairline,
                  width: 2,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_rounded, color: AppColors.onSurfaceBrand),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _cancel() {
    unawaited(
      leaveThenAnnounce(
        message: AppStrings.get('manual_entry_canceled'),
        beforeLeave: TtsOpeningGuard.markNavigationSpoken,
        leave: () {
          if (mounted) Navigator.of(context).pop();
        },
      ),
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

  Future<void> _submit() async {
    if (_isSubmitting) return;
    final parsed = double.tryParse(_amountText);
    if (parsed == null || parsed <= 0) {
      final message = AppStrings.get('manual_entry_invalid_amount');
      showSightedSnackBar(
        context,
        message,
        behavior: SnackBarBehavior.floating,
      );
      await _speakFeedback(message, interrupt: true);
      return;
    }
    if (!_isDeposit) {
      setState(() => _isSubmitting = true);
      try {
        final balance = await DatabaseHelper.instance.getCurrentBalance();
        if (!mounted) return;
        if (parsed > balance) {
          final message = AppStrings.get(
            'cannot_withdraw_insufficient',
            params: {
              'amount': parsed.toStringAsFixed(0),
              'balance': balance.toStringAsFixed(0),
            },
          );
          showSightedSnackBar(
            context,
            message,
            behavior: SnackBarBehavior.floating,
          );
          TtsOpeningGuard.noteUserInteraction();
          await _speakFeedback(message, interrupt: true);
          return;
        }
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
    }

    TtsOpeningGuard.noteUserInteraction();
    TtsOpeningGuard.protectSpeech();
    if (!mounted) return;
    Navigator.of(context).pop(
      ManualEntryResult(
        amount: parsed,
        categoryId: _categoryId,
        when: _when,
        type: _isDeposit ? 'deposit' : 'withdraw',
        note: 'manual',
      ),
    );
  }

  Future<void> _speakFeedback(String message, {bool interrupt = true}) async {
    final text = compactTtsMessage(message);
    if (text.isEmpty) return;
    if (!isScreenReaderEnabled() && (!_isTtsReady || !_ttsEnabled)) return;
    final requestId = ++_speakRequestId;
    try {
      if (!mounted || requestId != _speakRequestId) return;
      await speakAccessible(text, context: context, interrupt: interrupt);
    } catch (_) {}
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

  Future<void> _stopPushToTalk({bool skipNoSpeechFeedback = false}) async {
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
      skipNoSpeechFeedback: skipNoSpeechFeedback,
      onResetHeardSpeech: () => _heardSpeechThisPress = false,
    );
  }

  Future<void> _handleMicrophonePermissionExplain(
    PermissionStatus status,
  ) async {
    if (!mounted) return;
    final isBlocked =
        status == PermissionStatus.permanentlyDenied ||
        status == PermissionStatus.restricted;
    if (isBlocked) {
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
      return;
    }
    await _speakFeedback(AppStrings.get('mic_required_msg'), interrupt: true);
  }

  Future<bool> _startVoiceListening() async {
    var handled = false;
    var accumulated = '';

    Future<void> dispatch(String utterance) async {
      if (handled) return;
      final words = utterance.trim();
      if (words.isEmpty) return;
      handled = true;
      unawaited(_stopPushToTalk(skipNoSpeechFeedback: true));
      await _processVoiceCommand(words);
    }

    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: const Duration(seconds: 5),
      onResult: (result) async {
        if (handled) return;
        final raw = result.recognizedWords.trim();
        final stitched = _voice.lastRecognizedWords;
        final heard = VoiceCommandParser.normalize(
          stitched.isNotEmpty ? stitched : raw,
        );
        if (raw.isNotEmpty || stitched.isNotEmpty) {
          _heardSpeechThisPress = true;
          accumulated = heard.isNotEmpty ? heard : raw;
        }
        if (_isPushToTalkActive) return;
        if (result.finalResult && accumulated.trim().isNotEmpty) {
          await dispatch(accumulated);
        }
      },
    );

    if (!handled && _voice.lastRecognizedWords.trim().isNotEmpty) {
      await dispatch(_voice.lastRecognizedWords);
    } else if (!handled && accumulated.trim().isNotEmpty) {
      await dispatch(accumulated);
    }
    return didStart;
  }

  Future<void> _processVoiceCommand(String rawUtterance) async {
    VoiceCommandLog.heard(rawUtterance, isFinal: true);
    final heard = VoiceCommandParser.normalize(rawUtterance);
    if (heard.isEmpty) {
      await _speakFeedback(AppStrings.get('command_not_recognized'));
      return;
    }

    if (VoiceCommandParser.isHelpCommand(heard) ||
        VoiceScreenGuide.isOrientationAsk(heard)) {
      await _speakFeedback(AppStrings.get('manual_entry_help_tts'));
      return;
    }

    if (VoiceCommandParser.isHomeCommand(heard)) {
      if (!mounted) return;
      await handleGlobalNavDestination(context, 'home');
      return;
    }

    if (RegExp(
      r'\b(cancel|kansela|kanselahin|close|isara|bumalik|back|exit)\b',
    ).hasMatch(heard)) {
      _cancel();
      return;
    }

    if (VoiceCommandParser.isExplicitDictationCommitCommand(heard) ||
        VoiceCommandParser.isSubmitCommand(heard) ||
        RegExp(
          r'\b(save|i-?save|confirm|i-?confirm|tapos)\b',
        ).hasMatch(heard)) {
      _submit();
      return;
    }

    final mutation = SavingsVoiceCommandParser.parseWalletMutation(
      heard,
      labels: widget.categoryLabels,
    );
    if (mutation != null) {
      setState(() {
        _amountText = _formatAmountInput(mutation.amount);
        _amountTouched = true;
        _isDeposit = mutation.type != 'withdraw';
        if (mutation.categoryId != null) _categoryId = mutation.categoryId!;
      });
      if (mutation.categoryId != null) {
        await _speakFeedback(
          AppStrings.get(
            'manual_entry_added',
            params: {
              'amount': _formatAmountInput(mutation.amount),
              'label': _resolvedLabel(_categoryId),
            },
          ),
        );
        _submit();
        return;
      }
      await _speakFeedback(
        AppStrings.get(
          'manual_entry_amount_set',
          params: {
            'amount': _amountText,
            'label': _resolvedLabel(_categoryId),
          },
        ),
      );
      return;
    }

    final amount = _parseSpokenAmount(heard);
    final namedCategory = VoiceCommandParser.parseCategoryChoiceWithLabels(
          heard,
          widget.categoryLabels,
        ) ??
        SavingsVoiceCommandParser.detectCategoryId(heard);
    final wantsIncome = RegExp(
      r'\b(kita|income|deposit|magdagdag|dagdag(?:an)?(?:\s+ng)?\s+pera|dagdag)\b',
    ).hasMatch(heard);
    final wantsExpense = RegExp(
      r'\b(gastos|expense|withdraw|gasta|magtala(?:\s+ng)?\s+gastos|'
      r'bawasan|bawas(?:an)?|magbawas|subtract|deduct)\b',
    ).hasMatch(heard);

    if (amount != null &&
        (namedCategory != null || wantsIncome || wantsExpense)) {
      setState(() {
        _amountText = _formatAmountInput(amount);
        _amountTouched = true;
        if (namedCategory != null) _categoryId = namedCategory;
        if (wantsExpense && !wantsIncome) {
          _isDeposit = false;
        } else if (wantsIncome) {
          _isDeposit = true;
        }
      });
      if (namedCategory != null) {
        await _speakFeedback(
          AppStrings.get(
            'manual_entry_added',
            params: {
              'amount': _formatAmountInput(amount),
              'label': _resolvedLabel(_categoryId),
            },
          ),
        );
        _submit();
        return;
      }
      await _speakFeedback(
        AppStrings.get(
          'manual_entry_amount_set',
          params: {
            'amount': _amountText,
            'label': _resolvedLabel(_categoryId),
          },
        ),
      );
      return;
    }

    if (wantsIncome) {
      setState(() => _isDeposit = true);
      await _speakFeedback(
        AppStrings.get(
          'manual_entry_type_set',
          params: {'type': AppStrings.get('manual_entry_income')},
        ),
      );
      return;
    }

    if (wantsExpense) {
      setState(() => _isDeposit = false);
      await _speakFeedback(
        AppStrings.get(
          'manual_entry_type_set',
          params: {'type': AppStrings.get('manual_entry_expense')},
        ),
      );
      return;
    }

    final mentionsCategory = RegExp(
      r'\b(category|kategorya|kategoriya)\b',
    ).hasMatch(heard);
    if (namedCategory != null &&
        (mentionsCategory ||
            widget.categoryLabels.values.any(
              (label) => heard.contains(VoiceCommandParser.normalize(label)),
            ))) {
      setState(() => _categoryId = namedCategory);
      await _speakFeedback(
        AppStrings.get(
          'manual_entry_category_set',
          params: {
            'id': '$namedCategory',
            'label': _resolvedLabel(namedCategory),
          },
        ),
      );
      return;
    }

    if (amount != null) {
      setState(() {
        _amountText = _formatAmountInput(amount);
        _amountTouched = true;
      });
      await _speakFeedback(
        AppStrings.get(
          'manual_entry_amount_set',
          params: {
            'amount': _amountText,
            'label': _resolvedLabel(_categoryId),
          },
        ),
      );
      return;
    }

    if (namedCategory != null) {
      setState(() => _categoryId = namedCategory);
      await _speakFeedback(
        AppStrings.get(
          'manual_entry_category_set',
          params: {
            'id': '$namedCategory',
            'label': _resolvedLabel(namedCategory),
          },
        ),
      );
      return;
    }

    await _speakFeedback(AppStrings.get('command_not_recognized'));
  }

  double? _parseSpokenAmount(String heard) {
    final parsed = SavingsVoiceCommandParser.parseMoneyAmount(heard);
    if (parsed == null || parsed <= 0) return null;
    return parsed;
  }

  String _formatAmountInput(double amount) {
    if (amount == amount.roundToDouble()) {
      return amount.toStringAsFixed(0);
    }
    return amount.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final accent = _isDeposit ? _income : _expense;
    final categoryLabel = _resolvedLabel(_categoryId);
    final whenLabel = _formatWhen(_when);

    return Theme(
      data: _lightTheme,
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: Scaffold(
          backgroundColor: AppColors.pageBackground,
          body: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: _buildTypeSelector(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildCategoryField(categoryLabel)),
                      const SizedBox(width: 10),
                      Expanded(child: _buildDateField(whenLabel)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: _buildAmountDisplay(accent),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: _buildKeypad(),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: AppBottomChrome(
            onBack: _cancel,
            onHome: () => unawaited(_leaveToHome()),
            onBackToTop: () => unawaited(_scrollToTop()),
            mic: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  sortKey: const OrdinalSortKey(9),
                  button: true,
                  excludeSemantics: true,
                  label: a11yText(AppStrings.get('manual_entry_confirm')),
                  onTap: _submit,
                  child: Material(
                    color: AppColors.navy,
                    child: InkWell(
                      onTap: _submit,
                      child: SizedBox(
                        height: 56,
                        width: double.infinity,
                        child: Center(
                          child: Text(
                            AppStrings.get('manual_entry_confirm'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                HoldToSpeakButton(
                  isActive: _isPushToTalkActive,
                  isEnabled: true,
                  width: double.infinity,
                  onLongPressStart: (_) => unawaited(_startPushToTalk()),
                  onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
                  onLongPressCancel: () => unawaited(_stopPushToTalk()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Focus(
        focusNode: _headerFocusNode,
        child: Container(
        padding: EdgeInsets.fromLTRB(
          4,
          MediaQuery.viewPaddingOf(context).top + 4,
          4,
          10,
        ),
        decoration: AppColors.headerDecoration,
        child: Row(
          children: [
            Semantics(
              sortKey: const OrdinalSortKey(1),
              button: true,
              excludeSemantics: true,
              label: a11yText(AppStrings.get('close')),
              onTap: _cancel,
              child: IconButton(
                onPressed: _cancel,
                iconSize: 28,
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ),
            Expanded(
              child: Semantics(
                sortKey: const OrdinalSortKey(2),
                header: true,
                excludeSemantics: true,
                label: a11yText(AppStrings.get('manual_entry_title')),
                child: Text(
                  AppStrings.get('manual_entry_title'),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                  ),
                ),
              ),
            ),
            ExcludeSemantics(
              child: IconButton(
                onPressed: _submit,
                iconSize: 28,
                icon: const Icon(Icons.check_rounded, color: Colors.white),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _buildTypeSelector() {
    return Row(
      children: [
        Expanded(
          child: _TypeChip(
            sortKey: const OrdinalSortKey(4),
            label: AppStrings.get('manual_entry_income'),
            semanticsLabel: AppStrings.get('manual_entry_income_semantics'),
            selected: _isDeposit,
            color: _income,
            softColor: _incomeSoft,
            onTap: () {
              setState(() => _isDeposit = true);
              unawaited(
                _speakFeedback(
                  AppStrings.get(
                    'manual_entry_type_set',
                    params: {'type': AppStrings.get('manual_entry_income')},
                  ),
                  interrupt: true,
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _TypeChip(
            sortKey: const OrdinalSortKey(4.1),
            label: AppStrings.get('manual_entry_expense'),
            semanticsLabel: AppStrings.get('manual_entry_expense_semantics'),
            selected: !_isDeposit,
            color: _expense,
            softColor: _expenseSoft,
            onTap: () {
              setState(() => _isDeposit = false);
              unawaited(
                _speakFeedback(
                  AppStrings.get(
                    'manual_entry_type_set',
                    params: {'type': AppStrings.get('manual_entry_expense')},
                  ),
                  interrupt: true,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryField(String label) {
    return Semantics(
      sortKey: const OrdinalSortKey(5),
      button: true,
      excludeSemantics: true,
      label: a11yText(
        '${AppStrings.get('manual_entry_pick_category')}. '
        '${AppStrings.get('manual_entry_category_value', params: {'label': label})}',
      ),
      onTap: () {
        unawaited(TtsService.instance.stop());
        unawaited(_pickCategory());
      },
      child: Material(
        color: AppColors.cardFill,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: () {
            unawaited(TtsService.instance.stop());
            unawaited(_pickCategory());
          },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.cardBorder, width: 1.6),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.get('category_label'),
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.expand_more_rounded,
                  color: AppColors.onSurfaceBrand,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAmountDisplay(Color accent) {
    final spoken = AppStrings.get(
      'amount_pesos_plain',
      params: {'amount': _amountText},
    );
    return Semantics(
      sortKey: const OrdinalSortKey(6),
      liveRegion: _amountTouched,
      readOnly: true,
      excludeSemantics: true,
      label: a11yText(
        '${AppStrings.get('manual_entry_amount_label')}. $spoken',
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: _isDeposit
                ? const [Color(0xFF047857), Color(0xFF059669)]
                : const [Color(0xFFB91C1C), Color(0xFFDC2626)],
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.28),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Align(
          alignment: Alignment.centerRight,
          child: Text(
            '\u20b1 $_amountText',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.w900,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeypad() {
    const keys = [
      ['7', '8', '9'],
      ['4', '5', '6'],
      ['1', '2', '3'],
      ['.', '0', 'back'],
    ];
    var index = 0;
    return Column(
      children: [
        for (var r = 0; r < keys.length; r++) ...[
          if (r > 0) const SizedBox(height: 6),
          Expanded(
            child: Row(
              children: [
                for (var c = 0; c < keys[r].length; c++) ...[
                  if (c > 0) const SizedBox(width: 6),
                  Expanded(child: _buildKey(keys[r][c], 7 + (index++) * 0.01)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildKey(String key, double sortOrder) {
    final isBack = key == 'back';
    final isDecimal = key == '.';
    final label = isBack
        ? AppStrings.get('manual_entry_backspace')
        : isDecimal
        ? AppStrings.get('manual_entry_decimal')
        : key;
    return Semantics(
      sortKey: OrdinalSortKey(sortOrder),
      button: true,
      excludeSemantics: true,
      label: a11yText(label),
      onTap: isBack ? _backspace : () => _pressKey(key),
      child: Material(
        color: isBack ? AppColors.blue : AppColors.cardFill,
        borderRadius: BorderRadius.circular(14),
        elevation: isBack ? 0 : 1,
        shadowColor: AppColors.shadowStrong,
        child: InkWell(
          onTap: isBack ? _backspace : () => _pressKey(key),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isBack ? AppColors.blue : AppColors.cardBorder,
                width: 1.6,
              ),
            ),
            child: isBack
                ? const Icon(
                    Icons.backspace_outlined,
                    color: Colors.white,
                    size: 24,
                  )
                : Text(
                    key,
                    style: TextStyle(
                      color: AppColors.onSurfaceBrand,
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildDateField(String whenLabel) {
    return Semantics(
      sortKey: const OrdinalSortKey(5.5),
      button: true,
      excludeSemantics: true,
      label: a11yText(
        '${AppStrings.get('manual_entry_pick_time')}. '
        '${AppStrings.get('manual_entry_date_semantics', params: {'when': whenLabel})}',
      ),
      onTap: () {
        unawaited(TtsService.instance.stop());
        unawaited(_pickDateTime());
      },
      child: Material(
        color: AppColors.cardFill,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: () {
            unawaited(TtsService.instance.stop());
            unawaited(_pickDateTime());
          },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.cardBorder, width: 1.6),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppStrings.get('manual_entry_when_label'),
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        whenLabel,
                        maxLines: 2,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.event_available_rounded,
                  color: AppColors.onSurfaceBrand,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TypeChip extends StatelessWidget {
  final OrdinalSortKey sortKey;
  final String label;
  final String semanticsLabel;
  final bool selected;
  final Color color;
  final Color softColor;
  final VoidCallback onTap;

  const _TypeChip({
    required this.sortKey,
    required this.label,
    required this.semanticsLabel,
    required this.selected,
    required this.color,
    required this.softColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      sortKey: sortKey,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      excludeSemantics: true,
      label: a11yText(semanticsLabel),
      onTap: onTap,
      child: Material(
        color: selected ? color : softColor,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color, width: 2),
            ),
            child: Center(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.clip,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? Colors.white : color,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  height: 1.1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
