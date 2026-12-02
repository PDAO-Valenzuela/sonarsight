import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../database/database_helper.dart';
import '../models/savings_goal.dart';
import '../services/accessible_announce.dart';
import '../services/global_voice_router.dart';
import '../services/goal_celebration_service.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/voice_command_parser.dart';
import '../services/voice_command_service.dart';
import '../services/voice_interaction_helper.dart';
import '../services/voice_screen_guide.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../widgets/app_chrome.dart';
import '../widgets/fit_or_scroll.dart';
import '../widgets/hold_to_speak_button.dart';
import '../widgets/responsive_content.dart';

/// One active goal at a time. Progress follows wallet (or category) balance.
class SavingsGoalScreen extends StatefulWidget {
  const SavingsGoalScreen({super.key});

  @override
  State<SavingsGoalScreen> createState() => _SavingsGoalScreenState();
}

class _SavingsGoalScreenState extends State<SavingsGoalScreen> {
  final FocusNode _headerFocusNode = FocusNode();
  final ScrollController _pageScrollController = ScrollController();
  final VoiceCommandService _voice = VoiceCommandService();
  final TextEditingController _amountController = TextEditingController();
  final FocusNode _amountFocus = FocusNode();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _changed = false;
  bool _voiceCommandsEnabled = true;
  bool _isVoiceReady = false;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  bool _ttsEnabled = true;
  bool _isTtsReady = false;
  GoalRepeatPeriod _repeatPeriod = GoalRepeatPeriod.once;
  SavingsGoal? _currentGoal;
  double _trackedBalance = 0;
  int? _selectedCategoryId;
  Map<int, String> _categoryLabels = const {};
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    await _initializeTts();
    await _reload();
    await _initializeVoice();
    if (!mounted) return;
    if (TtsOpeningGuard.shouldSkipScreenEntry()) return;
    TtsOpeningGuard.markNavigationSpoken();
    TtsOpeningGuard.protectSpeech();
    await _speakFeedback(AppStrings.get('wallet_goal_open'), interrupt: true);
    await _announceCurrent(interrupt: false);
    await _consumeCelebrationIfAny();
  }

  Future<void> _reload() async {
    final labels = await DatabaseHelper.instance.getCategoryLabels();
    await DatabaseHelper.instance.evaluateAndNotifyGoalProgress();
    final current = await DatabaseHelper.instance.getCurrentGoal();
    final progress = current == null
        ? 0.0
        : await DatabaseHelper.instance.progressBalanceForGoal(current);
    if (!mounted) return;
    setState(() {
      _categoryLabels = labels;
      _currentGoal = current;
      _trackedBalance = progress;
      _selectedCategoryId = current?.categoryId;
      _repeatPeriod = current?.repeatPeriod ?? _repeatPeriod;
      if (current == null) {
        _amountController.clear();
      }
      _isLoading = false;
    });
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
    final voiceEnabled =
        await DatabaseHelper.instance.getVoiceCommandsEnabled();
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

  @override
  void dispose() {
    _headerFocusNode.dispose();
    _pageScrollController.dispose();
    _amountController.dispose();
    _amountFocus.dispose();
    unawaited(cancelAccessibleSpeech());
    _voice.stop();
    super.dispose();
  }

  Future<void> _dismissKeyboard() async {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    } catch (_) {}
  }

  Future<void> _publishStatus(String message, {bool interrupt = true}) async {
    await _dismissKeyboard();
    if (!mounted) return;
    setState(() => _statusMessage = message);
    await _speakFeedback(message, interrupt: interrupt);
  }

  Future<void> _speakFeedback(String message, {bool interrupt = true}) async {
    final text = compactTtsMessage(message);
    if (text.isEmpty) return;
    if (TtsOpeningGuard.shouldSuppress(text: text, interrupt: interrupt)) {
      return;
    }
    if (!isScreenReaderEnabled() && (!_isTtsReady || !_ttsEnabled)) {
      if (mounted) setState(() => _statusMessage = text);
      return;
    }
    try {
      if (interrupt) TtsOpeningGuard.clear();
      TtsOpeningGuard.beginIfOpening(text);
      await speakAccessible(text, context: context, interrupt: interrupt);
    } catch (_) {
      TtsOpeningGuard.clear();
    }
  }

  Future<void> _announceCurrent({bool interrupt = true}) async {
    final goal = _currentGoal;
    if (goal == null) {
      await _speakFeedback(
        AppStrings.get('wallet_goal_none_speech'),
        interrupt: interrupt,
      );
      return;
    }
    if (goal.isComplete) {
      await _speakFeedback(
        AppStrings.get('wallet_goal_reached_tap'),
        interrupt: interrupt,
      );
      return;
    }
    final percent = goal.targetAmount <= 0
        ? 0
        : ((_trackedBalance / goal.targetAmount) * 100).clamp(0, 100).round();
    await _speakFeedback(
      AppStrings.get(
        'wallet_goal_progress_speech',
        params: {
          'title': goal.displayTitle,
          'current': spokenInteger(_trackedBalance.round()),
          'goal': spokenInteger(goal.targetAmount.round()),
          'percent': '$percent',
        },
      ),
      interrupt: interrupt,
    );
  }

  Future<void> _consumeCelebrationIfAny() async {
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
    await _publishStatus(message);
    if (!celebration.restarted) {
      await _speakFeedback(
        AppStrings.get('wallet_goal_set_next_prompt'),
        interrupt: false,
      );
    }
    await _reload();
  }

  Future<void> _interruptSpeech() async {
    TtsOpeningGuard.noteUserInteraction();
    await cancelAccessibleSpeech();
    try {
      await TtsService.instance.stop();
    } catch (_) {}
  }

  Future<void> _leaveToWallet() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message: AppStrings.get(
        'going_back_to',
        params: {'parent': AppStrings.get('savings_title')},
      ),
      beforeLeave: () => TtsOpeningGuard.markNavigationSpoken(),
      leave: () => navigator.pop(_changed),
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

  Future<void> _scrollToTop() async {
    await scrollToTopThenFocus(
      controller: _pageScrollController,
      headerFocus: _headerFocusNode,
      context: context,
    );
  }

  double? _parseAmount() {
    final digits = _amountController.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return double.tryParse(digits);
  }

  Future<void> _saveGoal() async {
    await _interruptSpeech();
    if (_currentGoal != null) {
      await _publishStatus(AppStrings.get('wallet_goal_locked'));
      return;
    }
    final amount = _parseAmount();
    if (amount == null || amount <= 0) {
      await _publishStatus(AppStrings.get('wallet_goal_invalid'));
      return;
    }
    if (_isSaving) return;
    setState(() => _isSaving = true);
    late final SavingsGoal goal;
    try {
      goal = await DatabaseHelper.instance.setActiveGoal(
        targetAmount: amount,
        categoryId: _selectedCategoryId,
        repeatPeriod: _repeatPeriod,
      );
      _changed = true;
      await _reload();
    } on StateError catch (error) {
      if (error.message == 'goal_locked') {
        if (mounted) setState(() => _isSaving = false);
        await _publishStatus(AppStrings.get('wallet_goal_locked'));
        return;
      }
      rethrow;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    await _publishStatus(
      AppStrings.get(
        'wallet_goal_saved',
        params: {
          'title': goal.displayTitle,
          'amount': spokenInteger(amount.round()),
        },
      ),
    );
  }

  Future<void> _dismissGoal({bool confirm = true}) async {
    await _interruptSpeech();
    if (_currentGoal == null) return;
    if (confirm) {
      if (!mounted) return;
      final ok = await showAppConfirmDialog(
        context: context,
        title: AppStrings.get('wallet_goal_dismiss_confirm_title'),
        message: AppStrings.get('wallet_goal_dismiss_confirm_body'),
        cancelLabel: AppStrings.get('not_now_btn'),
        confirmLabel: AppStrings.get('wallet_goal_dismiss_yes'),
        icon: Icons.flag_outlined,
        speak: (speech) => _speakFeedback(speech, interrupt: true),
      );
      if (!ok) return;
    }
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await DatabaseHelper.instance.clearActiveGoals();
      _changed = true;
      await _reload();
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    await _publishStatus(AppStrings.get('wallet_goal_cleared'));
  }

  Future<void> _handleReachedGoalTap() async {
    await _interruptSpeech();
    final goal = _currentGoal;
    if (goal == null || !goal.isComplete || !mounted) return;
    final choice = await _showReachedGoalChoice();
    if (!mounted || choice == null) return;
    if (choice == _ReachedGoalChoice.repeat) {
      setState(() => _isSaving = true);
      try {
        await DatabaseHelper.instance.restartGoalCycle(goal);
        _changed = true;
        await _reload();
      } finally {
        if (mounted) setState(() => _isSaving = false);
      }
      await _publishStatus(
        AppStrings.get(
          'wallet_goal_repeated',
          params: {
            'title': goal.displayTitle,
            'amount': spokenInteger(goal.targetAmount.round()),
          },
        ),
      );
      return;
    }
    await DatabaseHelper.instance.clearActiveGoals();
    _changed = true;
    await _reload();
    await _publishStatus(AppStrings.get('wallet_goal_cleared'));
  }

  Future<_ReachedGoalChoice?> _showReachedGoalChoice() async {
    return showAppChoiceDialog<_ReachedGoalChoice>(
      context: context,
      title: AppStrings.get('wallet_goal_after_choice_title'),
      message: AppStrings.get('wallet_goal_after_choice_body'),
      cancelLabel: AppStrings.get('not_now_btn'),
      secondaryLabel: AppStrings.get('wallet_goal_new_yes'),
      secondaryValue: _ReachedGoalChoice.createNew,
      confirmLabel: AppStrings.get('wallet_goal_repeat_yes'),
      confirmValue: _ReachedGoalChoice.repeat,
      icon: Icons.emoji_events_rounded,
      speak: (speech) => _speakFeedback(speech, interrupt: true),
    );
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
      listenOnce: _listenOnce,
      isMounted: () => mounted,
    );
    if (!mounted) return;
    await _stopPushToTalk(skipNoSpeechFeedback: true);
    if (!started) {
      await _speakFeedback(AppStrings.get('mic_start_failed'), interrupt: true);
    }
  }

  Future<void> _stopPushToTalk({bool skipNoSpeechFeedback = false}) async {
    final wasActive =
        _isPushToTalkActive || _voice.isListening || _heardSpeechThisPress;
    await VoiceInteractionHelper.endPushToTalkSession(
      wasActive: wasActive,
      setPushToTalkActive: (active) {
        if (mounted) setState(() => _isPushToTalkActive = active);
      },
      stopVoice: _voice.stop,
      voice: _voice,
      heardSpeechThisPress: _heardSpeechThisPress,
      speakNoSpeech: () => _speakFeedback(AppStrings.get('no_speech_detected')),
      skipNoSpeechFeedback: skipNoSpeechFeedback,
      onResetHeardSpeech: () => _heardSpeechThisPress = false,
    );
  }

  Future<bool> _listenOnce() async {
    if (!_isVoiceReady) return false;
    var handled = false;
    var accumulated = '';
    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: VoiceInteractionHelper.singleShotPauseFor,
      onResult: (result) async {
        final raw = result.recognizedWords.trim();
        final stitched = _voice.lastRecognizedWords.trim();
        final candidate = stitched.isNotEmpty ? stitched : raw;
        if (VoiceCommandService.isUsableCommandText(candidate)) {
          _heardSpeechThisPress = true;
          accumulated = candidate;
        }
        if (!result.finalResult || _isPushToTalkActive || handled) return;
        if (candidate.isEmpty) return;
        handled = true;
        await _handleUtterance(candidate);
      },
    );
    if (!handled && accumulated.trim().isNotEmpty) {
      await _handleUtterance(accumulated);
    }
    return didStart;
  }

  int? _categoryFromText(String text) {
    return VoiceCommandParser.parseCategoryChoiceWithLabels(
          text,
          _categoryLabels,
        ) ??
        SavingsVoiceCommandParser.detectCategoryId(
          text,
          labels: _categoryLabels,
        );
  }

  Future<void> _handleUtterance(String raw) async {
    final heard = VoiceCommandParser.normalize(raw);
    if (heard.isEmpty) {
      await _speakFeedback(AppStrings.get('no_speech_detected'), interrupt: true);
      return;
    }
    if (VoiceCommandParser.isHelpCommand(heard) ||
        VoiceScreenGuide.isOrientationAsk(heard)) {
      await _speakFeedback(
        VoiceScreenGuide.help('savings_goal'),
        interrupt: true,
      );
      return;
    }

    final tracking = SavingsVoiceCommandParser.parseTracking(heard);
    if (tracking != null) {
      switch (tracking.ask) {
        case WalletTrackingAsk.clearGoal:
          await _dismissGoal(confirm: false);
          return;
        case WalletTrackingAsk.setGoal:
        case WalletTrackingAsk.createGoal:
          if (_currentGoal != null) {
            await _publishStatus(AppStrings.get('wallet_goal_locked'));
            return;
          }
          final categoryId =
              tracking.categoryId ?? _categoryFromText(heard);
          if (tracking.amount == null) {
            await _publishStatus(AppStrings.get('wallet_goal_invalid'));
            return;
          }
          setState(() {
            _selectedCategoryId = categoryId;
            if (tracking.repeatPeriod != null) {
              _repeatPeriod = tracking.repeatPeriod!;
            }
          });
          _amountController.text = tracking.amount!.round().toString();
          await _saveGoal();
          return;
        case WalletTrackingAsk.goalProgress:
        case WalletTrackingAsk.listGoals:
        case WalletTrackingAsk.openGoal:
          await _announceCurrent(interrupt: true);
          return;
        case WalletTrackingAsk.contributeGoal:
          await _speakFeedback(
            AppStrings.get('wallet_goal_auto_track_hint'),
            interrupt: true,
          );
          return;
        case WalletTrackingAsk.income:
        case WalletTrackingAsk.expense:
        case WalletTrackingAsk.summary:
          break;
      }
    }

    final nav = VoiceCommandParser.parseGlobalNavIntent(heard);
    if (nav == 'home') {
      await _leaveToHome();
      return;
    }
    if (nav == 'back' ||
        RegExp(r'\b(back|bumalik|exit)\b', caseSensitive: false)
            .hasMatch(heard)) {
      await _leaveToWallet();
      return;
    }
    if (!mounted) return;
    if (nav != null &&
        await handleGlobalVoiceCommand(
          context,
          heard,
          isFinalResult: true,
          allowCloud: false,
        )) {
      return;
    }

    final amount = SavingsVoiceCommandParser.parseMoneyAmount(heard);
    final leftover = heard
        .replaceAll(RegExp(r'\d+(?:\.\d+)?'), ' ')
        .replaceAll(
          RegExp(
            r'\b(pesos?|piso|php|goal|layunin|set|itakda|amount|halaga|new|bagong)\b',
          ),
          ' ',
        )
        .trim();
    if (amount != null && amount > 0 && leftover.isEmpty) {
      if (_currentGoal != null) {
        await _publishStatus(AppStrings.get('wallet_goal_locked'));
        return;
      }
      _amountController.text = amount.round().toString();
      await _saveGoal();
      return;
    }
    await _publishStatus(
      _currentGoal != null
          ? AppStrings.get('wallet_goal_locked')
          : AppStrings.get('wallet_goal_invalid'),
    );
  }

  String _scopeLabel(int? categoryId) {
    if (categoryId == null) {
      return AppStrings.get('wallet_goal_scope_wallet');
    }
    return _categoryLabels[categoryId] ??
        AppStrings.get('category_general');
  }

  String _periodLabel(GoalRepeatPeriod period) {
    return AppStrings.get(period.labelKey);
  }

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        color: AppColors.textMuted,
        fontSize: 14,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.2,
      ),
    );
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return _ScopeChip(label: label, selected: selected, onTap: onTap);
  }

  @override
  Widget build(BuildContext context) {
    final goal = _currentGoal;
    final reached = goal?.isComplete == true;
    final progress = goal == null || goal.targetAmount <= 0
        ? 0.0
        : (_trackedBalance / goal.targetAmount).clamp(0.0, 1.0);
    final percent = (progress * 100).round();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_leaveToWallet());
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                sortKey: const OrdinalSortKey(1),
                child: Focus(
                  focusNode: _headerFocusNode,
                  child: AppScreenHeader(
                    title: AppStrings.get('wallet_goal_title'),
                    onBack: () => unawaited(_leaveToWallet()),
                  ),
                ),
              ),
              Expanded(
                child: FitOrScroll(
                  controller: _pageScrollController,
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                  child: ResponsiveContent(
                    minHorizontalPadding: 0,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isLoading)
                          const Center(
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(strokeWidth: 2.4),
                            ),
                          )
                        else if (goal != null) ...[
                          AppCard(
                            color: reached
                                ? AppColors.successSoft
                                : AppColors.surface,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 52,
                                      height: 52,
                                      decoration: BoxDecoration(
                                        color: reached
                                            ? AppColors.success
                                            : AppColors.iconTile,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        reached
                                            ? Icons.emoji_events_rounded
                                            : Icons.flag_rounded,
                                        color: reached
                                            ? AppColors.onBrandFill
                                            : AppColors.onSurfaceBrand,
                                        size: 28,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            goal.displayTitle,
                                            style: TextStyle(
                                              color: AppColors.textPrimary,
                                              fontSize: 22,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            reached
                                                ? AppStrings.get(
                                                    'wallet_goal_reached_badge',
                                                  )
                                                : AppStrings.get(
                                                    'wallet_goal_saved_this_cycle',
                                                  ),
                                            style: TextStyle(
                                              color: reached
                                                  ? AppColors.success
                                                  : AppColors.textMuted,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  AppStrings.get(
                                    'wallet_goal_of',
                                    params: {
                                      'current':
                                          '\u20b1 ${_trackedBalance.round()}',
                                      'goal':
                                          '\u20b1 ${goal.targetAmount.round()}',
                                    },
                                  ),
                                  style: TextStyle(
                                    color: AppColors.onSurfaceBrand,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w900,
                                    height: 1.1,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: LinearProgressIndicator(
                                    value: progress,
                                    minHeight: 16,
                                    backgroundColor: AppColors.accentSoft,
                                    color: reached
                                        ? AppColors.success
                                        : AppColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _MetaPill(
                                      label: AppStrings.get(
                                        'wallet_goal_percent_label',
                                        params: {'percent': '$percent'},
                                      ),
                                    ),
                                    _MetaPill(
                                      label: _periodLabel(goal.repeatPeriod),
                                    ),
                                    _MetaPill(
                                      label: _scopeLabel(goal.categoryId),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  reached
                                      ? AppStrings.get(
                                          'wallet_goal_reached_tap',
                                        )
                                      : AppStrings.get(
                                          'wallet_goal_auto_track_hint',
                                        ),
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (reached)
                            AppPrimaryButton(
                              label: AppStrings.get(
                                'wallet_goal_reached_badge',
                              ),
                              icon: Icons.emoji_events_rounded,
                              onPressed: () =>
                                  unawaited(_handleReachedGoalTap()),
                            )
                          else
                            AppCard(
                              color: AppColors.iconTile,
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                12,
                                14,
                                12,
                              ),
                              child: Text(
                                AppStrings.get('wallet_goal_locked'),
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          const SizedBox(height: 12),
                          AppOutlinedButton(
                            label: AppStrings.get('wallet_goal_clear'),
                            icon: Icons.close_rounded,
                            onPressed: () => unawaited(_dismissGoal()),
                          ),
                        ] else ...[
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  AppStrings.get('wallet_goal_create_title'),
                                  style: TextStyle(
                                    color: AppColors.textPrimary,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  AppStrings.get('wallet_goal_none_hint'),
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _sectionLabel(
                                  AppStrings.get('wallet_goal_amount_label'),
                                ),
                                const SizedBox(height: 10),
                                Semantics(
                                  textField: true,
                                  excludeSemantics: true,
                                  label: talkBackText(
                                    AppStrings.get('wallet_goal_amount_label'),
                                    hint: AppStrings.get(
                                      'wallet_goal_amount_hint',
                                    ),
                                  ),
                                  value: a11yText(
                                    _amountController.text.trim().isEmpty
                                        ? AppStrings.get('empty_value')
                                        : _amountController.text.trim(),
                                  ),
                                  child: TextField(
                                    controller: _amountController,
                                    focusNode: _amountFocus,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.done,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(9),
                                    ],
                                    onChanged: (_) {
                                      if (mounted) setState(() {});
                                    },
                                    onSubmitted: (_) {
                                      _amountFocus.unfocus();
                                      unawaited(_dismissKeyboard());
                                    },
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 32,
                                      fontWeight: FontWeight.w900,
                                    ),
                                    decoration: InputDecoration(
                                      prefixText: '\u20b1 ',
                                      prefixStyle: TextStyle(
                                        color: AppColors.onSurfaceBrand,
                                        fontSize: 32,
                                        fontWeight: FontWeight.w900,
                                      ),
                                      hintText: AppStrings.get(
                                        'wallet_goal_amount_hint',
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _sectionLabel(
                                  AppStrings.get('wallet_goal_period_label'),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final period in GoalRepeatPeriod.values)
                                      _choiceChip(
                                        label: _periodLabel(period),
                                        selected: _repeatPeriod == period,
                                        onTap: () => setState(
                                          () => _repeatPeriod = period,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _sectionLabel(
                                  AppStrings.get('wallet_goal_scope_label'),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _choiceChip(
                                      label: AppStrings.get(
                                        'wallet_goal_scope_wallet',
                                      ),
                                      selected: _selectedCategoryId == null,
                                      onTap: () => setState(
                                        () => _selectedCategoryId = null,
                                      ),
                                    ),
                                    for (final entry
                                        in _categoryLabels.entries)
                                      _choiceChip(
                                        label: entry.value,
                                        selected:
                                            _selectedCategoryId == entry.key,
                                        onTap: () => setState(
                                          () => _selectedCategoryId =
                                              entry.key,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          AppPrimaryButton(
                            label: AppStrings.get('wallet_goal_save'),
                            icon: Icons.flag_rounded,
                            onPressed: () => unawaited(_saveGoal()),
                          ),
                        ],
                        if (_statusMessage != null &&
                            isScreenReaderEnabled()) ...[
                          const SizedBox(height: 14),
                          Semantics(
                            liveRegion: true,
                            child: AppStatusBanner(message: _statusMessage!),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: AppBottomChrome(
          onBack: () => unawaited(_leaveToWallet()),
          onHome: () => unawaited(_leaveToHome()),
          onBackToTop: () => unawaited(_scrollToTop()),
          mic: _voiceCommandsEnabled
              ? HoldToSpeakButton(
                  isActive: _isPushToTalkActive,
                  isEnabled: _voiceCommandsEnabled,
                  width: double.infinity,
                  onLongPressStart: (_) => unawaited(_startPushToTalk()),
                  onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
                  onLongPressCancel: () => unawaited(_stopPushToTalk()),
                )
              : null,
        ),
      ),
    );
  }
}

enum _ReachedGoalChoice { repeat, createNew }

class _MetaPill extends StatelessWidget {
  final String label;

  const _MetaPill({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.iconTile,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: AppColors.onSurfaceBrand,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ScopeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: talkBackText(label),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: AppColors.navy,
        labelStyle: TextStyle(
          color: selected ? AppColors.onBrandFill : AppColors.onSurfaceBrand,
          fontWeight: FontWeight.w800,
        ),
        backgroundColor: AppColors.surface,
        side: BorderSide(color: AppColors.cardBorder, width: 2),
      ),
    );
  }
}
