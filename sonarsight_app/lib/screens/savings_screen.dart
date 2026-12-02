import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:async';
import 'package:flutter/semantics.dart';
import '../database/database_helper.dart';
import '../models/savings_goal.dart';
import '../models/transaction_entry.dart';
import '../services/ai_summary_service.dart';
import '../services/accessible_announce.dart';
import '../services/ding_player.dart';
import '../services/goal_celebration_service.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/global_voice_router.dart';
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
import 'manual_entry_screen.dart';
import 'savings_goal_screen.dart';
import 'transactions_screen.dart';
import 'wallet_chat_screen.dart';

class SavingsScreen extends StatefulWidget {
  const SavingsScreen({
    super.key,
    this.pendingFollowup,
    this.initialUtterance,
  });

  final String? pendingFollowup;
  final String? initialUtterance;

  static final ValueNotifier<String?> followupHandoff = ValueNotifier(null);

  static void requestFollowup(String action) {
    if (followupHandoff.value == action) {
      followupHandoff.value = null;
    }
    followupHandoff.value = action;
  }

  @override
  State<SavingsScreen> createState() => _SavingsScreenState();
}

class _SavingsScreenState extends State<SavingsScreen> {
  bool _isLoading = true;
  double _balance = 0;
  double _income = 0;
  double _expense = 0;
  SavingsGoal? _activeGoal;
  double _goalBalance = 0;
  List<TransactionEntry> _transactions = const [];
  final VoiceCommandService _voice = VoiceCommandService();
  final ScrollController _pageScrollController = ScrollController();
  final FocusNode _headerFocusNode = FocusNode();
  bool _isVoiceReady = false;
  bool _voiceCommandsEnabled = true;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  bool _ttsEnabled = true;
  bool _isTtsReady = false;
  bool _hasAnnouncedZeroBalance = false;
  bool _hasTransactions = false;
  String? _statusMessage;
  bool _statusIsEmptyWallet = false;
  bool _isAiRequestRunning = false;
  int _aiCallId = 0;
  String? _lastSpokenMessage;
  DateTime? _lastSpokenAt;
  int _speakRequestId = 0;
  WalletMutationCommand? _pendingWalletMutation;
  bool _hasSpokenOpening = false;
  static const Duration _ttsDuplicateCooldown = Duration(milliseconds: 1200);

  String? _queuedFollowup;

  @override
  void initState() {
    super.initState();
    _queuedFollowup = widget.pendingFollowup;
    if (_queuedFollowup == null &&
        VoiceCommandParser.isCurrentBalanceAsk(widget.initialUtterance ?? '')) {
      _queuedFollowup = 'read_balance';
    }
    SavingsScreen.followupHandoff.addListener(_onFollowupHandoff);
    unawaited(_initializeVoice());
    unawaited(_initThenLoad());
  }

  void _onFollowupHandoff() {
    final action = SavingsScreen.followupHandoff.value;
    if (action == null || action.isEmpty) return;
    SavingsScreen.followupHandoff.value = null;
    _queuedFollowup = action;
    if (!_isLoading && mounted) {
      unawaited(_runQueuedFollowup());
    }
  }

  Future<void> _runQueuedFollowup() async {
    final action = _queuedFollowup;
    if (action == null) return;
    _queuedFollowup = null;
    if (action == 'read_balance') {
      await _announceCurrentBalance(interrupt: true);
      return;
    }
    if (action == 'open_wallet_chat') {
      await _openWalletChat();
    }
  }

  Future<void> _initThenLoad() async {
    await _initializeTts();
    await _loadSavingsData();
  }

  @override
  void dispose() {
    _pageScrollController.dispose();
    _headerFocusNode.dispose();
    SavingsScreen.followupHandoff.removeListener(_onFollowupHandoff);
    AISummaryService.cancelPendingInsight();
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
    _heardSpeechThisPress = false;
    AISummaryService.cancelPendingInsight();
    _aiCallId++;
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
    await _stopPushToTalk(skipNoSpeechFeedback: true);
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

  Future<void> _stopPushToTalk({bool skipNoSpeechFeedback = false}) async {
    final wasActive =
        _isPushToTalkActive || _voice.isListening || _heardSpeechThisPress;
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
      skipNoSpeechFeedback: skipNoSpeechFeedback,
      onResetHeardSpeech: () => _heardSpeechThisPress = false,
    );
  }

  Future<bool> _startVoiceCommand() async {
    if (!_isVoiceReady) return false;

    var handled = false;
    var accumulatedWords = '';

    String preferStitchedTranscript(String a, String b) {
      final left = a.trim();
      final right = b.trim();
      if (left.isEmpty) return right;
      if (right.isEmpty) return left;
      if (right.startsWith(left) || left.startsWith(right)) {
        return right.length >= left.length ? right : left;
      }
      return right.length >= left.length ? right : left;
    }

    Future<void> dispatchAccumulated(String utterance) async {
      if (handled) return;
      final words = utterance.trim();
      if (words.isEmpty) return;
      if (!VoiceCommandService.isUsableCommandText(words)) return;
      handled = true;
      unawaited(_stopPushToTalk(skipNoSpeechFeedback: true));
      await _processParsedVoiceCommand(words);
    }

    final didStart = await _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: VoiceInteractionHelper.singleShotPauseFor,
      onResult: (result) async {
        if (handled) return;
        final raw = result.recognizedWords.trim();
        final stitched = _voice.lastRecognizedWords;
        final partial = VoiceCommandParser.normalize(
          stitched.isNotEmpty ? stitched : raw,
        );
        if (raw.isNotEmpty || stitched.isNotEmpty) {
          final candidate = stitched.isNotEmpty ? stitched : raw;
          if (VoiceCommandService.isUsableCommandText(candidate)) {
            _heardSpeechThisPress = true;
          }
          accumulatedWords = preferStitchedTranscript(
            accumulatedWords,
            candidate,
          );
        }
        if (_isPushToTalkActive) return;
        final rawLower = (accumulatedWords.isNotEmpty ? accumulatedWords : raw)
            .trim()
            .toLowerCase();
        if (result.finalResult &&
            RegExp(r'\b(bumalik|nakaraang screen|back)\b').hasMatch(rawLower)) {
          handled = true;
          await _tryHandleNavCommand(rawLower);
          return;
        }
        if (result.finalResult) {
          final navUtterance = accumulatedWords.isNotEmpty
              ? accumulatedWords
              : partial;
          // Mark handled before await so a second final STT result cannot
          // open History twice and double-speak "Binubuksan...".
          if (_navBackPattern.hasMatch(navUtterance.toLowerCase()) ||
              _navHomePattern.hasMatch(navUtterance.toLowerCase()) ||
              _navHistoryPattern.hasMatch(navUtterance.toLowerCase())) {
            handled = true;
            await _tryHandleNavCommand(navUtterance);
            return;
          }
        }
        if (partial.isEmpty) {
          if (result.finalResult && !_isPushToTalkActive) {
            await _speakFeedback(AppStrings.get('command_not_recognized'));
          }
          return;
        }
      },
    );

    final lastWords = preferStitchedTranscript(
      accumulatedWords,
      _voice.lastRecognizedWords,
    );
    if (!handled && lastWords.trim().isNotEmpty) {
      await dispatchAccumulated(lastWords);
    }

    return didStart;
  }

  Future<void> _cancelPendingAiWork() async {
    _aiCallId++;
    AISummaryService.cancelPendingInsight();
    try {
      await TtsService.instance.stop();
    } catch (_) {}
    if (mounted) {
      setState(() => _isAiRequestRunning = false);
    } else {
      _isAiRequestRunning = false;
    }
  }

  static final RegExp _navBackPattern = RegExp(
    r'\b(bumalik|ibalik|pabalik|nakaraang screen|nakaraang|nakaraan|go back|back|exit)\b',
    caseSensitive: false,
  );
  static final RegExp _navHomePattern = RegExp(
    r'\b(home|main menu|menu|punta sa menu|simula)\b',
    caseSensitive: false,
  );
  static final RegExp _navHistoryPattern = RegExp(
    r'\b(kasaysayan|history|transaksyon|listahan|nakaraang transaksyon)\b',
    caseSensitive: false,
  );

  Future<bool> _tryHandleNavCommand(String utterance) async {
    final cleanText = VoiceCommandParser.normalize(
      utterance,
    ).trim().toLowerCase();
    final isBack = _navBackPattern.hasMatch(cleanText);
    final isHome = _navHomePattern.hasMatch(cleanText);
    final isHistory = _navHistoryPattern.hasMatch(cleanText);

    if (!(isBack || isHome || isHistory)) return false;

    final preferHome =
        VoiceCommandParser.isHomeCommand(cleanText) || (isHome && !isBack);
    final routeType = preferHome
        ? 'MUST_NAV_HOME'
        : isBack
        ? 'MUST_NAV_BACK'
        : 'MUST_NAV_HISTORY';
    VoiceCommandLog.summary(
      input: utterance,
      routeType: routeType,
      response: 'Handled locally before AI.',
    );

    _pendingWalletMutation = null;
    await _voice.stop();
    await TtsService.instance.stop();
    await _cancelPendingAiWork();
    unawaited(_stopPushToTalk(skipNoSpeechFeedback: true));
    if (!mounted) return true;

    if (preferHome) {
      await handleGlobalNavDestination(context, 'home');
    } else if (isBack) {
      await _leaveToHome();
    } else if (isHistory) {
      await _openHistoryScreen();
    }
    return true;
  }

  Future<void> _processParsedVoiceCommand(String rawUtterance) async {
    VoiceCommandLog.heard(rawUtterance, isFinal: true);
    final rawLower = rawUtterance.trim().toLowerCase();
    if (RegExp(r'\b(bumalik|nakaraang screen|back)\b').hasMatch(rawLower)) {
      await _tryHandleNavCommand(rawUtterance);
      return;
    }

    final heard = VoiceCommandParser.normalize(rawUtterance);
    final input = heard.isNotEmpty ? heard : rawUtterance.trim();

    // Must-commands are local and instant, never waiting for Groq.
    if (await _tryHandleNavCommand(heard)) {
      return;
    }
    if (!mounted) return;

    if (!VoiceCommandService.isUsableCommandText(heard)) {
      VoiceCommandLog.summary(
        input: rawUtterance,
        routeType: 'LOCAL_NO_SPEECH',
        response: AppStrings.get('no_speech_detected'),
      );
      if (_voice.tryClaimRepeatPrompt()) {
        await _speakFeedback(
          AppStrings.get('no_speech_detected'),
          interrupt: true,
        );
      }
      return;
    }

    if (VoiceCommandParser.isHelpCommand(heard) ||
        VoiceScreenGuide.isOrientationAsk(heard)) {
      final help = VoiceScreenGuide.help('savings');
      VoiceCommandLog.summary(
        input: heard,
        routeType: 'LOCAL_HELP',
        response: help,
      );
      await _speakFeedback(help);
      return;
    }

    if (RegExp(
      r'^(undo|i-?undo|burahin ang huli|undo last|undo that|alisin ang huli)$',
      caseSensitive: false,
    ).hasMatch(heard.trim())) {
      VoiceCommandLog.summary(
        input: heard,
        routeType: 'LOCAL_UNDO_LAST',
        response: AppStrings.get('tx_undo_last'),
      );
      await _undoLastTransaction();
      return;
    }

    final tracking = SavingsVoiceCommandParser.parseTracking(heard);
    if (tracking != null) {
      await _handleTrackingCommand(tracking);
      return;
    }

    if (await _tryCompletePendingWalletCategory(heard)) {
      return;
    }

    final labels = await DatabaseHelper.instance.getCategoryLabels();
    if (!mounted) return;
    final mutation = SavingsVoiceCommandParser.parseWalletMutation(
      heard,
      labels: labels,
    );
    if (mutation != null) {
      await _applyWalletMutation(mutation, heard);
      return;
    }

    if (RegExp(
      r'\b(add money|deposit money|magdagdag|dagdag(?:an)?(?:\s+ng)?\s+pera|ilagay(?:\s+ang)?\s+pera)\b',
      caseSensitive: false,
    ).hasMatch(heard) &&
        !RegExp(r'\d').hasMatch(heard) &&
        SavingsVoiceCommandParser.parseWalletMutation(heard, labels: labels) == null) {
      final cue = AppStrings.get('manual_entry_opened_add');
      VoiceCommandLog.summary(
        input: heard,
        routeType: 'LOCAL_MANUAL_DEPOSIT',
        response: cue,
      );
      await _speakFeedback(cue, interrupt: true);
      await _openManualEntry(type: 'deposit');
      return;
    }

    if (RegExp(
      r'\b(record expense|add expense|log expense|magtala(?:\s+ng)?\s+gastos|gastos\s+manual|manual\s+expense|mag\-?withdraw)\b',
      caseSensitive: false,
    ).hasMatch(heard)) {
      final cue = AppStrings.get('manual_entry_opened_expense');
      VoiceCommandLog.summary(
        input: heard,
        routeType: 'LOCAL_MANUAL_WITHDRAW',
        response: cue,
      );
      await _speakFeedback(cue, interrupt: true);
      await _openManualEntry(type: 'withdraw');
      return;
    }

    if (RegExp(
      r'\b(add record|new transaction|magtala(?:\s+ng)?\s+transaksyon)\b',
      caseSensitive: false,
    ).hasMatch(heard)) {
      final cue = AppStrings.get('manual_entry_opened');
      VoiceCommandLog.summary(
        input: heard,
        routeType: 'LOCAL_MANUAL_ENTRY',
        response: cue,
      );
      await _speakFeedback(cue, interrupt: true);
      await _openManualEntry();
      return;
    }

    final offlineQuery = SavingsVoiceCommandParser.parse(
      heard.isNotEmpty ? heard : input,
      labels: labels,
    );
    switch (offlineQuery.kind) {
      case SavingsOfflineQueryKind.balance:
        await _announceCurrentBalance(interrupt: true);
        return;
      case SavingsOfflineQueryKind.categoryBalance:
        await _announceCategoryBalance(offlineQuery.categoryId ?? 5);
        return;
      case SavingsOfflineQueryKind.recentTransactions:
        await _announceRecentTransactions();
        return;
      case SavingsOfflineQueryKind.walletInsight:
        break;
    }

    if (!mounted) return;
    // Wallet questions stay with Ask AI / SQLite. Only clear navigation
    // (home, settings, report, …) may leave this screen — never Groq "explain".
    final nav = VoiceCommandParser.parseGlobalNavIntent(heard);
    if (nav != null &&
        nav != 'savings' &&
        nav != 'history' &&
        await handleGlobalVoiceCommand(
          context,
          heard,
          isFinalResult: true,
          allowCloud: false,
        )) {
      VoiceCommandLog.summary(
        input: heard,
        routeType: 'MUST_GLOBAL_NAV',
        response: 'Handled by global navigation.',
      );
      return;
    }

    if (!mounted) return;
    await _requestWalletInsight(userPrompt: heard.isNotEmpty ? heard : input);
  }

  Future<void> _handleTrackingCommand(WalletTrackingCommand command) async {
    switch (command.ask) {
      case WalletTrackingAsk.income:
        final message = AppStrings.get(
          'wallet_income_speech',
          params: {'amount': spokenInteger(_income.round())},
        );
        VoiceCommandLog.summary(
          input: 'income',
          routeType: 'LOCAL_INCOME',
          response: message,
        );
        await _speakFeedback(message, interrupt: true);
      case WalletTrackingAsk.expense:
        final message = AppStrings.get(
          'wallet_expense_speech',
          params: {'amount': spokenInteger(_expense.round())},
        );
        VoiceCommandLog.summary(
          input: 'expense',
          routeType: 'LOCAL_EXPENSE_TOTAL',
          response: message,
        );
        await _speakFeedback(message, interrupt: true);
      case WalletTrackingAsk.summary:
        await _announceIncomeAndBalance(interrupt: true);
      case WalletTrackingAsk.goalProgress:
      case WalletTrackingAsk.listGoals:
        await _announceGoalProgress(interrupt: true);
      case WalletTrackingAsk.openGoal:
        await _openSavingsGoal();
      case WalletTrackingAsk.setGoal:
      case WalletTrackingAsk.createGoal:
        await _setSavingsGoal(
          command.amount,
          title: command.title,
          categoryId: command.categoryId,
          repeatPeriod: command.repeatPeriod,
        );
      case WalletTrackingAsk.contributeGoal:
        await _speakFeedback(
          AppStrings.get('wallet_goal_auto_track_hint'),
          interrupt: true,
        );
      case WalletTrackingAsk.clearGoal:
        await _clearSavingsGoal();
    }
  }

  Future<void> _announceIncomeAndBalance({bool interrupt = true}) async {
    final message = AppStrings.get(
      'wallet_tracking_speech',
      params: {
        'income': spokenInteger(_income.round()),
        'expense': spokenInteger(_expense.round()),
        'balance': spokenInteger(_balance.round()),
      },
    );
    VoiceCommandLog.summary(
      input: 'summary',
      routeType: 'LOCAL_INCOME_BALANCE',
      response: message,
    );
    await _speakFeedback(message, interrupt: interrupt);
  }

  Future<void> _announceGoalProgress({bool interrupt = true}) async {
    final goal = _activeGoal;
    final String message;
    if (goal == null) {
      message = AppStrings.get('wallet_goal_none_speech');
    } else if (goal.isComplete ||
        _goalBalance >= goal.targetAmount) {
      message = AppStrings.get(
        'wallet_goal_reached_speech',
        params: {
          'title': goal.displayTitle,
          'goal': spokenInteger(goal.targetAmount.round()),
          'current': spokenInteger(_goalBalance.round()),
        },
      );
    } else {
      final percent = goal.targetAmount <= 0
          ? 0
          : ((_goalBalance / goal.targetAmount) * 100).clamp(0, 100).round();
      message = AppStrings.get(
        'wallet_goal_progress_speech',
        params: {
          'title': goal.displayTitle,
          'current': spokenInteger(_goalBalance.round()),
          'goal': spokenInteger(goal.targetAmount.round()),
          'percent': '$percent',
        },
      );
    }
    VoiceCommandLog.summary(
      input: 'goal',
      routeType: 'LOCAL_SAVINGS_GOAL',
      response: message,
    );
    await _speakFeedback(message, interrupt: interrupt);
  }

  Future<void> _setSavingsGoal(
    double? amount, {
    String? title,
    int? categoryId,
    GoalRepeatPeriod? repeatPeriod,
  }) async {
    if (amount == null || amount <= 0 || !amount.isFinite) {
      await _speakFeedback(AppStrings.get('wallet_goal_invalid'), interrupt: true);
      return;
    }
    if (_activeGoal != null) {
      await _speakFeedback(AppStrings.get('wallet_goal_locked'), interrupt: true);
      return;
    }
    try {
      final goal = await DatabaseHelper.instance.setActiveGoal(
        targetAmount: amount,
        categoryId: categoryId,
        title: title,
        repeatPeriod: repeatPeriod,
      );
      if (!mounted) return;
      await _loadSavingsData(announce: false, consumeCelebration: false);
      await _speakFeedback(
        AppStrings.get(
          'wallet_goal_saved',
          params: {
            'title': goal.displayTitle,
            'amount': spokenInteger(amount.round()),
          },
        ),
        interrupt: true,
      );
      await _announceGoalProgress(interrupt: false);
    } on StateError catch (error) {
      if (error.message == 'goal_locked') {
        await _speakFeedback(
          AppStrings.get('wallet_goal_locked'),
          interrupt: true,
        );
        return;
      }
      rethrow;
    }
  }

  Future<void> _clearSavingsGoal() async {
    if (_activeGoal == null) {
      await _speakFeedback(AppStrings.get('wallet_goal_none_speech'), interrupt: true);
      return;
    }
    await DatabaseHelper.instance.clearActiveGoals();
    if (!mounted) return;
    await _loadSavingsData(announce: false, consumeCelebration: false);
    await _speakFeedback(AppStrings.get('wallet_goal_cleared'), interrupt: true);
  }

  Future<void> _consumeGoalCelebration() async {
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
    _showFlowStatus(message);
    await _speakFeedback(message, interrupt: true);
    if (!celebration.restarted) {
      await _speakFeedback(
        AppStrings.get('wallet_goal_set_next_prompt'),
        interrupt: false,
      );
    }
  }

  Future<void> _openSavingsGoal() async {
    if (!mounted) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const SavingsGoalScreen()),
    );
    if (!mounted) return;
    if (changed == true) {
      await _loadSavingsData(announce: false);
    }
  }

  Future<void> _announceCategoryBalance(int categoryId) async {
    final labels = await DatabaseHelper.instance.getCategoryLabels();
    final label = labels[categoryId] ?? AppStrings.get('category_general');
    final totals = await DatabaseHelper.instance.getCategoryTotals();
    final amount = totals[categoryId] ?? 0.0;
    final amountText = amount.toStringAsFixed(0);
    final isEn = AppStrings.activeLanguage == 'en';
    final peso = AppStrings.get('currency_spoken');
    final message = isEn
        ? 'For $label, you have $amountText $peso.'
        : 'Para sa $label, may $amountText $peso ka.';
    VoiceCommandLog.summary(
      input: label,
      routeType: 'LOCAL_CATEGORY_BALANCE',
      response: message,
    );
    if (!mounted) return;
    await _speakFeedback(message);
  }

  Future<void> _announceRecentTransactions() async {
    final labels = await DatabaseHelper.instance.getCategoryLabels();
    final recent = _transactions.take(3).toList();
    final isEn = AppStrings.activeLanguage == 'en';
    if (recent.isEmpty) {
      final message = isEn
          ? 'No recent transactions yet.'
          : 'Wala pang kamakailang transaksyon.';
      VoiceCommandLog.summary(
        input: 'recent',
        routeType: 'LOCAL_RECENT_TX',
        response: message,
      );
      if (!mounted) return;
      await _speakFeedback(message);
      return;
    }

    final peso = AppStrings.get('currency_spoken');
    final parts = recent
        .map((tx) {
          final category =
              labels[tx.categoryId] ?? AppStrings.get('category_general');
          final amount = tx.amount.toStringAsFixed(0);
          if (tx.type == 'deposit') {
            return isEn
                ? 'added $amount $peso to $category'
                : 'nadagdag $amount $peso sa $category';
          }
          return isEn
              ? 'spent $amount $peso on $category'
              : 'nagastos $amount $peso sa $category';
        })
        .join('. ');

    final message = isEn
        ? 'Your last three transactions: $parts.'
        : 'Huling tatlong transaksyon: $parts.';
    VoiceCommandLog.summary(
      input: 'recent',
      routeType: 'LOCAL_RECENT_TX',
      response: message,
    );
    if (!mounted) return;
    await _speakFeedback(message);
  }

  Future<String?> _requestWalletInsight({
    String userPrompt = '',
    bool fromTypedAsk = false,
  }) async {
    if (_isAiRequestRunning) return null;

    final prompt = userPrompt.trim();
    if (fromTypedAsk && prompt.isEmpty) {
      final hint = AppStrings.get('ask_ai_hint');
      if (!mounted) return hint;
      await _speakFeedback(hint, interrupt: true);
      return hint;
    }

    if (prompt.isNotEmpty) {
      final labels = await DatabaseHelper.instance.getCategoryLabels();
      if (!mounted) return null;
      final mutation = SavingsVoiceCommandParser.parseWalletMutation(
        prompt,
        labels: labels,
      );
      if (mutation != null) {
        await _applyWalletMutation(mutation, prompt);
        return null;
      }
    }

    // Hold-to-speak can use fast SQLite answers for a short "magkano" /
    // "balance" command. The typed Itanong sa AI button must send the actual
    // question to Groq, or "magkano ang gastos ko kahapon" is swallowed.
    if (!fromTypedAsk && prompt.isNotEmpty) {
      final labels = await DatabaseHelper.instance.getCategoryLabels();
      if (!mounted) return null;
      final offlineQuery = SavingsVoiceCommandParser.parse(
        prompt,
        labels: labels,
      );
      switch (offlineQuery.kind) {
        case SavingsOfflineQueryKind.balance:
          await _announceCurrentBalance(interrupt: true);
          return null;
        case SavingsOfflineQueryKind.categoryBalance:
          await _announceCategoryBalance(offlineQuery.categoryId ?? 5);
          return null;
        case SavingsOfflineQueryKind.recentTransactions:
          await _announceRecentTransactions();
          return null;
        case SavingsOfflineQueryKind.walletInsight:
          break;
      }
    }

    if (prompt.isNotEmpty &&
        !fromTypedAsk &&
        !SavingsVoiceCommandParser.looksLikeWalletUtterance(prompt)) {
      final message = AppStrings.get('unclear_speech');
      VoiceCommandLog.summary(
        input: prompt,
        routeType: 'UNCLEAR_SPEECH',
        response: message,
      );
      if (!mounted) return message;
      await _speakFeedback(message, interrupt: true);
      return message;
    }

    final callId = ++_aiCallId;
    setState(() {
      _isAiRequestRunning = true;
    });
    try {
      await _speakFeedback(AppStrings.get('ask_ai_working'), interrupt: true);
      unawaited(DingPlayer.playProcessingTone());

      final insight = await AISummaryService().getWalletInsight(
        _transactions,
        userPrompt: prompt,
      );
      final isLocalFallback =
          insight != null &&
          (insight.startsWith('No internet.') ||
              insight.startsWith('Walang internet.'));
      VoiceCommandLog.summary(
        input: prompt,
        routeType: isLocalFallback
            ? 'OFFLINE_SQLITE_FALLBACK'
            : 'AI_GROQ_INSIGHT',
        response: insight ?? '(empty)',
      );
      if (!mounted || insight == null || callId != _aiCallId) return insight;

      await Future<void>.delayed(Duration.zero);
      if (!mounted || callId != _aiCallId) return insight;

      await TtsService.instance.wakeEngine();
      if (!mounted || callId != _aiCallId) return insight;
      _isTtsReady = TtsService.instance.isReady;
      _ttsEnabled = TtsService.instance.isEnabled;
      await _speakFeedback(
        rewriteMoneyAmountsForSpeech(insight),
        interrupt: true,
      );
      return insight;
    } finally {
      if (callId == _aiCallId) {
        if (mounted) {
          setState(() => _isAiRequestRunning = false);
        } else {
          _isAiRequestRunning = false;
        }
      }
    }
  }

  Future<String> _openHistoryScreen() => _openTransactionHistory();

  Future<void> _undoLastTransaction() async {
    final latest = await DatabaseHelper.instance.getLatestTransaction();
    if (latest == null || latest.id == null) {
      await _speakFeedback(AppStrings.get('tx_undo_none'), interrupt: true);
      return;
    }
    final category =
        (await DatabaseHelper.instance.getCategoryLabels())[latest.categoryId] ??
        AppStrings.get('category_general');
    final amount = spokenInteger(latest.amount.round());
    final spoken = latest.type == 'withdraw'
        ? AppStrings.get(
            'tx_withdraw_spoken',
            params: {'amount': amount, 'category': category},
          )
        : AppStrings.get(
            'tx_deposit_spoken',
            params: {'amount': amount, 'category': category},
          );
    if (!mounted) return;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: AppStrings.get('tx_undo_last'),
      message:
          '${AppStrings.get('tx_delete_confirm_body', params: {'spoken': spoken})} ${AppStrings.get('tx_undo_confirm_speech')}',
      cancelLabel: AppStrings.get('cancel'),
      confirmLabel: AppStrings.get('tx_delete_confirm_yes'),
      tone: AppConfirmTone.danger,
      icon: Icons.undo_rounded,
      speak: (speech) => _speakFeedback(speech, interrupt: true),
    );
    if (!confirmed || !mounted) return;
    final message = await DatabaseHelper.instance.undoLatestTransaction();
    if (!mounted) return;
    if (message == null) {
      await _speakFeedback(AppStrings.get('tx_undo_none'), interrupt: true);
      return;
    }
    setState(() => _statusMessage = message);
    await _loadSavingsData(announce: false);
    if (!mounted) return;
    await _speakFeedback(message, interrupt: true);
  }

  Future<String> _openTransactionHistory() async {
    if (!mounted) return '';
    if (!isScreenReaderEnabled()) {
      unawaited(
        _speakFeedback(AppStrings.get('open_history'), interrupt: true),
      );
    }
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const TransactionsScreen()));
    if (!mounted) return '';
    await _loadSavingsData(announce: false);
    return AppStrings.get('tx_history');
  }

  Future<void> _openWalletChat() async {
    if (!mounted) return;
    if (!isScreenReaderEnabled()) {
      speakActionConfirmation(AppStrings.get('open_wallet_check'));
    }
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const WalletChatScreen()));
    if (!mounted) return;
    await _loadSavingsData(announce: false);
  }

  Future<bool> _tryCompletePendingWalletCategory(String heard) async {
    final pending = _pendingWalletMutation;
    if (pending == null) return false;

    final labels = await DatabaseHelper.instance.getCategoryLabels();
    if (!mounted) return true;
    final id = VoiceCommandParser.parseCategoryChoiceWithLabels(heard, labels) ??
        SavingsVoiceCommandParser.detectCategoryId(heard, labels: labels);
    if (id != null) {
      _pendingWalletMutation = null;
      await _commitWalletChange(
        amount: pending.amount,
        type: pending.type,
        categoryId: id,
      );
      return true;
    }

    final replacement = SavingsVoiceCommandParser.parseWalletMutation(
      heard,
      labels: labels,
    );
    if (replacement != null) {
      await _applyWalletMutation(replacement, heard);
      return true;
    }

    if (VoiceCommandParser.isNoCommand(heard)) {
      _pendingWalletMutation = null;
      await _speakFeedback(AppStrings.get('wallet_ask_canceled'));
      return true;
    }

    if (SavingsVoiceCommandParser.mentionsUnknownCategory(heard)) {
      await _speakFeedback(AppStrings.get('wallet_unknown_category'));
      return true;
    }

    await _speakFeedback(
      AppStrings.get(
        'wallet_ask_category',
        params: {'labels': _spokenWalletCategoryChoices(labels)},
      ),
    );
    return true;
  }

  String _spokenWalletCategoryChoices(Map<int, String> labels) {
    final names = labels.values
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
    if (names.isEmpty) {
      return 'pagkain, pamasahe, bills, health, others';
    }
    return names.join(', ');
  }

  Future<void> _applyWalletMutation(
    WalletMutationCommand command,
    String heard,
  ) async {
    VoiceCommandLog.summary(
      input: heard,
      routeType: command.type == 'withdraw'
          ? 'LOCAL_WALLET_WITHDRAW'
          : 'LOCAL_WALLET_DEPOSIT',
      response: '${command.type} ${command.amount}',
    );
    if (command.categoryId == null) {
      if (SavingsVoiceCommandParser.mentionsUnknownCategory(heard)) {
        _pendingWalletMutation = null;
        await _speakFeedback(AppStrings.get('wallet_unknown_category'));
        return;
      }
      _pendingWalletMutation = command;
      final labels = await DatabaseHelper.instance.getCategoryLabels();
      if (!mounted) return;
      await _speakFeedback(
        AppStrings.get(
          'wallet_ask_category',
          params: {'labels': _spokenWalletCategoryChoices(labels)},
        ),
      );
      return;
    }
    _pendingWalletMutation = null;
    await _commitWalletChange(
      amount: command.amount,
      type: command.type,
      categoryId: command.categoryId!,
    );
  }

  Future<void> _commitWalletChange({
    required double amount,
    required String type,
    required int categoryId,
    DateTime? when,
    String? note,
  }) async {
    final labels = await DatabaseHelper.instance.getCategoryLabels();
    if (!mounted) return;
    final recorded = await DatabaseHelper.instance.recordWalletChange(
      amount: amount,
      type: type,
      categoryId: categoryId,
      createdAt: when,
      note: note,
    );
    if (recorded < 0) {
      final balance = await DatabaseHelper.instance.getCurrentBalance();
      final message = AppStrings.get(
        'cannot_withdraw_insufficient',
        params: {
          'amount': amount.toStringAsFixed(0),
          'balance': balance.toStringAsFixed(0),
        },
      );
      if (!mounted) return;
      _showFlowStatus(message);
      speakActionConfirmation(message);
      return;
    }

    final updatedBalance = await DatabaseHelper.instance.getCurrentBalance();
    final label = labels[categoryId] ?? AppStrings.get('category_general');
    final message = type == 'deposit'
        ? AppStrings.get(
            'tx_saved_success',
            params: {
              'amount': amount.toStringAsFixed(0),
              'number': '$categoryId',
              'label': label,
              'balance': updatedBalance.toStringAsFixed(0),
            },
          )
        : AppStrings.get(
            'tx_withdrew_success',
            params: {
              'amount': amount.toStringAsFixed(0),
              'number': '$categoryId',
              'label': label,
              'balance': updatedBalance.toStringAsFixed(0),
            },
          );
    await _loadSavingsData(announce: false, consumeCelebration: false);
    if (!mounted) return;
    _showFlowStatus(message);
    await _speakFeedback(message, interrupt: true);
    await _consumeGoalCelebration();
  }

  Future<void> _openManualEntry({
    String? type,
    double? amount,
    int? categoryId,
  }) async {
    if (!mounted) return;
    final labels = await DatabaseHelper.instance.getCategoryLabels();
    if (!mounted) return;

    final result = await Navigator.of(context).push<ManualEntryResult>(
      MaterialPageRoute(
        builder: (_) => ManualEntryScreen(
          initiallyDeposit: type != 'withdraw',
          categoryLabels: labels,
          initialAmount: amount,
          initialCategoryId: categoryId,
        ),
      ),
    );

    if (!mounted) return;
    if (result == null) {
      // ManualEntryScreen already announces cancel on its own leave path.
      return;
    }

    await _commitWalletChange(
      amount: result.amount,
      type: result.type,
      categoryId: result.categoryId,
      when: result.when,
      note: result.note,
    );
  }

  Future<void> _speakFeedback(
    String message, {
    bool interrupt = true,
    bool paced = false,
  }) async {
    final text = compactTtsMessage(message);
    final effectiveInterrupt =
        interrupt || TtsOpeningGuard.consumeUserInteractionInterrupt();
    if (text.isEmpty) return;

    if (TtsOpeningGuard.shouldSuppress(
      text: text,
      interrupt: effectiveInterrupt,
    )) {
      debugPrint('[VOICE][Savings] suppressed duplicate TTS: "$text"');
      return;
    }
    debugPrint('[VOICE][Savings] app responds="$text"');
    if (!isScreenReaderEnabled()) {
      if (!_isTtsReady || !_ttsEnabled) {
        try {
          await TtsService.instance.wakeEngine();
          _isTtsReady = TtsService.instance.isReady;
          _ttsEnabled = TtsService.instance.isEnabled;
        } catch (_) {}
        if (!_isTtsReady || !_ttsEnabled) {
          return;
        }
      }
    }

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
        paced: paced,
      );
      if (requestId != _speakRequestId) return;
      _lastSpokenMessage = text;
      _lastSpokenAt = DateTime.now();
    } catch (_) {
      TtsOpeningGuard.clear();
    }
  }

  Future<void> _loadSavingsData({
    bool announce = true,
    bool consumeCelebration = true,
  }) async {
    try {
      final db = DatabaseHelper.instance;
      final snapshot = await db.getWalletSnapshot();
      final transactions = await db.getTransactions();
      await db.evaluateAndNotifyGoalProgress();
      final current = await db.getCurrentGoal();
      final goalBalance = current == null
          ? 0.0
          : await db.progressBalanceForGoal(current);

      if (!mounted) return;
      setState(() {
        _balance = snapshot.balance;
        _income = snapshot.income;
        _expense = snapshot.expense;
        _activeGoal = current;
        _goalBalance = goalBalance;
        _transactions = transactions;
        _hasTransactions = transactions.isNotEmpty;
        _isLoading = false;
        if (transactions.isNotEmpty && _statusIsEmptyWallet) {
          _statusMessage = null;
          _statusIsEmptyWallet = false;
        }
      });

      if (_queuedFollowup == 'open_wallet_chat') {
        await _runQueuedFollowup();
      } else if (_queuedFollowup == 'read_balance' ||
          VoiceCommandParser.isCurrentBalanceAsk(widget.initialUtterance ?? '')) {
        _queuedFollowup = null;
        await _announceCurrentBalance();
      } else if (announce && !_hasSpokenOpening) {
        _hasSpokenOpening = true;
        if (!TtsOpeningGuard.shouldSkipScreenEntry()) {
          TtsOpeningGuard.markNavigationSpoken();
          TtsOpeningGuard.protectSpeech();
          await _speakFeedback(
            AppStrings.get('open_wallet'),
            interrupt: true,
            paced: false,
          );
        }
        await _announceCurrentBalance();
        if (current != null) {
          await _announceGoalProgress(interrupt: false);
        }
        await _announceZeroBalanceIfNeeded(snapshot.balance);
        if (consumeCelebration) await _consumeGoalCelebration();
      } else if (consumeCelebration) {
        await _consumeGoalCelebration();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _announceZeroBalanceIfNeeded(double balance) async {
    if (!mounted) return;

    if (balance > 0 || _hasTransactions) {
      _hasAnnouncedZeroBalance = false;
      return;
    }

    if (_hasAnnouncedZeroBalance) return;
    _hasAnnouncedZeroBalance = true;

    final message = AppStrings.get(
      'no_tx_balance',
      params: {'balance': balance.toStringAsFixed(0)},
    );
    _showFlowStatus(message, emptyWallet: true);
    await _speakFeedback(message);
  }

  Future<String> _announceCurrentBalance({bool interrupt = false}) async {
    final spoken = spokenInteger(_balance.round());
    final message = _hasTransactions
        ? AppStrings.get(
            'current_balance_amount',
            params: {'amount': spoken},
          )
        : AppStrings.get(
            'no_tx_balance',
            params: {'balance': spoken},
          );
    if (!mounted) return message;
    // Default: do not cut off an in-progress total when nothing new is happening.
    await _speakFeedback(message, interrupt: interrupt);
    return message;
  }

  void _showFlowStatus(String message, {bool emptyWallet = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusIsEmptyWallet = emptyWallet;
    });
  }

  String _spokenBalanceLabel() {
    final spoken = spokenInteger(_balance.abs().round());
    if (_balance < 0) {
      return AppStrings.get(
        'negative_amount_pesos',
        params: {'amount': spoken},
      );
    }
    return '$spoken ${AppStrings.get('currency_spoken')}';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(() async {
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
        }());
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
                  title: AppStrings.get('savings_title'),
                  onBack: () {
                    final navigator = Navigator.of(context);
                    unawaited(
                      leaveThenAnnounce(
                        message: AppStrings.get(
                          'going_back_to',
                          params: {'parent': AppStrings.get('dest_home')},
                        ),
                        beforeLeave: () {
                          TtsOpeningGuard.markSkipNextHomeWelcome();
                          TtsOpeningGuard.markNavigationSpoken();
                        },
                        leave: () =>
                            navigator.popUntil((route) => route.isFirst),
                      ),
                    );
                  },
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
                        _TotalBalanceCard(
                          balance: _balance,
                          spokenAmount: _spokenBalanceLabel(),
                          onAdd: () {
                            if (!isScreenReaderEnabled()) {
                              speakActionConfirmation(
                                AppStrings.get('manual_record_semantics'),
                              );
                            }
                            unawaited(_openManualEntry());
                          },
                        ),
                        const SizedBox(height: 12),
                        _IncomeExpenseRow(
                          income: _income,
                          expense: _expense,
                        ),
                        const SizedBox(height: 12),
                        _SavingsGoalCard(
                          goal: _activeGoal,
                          trackedBalance: _goalBalance,
                          onTap: () => unawaited(_openSavingsGoal()),
                        ),
                        if (_statusMessage != null &&
                            isScreenReaderEnabled()) ...[
                          const SizedBox(height: 16),
                          AppStatusBanner(message: _statusMessage!),
                        ],
                        const SizedBox(height: 16),
                        Semantics(
                          sortKey: const OrdinalSortKey(2.5),
                          button: true,
                          excludeSemantics: true,
                          label: a11yText(
                            AppStrings.get('history_button_semantics'),
                          ),
                          onTap: () => unawaited(_openTransactionHistory()),
                          child: AppActionRow(
                            title: AppStrings.get('tx_history'),
                            icon: Icons.history_rounded,
                            onTap: () => unawaited(_openTransactionHistory()),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Semantics(
                          sortKey: const OrdinalSortKey(3),
                          button: true,
                          excludeSemantics: true,
                          label: talkBackText(
                            AppStrings.get('ask_ai_semantics'),
                            hint: AppStrings.get('ask_ai_open_hint'),
                          ),
                          onTap: () => unawaited(_openWalletChat()),
                          child: AppActionRow(
                            title: AppStrings.get('ask_ai_label'),
                            icon: Icons.auto_awesome_rounded,
                            onTap: () => unawaited(_openWalletChat()),
                          ),
                        ),
                        if (_hasTransactions) ...[
                          const SizedBox(height: 28),
                          Center(
                            child: Semantics(
                              sortKey: const OrdinalSortKey(3.5),
                              button: true,
                              excludeSemantics: true,
                              label: a11yText(
                                AppStrings.get('tx_undo_last_a11y'),
                              ),
                              onTap: () =>
                                  unawaited(_undoLastTransaction()),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 420),
                                child: AppPrimaryButton(
                                  label: AppStrings.get('tx_undo_last'),
                                  icon: Icons.undo_rounded,
                                  onPressed: () =>
                                      unawaited(_undoLastTransaction()),
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (_isLoading)
                          Padding(
                            padding: const EdgeInsets.only(top: 18),
                            child: Center(
                              child: SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  semanticsLabel: AppStrings.get(
                                    'loading_savings',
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
            ],
          ),
        ),
        bottomNavigationBar: AppBottomChrome(
          onBack: () {
            final navigator = Navigator.of(context);
            unawaited(
              leaveThenAnnounce(
                message: AppStrings.get(
                  'going_back_to',
                  params: {'parent': AppStrings.get('dest_home')},
                ),
                beforeLeave: () {
                  TtsOpeningGuard.markSkipNextHomeWelcome();
                  TtsOpeningGuard.markNavigationSpoken();
                },
                leave: () => navigator.popUntil((route) => route.isFirst),
              ),
            );
          },
          onHome: () => unawaited(_leaveToHome()),
          onBackToTop: () => unawaited(_scrollToTop()),
          mic: _voiceCommandsEnabled
              ? Semantics(
                  sortKey: const OrdinalSortKey(6),
                  child: HoldToSpeakButton(
                    isActive: _isPushToTalkActive,
                    isEnabled: _voiceCommandsEnabled,
                    width: double.infinity,
                    onLongPressStart: (_) => unawaited(_startPushToTalk()),
                    onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
                    onLongPressCancel: () => unawaited(_stopPushToTalk()),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _TotalBalanceCard extends StatelessWidget {
  final double balance;
  final String spokenAmount;
  final VoidCallback onAdd;

  const _TotalBalanceCard({
    required this.balance,
    required this.spokenAmount,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    // Sighted UI: peso glyph + amount (e.g. ₱ 508). Speech uses [spokenAmount].
    final visibleAmount = balance >= 0
        ? '\u20b1 ${balance.toStringAsFixed(0)}'
        : '-\u20b1 ${balance.abs().toStringAsFixed(0)}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 20),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.heroShadow,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              sortKey: const OrdinalSortKey(2),
              header: true,
              excludeSemantics: true,
              label: talkBackText(
                AppStrings.get(
                  'savings_balance_semantics',
                  params: {'amount': spokenAmount},
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.get('total_savings'),
                    maxLines: 2,
                    overflow: TextOverflow.clip,
                    style: const TextStyle(
                      color: AppColors.onHeroMuted,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    visibleAmount,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Semantics(
            sortKey: const OrdinalSortKey(2.1),
            button: true,
            excludeSemantics: true,
            label: a11yText(AppStrings.get('manual_record_semantics')),
            onTap: onAdd,
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: onAdd,
                customBorder: const CircleBorder(),
                child: const SizedBox(
                  key: Key('savings_add_button'),
                  width: 64,
                  height: 64,
                  child: Icon(
                    Icons.add_rounded,
                    color: AppColors.navy,
                    size: 36,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _visiblePesos(double amount) {
  final rounded = amount.round();
  final sign = rounded < 0 ? '-' : '';
  return '$sign\u20b1 ${rounded.abs()}';
}

class _IncomeExpenseRow extends StatelessWidget {
  final double income;
  final double expense;

  const _IncomeExpenseRow({
    required this.income,
    required this.expense,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _MoneyStat(
            label: AppStrings.get('wallet_income'),
            amount: income,
            semanticsKey: 'wallet_income_semantics',
            sortKey: 2.2,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _MoneyStat(
            label: AppStrings.get('wallet_expense'),
            amount: expense,
            semanticsKey: 'wallet_expense_semantics',
            sortKey: 2.3,
          ),
        ),
      ],
    );
  }
}

class _MoneyStat extends StatelessWidget {
  final String label;
  final double amount;
  final String semanticsKey;
  final double sortKey;

  const _MoneyStat({
    required this.label,
    required this.amount,
    required this.semanticsKey,
    required this.sortKey,
  });

  @override
  Widget build(BuildContext context) {
    final spoken = spokenInteger(amount.round());
    return Semantics(
      sortKey: OrdinalSortKey(sortKey),
      excludeSemantics: true,
      label: talkBackText(
        AppStrings.get(semanticsKey, params: {'amount': spoken}),
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 92),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.cardBorder, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _visiblePesos(amount),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.onSurfaceBrand,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavingsGoalCard extends StatelessWidget {
  final SavingsGoal? goal;
  final double trackedBalance;
  final VoidCallback onTap;

  const _SavingsGoalCard({
    required this.goal,
    required this.trackedBalance,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = goal;
    final reached = primary?.isComplete == true;
    final progress = primary == null || primary.targetAmount <= 0
        ? 0.0
        : (trackedBalance / primary.targetAmount).clamp(0.0, 1.0);
    final percent = (progress * 100).round();
    final detail = primary == null
        ? '${AppStrings.get('wallet_goal_none')}. ${AppStrings.get('wallet_goal_none_hint')}'
        : reached
            ? AppStrings.get('wallet_goal_reached_tap')
            : AppStrings.get(
                'wallet_goal_active_summary',
                params: {
                  'title': primary.displayTitle,
                  'percent': '$percent',
                },
              );

    final accent = reached ? AppColors.success : AppColors.onSurfaceBrand;
    final fill = reached ? AppColors.successSoft : AppColors.surface;
    final border = reached ? AppColors.success : AppColors.cardBorder;

    return Semantics(
      sortKey: const OrdinalSortKey(2.4),
      button: true,
      excludeSemantics: true,
      label: talkBackText(
        AppStrings.get('wallet_goal_semantics', params: {'detail': detail}),
      ),
      onTap: onTap,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border, width: 2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: reached ? AppColors.success : AppColors.iconTile,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        reached
                            ? Icons.emoji_events_rounded
                            : Icons.flag_rounded,
                        color: reached
                            ? AppColors.onBrandFill
                            : AppColors.onSurfaceBrand,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        AppStrings.get('wallet_goal_title'),
                        style: TextStyle(
                          color: accent,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: accent,
                      size: 28,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  primary == null
                      ? AppStrings.get('wallet_goal_none')
                      : reached
                          ? AppStrings.get('wallet_goal_reached_badge')
                          : AppStrings.get(
                              'wallet_goal_of',
                              params: {
                                'current': _visiblePesos(trackedBalance),
                                'goal': _visiblePesos(primary.targetAmount),
                              },
                            ),
                  style: TextStyle(
                    color: reached ? AppColors.success : AppColors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  primary == null
                      ? AppStrings.get('wallet_goal_none_hint')
                      : reached
                          ? AppStrings.get('wallet_goal_reached_tap')
                          : '${AppStrings.get(primary.repeatPeriod.labelKey)} · ${AppStrings.get('wallet_goal_auto_track_hint')}',
                  style: TextStyle(
                    color: reached ? AppColors.success : AppColors.textMuted,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (primary != null) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 12,
                      backgroundColor: reached
                          ? AppColors.success.withValues(alpha: 0.22)
                          : AppColors.accentSoft,
                      color: accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
