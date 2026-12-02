import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:async';

import '../database/database_helper.dart';
import '../models/transaction_entry.dart';
import '../services/accessible_announce.dart';
import '../services/tts_message_helper.dart';
import '../services/tts_service.dart';
import '../services/global_voice_router.dart';
import '../services/voice_command_service.dart';
import '../services/voice_interaction_helper.dart';
import '../services/voice_screen_guide.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../widgets/app_chrome.dart';
import '../widgets/hold_to_speak_button.dart';
import '../widgets/responsive_content.dart';
import 'report_screen.dart';
import 'settings_screen.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  bool _isLoading = true;
  List<TransactionEntry> _transactions = const [];
  int? _selectedCategoryFilter;
  String? _selectedTimePeriod;
  int _recentReadOffset = 0;
  bool _awaitingHearMore = false;
  int _currentPage = 0;
  static const int _pageSize = 5;
  final VoiceCommandService _voice = VoiceCommandService();
  final FocusNode _headerFocusNode = FocusNode();
  final ScrollController _listScrollController = ScrollController();
  bool _isVoiceReady = false;
  bool _voiceCommandsEnabled = true;
  bool _isPushToTalkActive = false;
  bool _heardSpeechThisPress = false;
  bool _ttsEnabled = true;
  bool _isTtsReady = false;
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

  @override
  void initState() {
    super.initState();
    unawaited(_initializeVoice());
    unawaited(_initThenLoad());
  }

  Future<void> _initThenLoad() async {
    await _initializeTts();
    await _loadTransactions();
    if (mounted) {
      _headerFocusNode.requestFocus();
    }
    await _speakEntrySummary();
  }

  @override
  void dispose() {
    _headerFocusNode.dispose();
    _listScrollController.dispose();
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

  Future<void> _speakSummaryContents() async {
    if (_transactions.isEmpty) {
      await _speakFeedback(
        AppStrings.get('no_transactions_yet'),
        interrupt: true,
      );
      return;
    }

    final totalSaved = _transactions
        .where((tx) => tx.type == 'deposit')
        .fold<double>(0, (sum, tx) => sum + tx.amount);
    final totalWithdrawn = _transactions
        .where((tx) => tx.type == 'withdraw')
        .fold<double>(0, (sum, tx) => sum + tx.amount);
    final bal = totalSaved - totalWithdrawn;

    final parts = <String>[
      AppStrings.get('summary_intro'),
      AppStrings.get(
        'total_savings_is',
        params: {'amount': bal.toStringAsFixed(0)},
      ),
      AppStrings.get(
        'total_saved_withdrawn',
        params: {
          'saved': totalSaved.toStringAsFixed(0),
          'withdrawn': totalWithdrawn.toStringAsFixed(0),
        },
      ),
    ];

    parts.add(
      AppStrings.get(
        'last_transaction',
        params: {'transaction': _formatTransaction(_transactions.first)},
      ),
    );

    // Expense breakdown - descending (most first)
    final withdrawals = _transactions.where((tx) => tx.type == 'withdraw');
    if (withdrawals.isNotEmpty) {
      final totalW = withdrawals.fold<double>(0, (s, tx) => s + tx.amount);
      final perCat = <int, double>{};
      for (final tx in withdrawals) {
        perCat[tx.categoryId] = (perCat[tx.categoryId] ?? 0) + tx.amount;
      }
      final sorted = perCat.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final top = sorted.first;
      final topLabel =
          _categoryLabels[top.key] ?? AppStrings.get('category_general');
      final topPct = (top.value / totalW * 100).round();
      final breakdown = joinSpokenList(
        sorted.map((e) {
          final lbl =
              _categoryLabels[e.key] ?? AppStrings.get('category_general');
          final pct = (e.value / totalW * 100).round();
          return AppStrings.get(
            'category_percent',
            params: {'category': lbl, 'percent': '$pct'},
          );
        }),
      );
      parts.add(
        '${AppStrings.get('highest_expense', params: {'category': topLabel, 'percent': '$topPct'})} ${AppStrings.get('expense_breakdown_prefix', params: {'breakdown': breakdown})}',
      );
    } else if (totalSaved > 0) {
      parts.add(AppStrings.get('no_expenses_yet'));
    }

    await _speakFeedback(parts.join(' ... '), interrupt: false);
  }

  /// Single short sentence spoken when the screen opens. Detail is available
  /// on demand through the "read page" button and the voice commands.
  Future<void> _speakEntrySummary() async {
    if (TtsOpeningGuard.shouldSkipScreenEntry()) return;
    TtsOpeningGuard.markNavigationSpoken();
    TtsOpeningGuard.protectSpeech();
    await _speakFeedback(AppStrings.get('open_history'), interrupt: true);
    if (_transactions.isEmpty) {
      await _speakFeedback(AppStrings.get('tx_entry_empty'), interrupt: false);
      return;
    }

    final filtered = _filteredTransactions;
    final balance = _sumOf(filtered, 'deposit') - _sumOf(filtered, 'withdraw');
    await _speakFeedback(
      AppStrings.get(
        'tx_entry_summary',
        params: {
          'count': '${filtered.length}',
          'amount': balance.toStringAsFixed(0),
        },
      ),
      interrupt: false,
    );
  }

  double _sumOf(List<TransactionEntry> items, String type) => items
      .where((tx) => tx.type == type)
      .fold<double>(0, (sum, tx) => sum + tx.amount);

  Future<void> _speakTransactionListInfo() async {
    final filtered = _filteredTransactions;
    if (_transactions.isEmpty) {
      await _speakFeedback(
        AppStrings.get('empty_transactions'),
        interrupt: true,
      );
      return;
    }
    if (filtered.isEmpty) {
      await _speakFeedback(
        '${AppStrings.get('tx_history')}. ${AppStrings.get('no_transactions_period')}',
      );
      return;
    }

    final periodLabel = _spokenPeriodLabel();

    final totalSaved = filtered
        .where((tx) => tx.type == 'deposit')
        .fold<double>(0, (s, tx) => s + tx.amount);
    final totalWithdrawn = filtered
        .where((tx) => tx.type == 'withdraw')
        .fold<double>(0, (s, tx) => s + tx.amount);

    final parts = <String>[
      AppStrings.get(
        'transaction_history_for',
        params: {'period': periodLabel},
      ),
      AppStrings.get('n_transactions', params: {'count': '${filtered.length}'}),
      AppStrings.get(
        'total_saved_withdrawn',
        params: {
          'saved': totalSaved.toStringAsFixed(0),
          'withdrawn': totalWithdrawn.toStringAsFixed(0),
        },
      ),
    ];

    await _speakFeedback(parts.join(' ... '));
  }

  String _spokenPeriodLabel() {
    return _labelForPeriod(_selectedTimePeriod);
  }

  String _labelForPeriod(String? period) {
    switch (period) {
      case 'daily':
        return AppStrings.get('period_today');
      case 'yesterday':
        return AppStrings.get('period_yesterday');
      case 'weekly':
        return AppStrings.get('period_this_week');
      case 'last_week':
        return AppStrings.get('period_last_week');
      case 'monthly':
        return AppStrings.get('period_this_month');
      case 'last_month':
        return AppStrings.get('period_last_month');
      case 'yearly':
        return AppStrings.get('period_this_year');
      case 'last_year':
        return AppStrings.get('period_last_year');
      default:
        return AppStrings.get('period_all_time');
    }
  }

  Future<void> _speakTimePeriodSummary(String label) async {
    final filtered = _filteredTransactions;
    if (filtered.isEmpty) {
      await _speakFeedback(
        '$label. ${AppStrings.get('no_transactions_period')}',
      );
      return;
    }

    await _speakFeedback(
      AppStrings.get(
        'tx_filter_applied',
        params: {'label': label, 'count': '${filtered.length}'},
      ),
    );
  }

  /// Short confirmation spoken automatically after a page change.
  Future<void> _speakPageContents(List<TransactionEntry> filtered) async {
    final totalPages = filtered.isEmpty
        ? 1
        : (filtered.length / _pageSize).ceil();
    final pageItems = filtered
        .skip(_currentPage * _pageSize)
        .take(_pageSize)
        .toList();

    await _speakFeedback(
      AppStrings.get(
        'tx_page_changed',
        params: {
          'page': '${_currentPage + 1}',
          'totalPages': '$totalPages',
          'count': '${pageItems.length}',
        },
      ),
    );
  }

  /// Reads out every transaction on the current page. Only triggered by an
  /// explicit request (the read page button or a voice command).
  Future<void> _speakPageItems(List<TransactionEntry> filtered) async {
    if (filtered.isEmpty) {
      await _speakFeedback(AppStrings.get('no_transactions_filters'));
      return;
    }

    final totalPages = (filtered.length / _pageSize).ceil();
    final pageStart = _currentPage * _pageSize;
    final pageItems = filtered.skip(pageStart).take(_pageSize).toList();
    final itemStart = pageStart + 1;
    final itemEnd = pageStart + pageItems.length;

    final parts = <String>[
      '${AppStrings.get('pagination_info', params: {'page': '${_currentPage + 1}', 'totalPages': '$totalPages'})} ${AppStrings.get('showing_items', params: {'start': '$itemStart', 'end': '$itemEnd'})}.',
    ];
    for (final tx in pageItems) {
      parts.add(_formatTransaction(tx));
    }
    if (_currentPage + 1 >= totalPages) {
      parts.add(AppStrings.get('end_of_transactions'));
    } else {
      parts.add(AppStrings.get('more_on_next_page'));
    }
    await _speakFeedback(parts.join(' ... '), interrupt: true);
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

  Future<void> _startPushToTalk({bool skipListeningPrompt = false}) async {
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
      skipListeningPrompt: skipListeningPrompt,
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

  Future<void> _stopPushToTalk({bool withDelay = false}) async {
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
      onResetHeardSpeech: () {
        _heardSpeechThisPress = false;
      },
    );
  }

  Future<void> _speakCategoryBalance(String heard) async {
    final reverseLookup = <String, int>{};
    for (final entry in _categoryLabels.entries) {
      reverseLookup[entry.value.toLowerCase()] = entry.key;
    }

    int? matchedId;
    for (final entry in reverseLookup.entries) {
      if (heard.contains(entry.key)) {
        matchedId = entry.value;
        break;
      }
    }

    if (matchedId == null) {
      await _speakFeedback(
        '${AppStrings.get('category_not_identified')} ${AppStrings.get('category_balance_hint')}',
      );
      return;
    }

    final balance = await DatabaseHelper.instance.getBalanceByCategory(
      matchedId,
    );
    final label =
        _categoryLabels[matchedId] ?? AppStrings.get('category_general');
    final hasTransactions = _transactions.any(
      (tx) => tx.categoryId == matchedId,
    );
    if (!hasTransactions) {
      await _speakFeedback(
        AppStrings.get('no_category_transactions', params: {'category': label}),
      );
    } else {
      await _speakFeedback(
        AppStrings.get(
          'category_balance_amount',
          params: {'category': label, 'amount': balance.toStringAsFixed(0)},
        ),
      );
    }
  }

  Future<void> _speakSpendingBreakdown() async {
    if (_transactions.isEmpty) {
      await _speakFeedback(AppStrings.get('no_transactions_yet'));
      return;
    }

    final withdrawals = _transactions.where((tx) => tx.type == 'withdraw');
    if (withdrawals.isEmpty) {
      await _speakFeedback(AppStrings.get('no_expenses_yet'));
      return;
    }

    final totalWithdrawals = withdrawals.fold<double>(
      0,
      (sum, tx) => sum + tx.amount,
    );
    final perCategory = <int, double>{};
    for (final tx in withdrawals) {
      perCategory[tx.categoryId] =
          (perCategory[tx.categoryId] ?? 0) + tx.amount;
    }

    final sorted = perCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final parts = joinSpokenList(
      sorted.map((entry) {
        final label =
            _categoryLabels[entry.key] ?? AppStrings.get('category_general');
        final pct = (entry.value / totalWithdrawals * 100).round();
        return AppStrings.get(
          'category_percent',
          params: {'category': label, 'percent': '$pct'},
        );
      }),
    );

    final top = sorted.first;
    final topLabel =
        _categoryLabels[top.key] ?? AppStrings.get('category_general');
    final topPct = (top.value / totalWithdrawals * 100).round();
    await _speakFeedback(
      '${AppStrings.get('highest_expense', params: {'category': topLabel, 'percent': '$topPct'})} ${AppStrings.get('spending_breakdown_prefix', params: {'breakdown': parts})}',
    );
  }

  void _applyTimePeriodFilter(String? period) {
    if (mounted) {
      setState(() {
        _selectedTimePeriod = period;
        _currentPage = 0;
      });
    }
  }

  bool get _hasActiveFilters =>
      _selectedTimePeriod != null || _selectedCategoryFilter != null;

  Future<void> _resetHistoryFilters({bool speak = true}) async {
    if (mounted) {
      setState(() {
        _selectedTimePeriod = null;
        _selectedCategoryFilter = null;
        _currentPage = 0;
      });
    }
    if (speak) {
      await _speakTimePeriodSummary(AppStrings.get('filters_cleared'));
    }
  }

  Future<void> _applyVoiceHistoryFilters({
    String? period,
    int? categoryId,
    required bool readItems,
    bool clearUnspecified = false,
  }) async {
    if (mounted) {
      setState(() {
        if (period != null) {
          _selectedTimePeriod = period;
        } else if (clearUnspecified) {
          _selectedTimePeriod = null;
        }
        if (categoryId != null) {
          _selectedCategoryFilter = categoryId;
        } else if (clearUnspecified) {
          _selectedCategoryFilter = null;
        }
        _currentPage = 0;
      });
    }
    if (readItems) {
      await _speakPageItems(_filteredTransactions);
      return;
    }
    final parts = <String>[];
    if (_selectedTimePeriod != null) {
      parts.add(
        AppStrings.get(
          'showing_period_transactions',
          params: {'period': _labelForPeriod(_selectedTimePeriod)},
        ),
      );
    }
    if (_selectedCategoryFilter != null) {
      final label =
          _categoryLabels[_selectedCategoryFilter!] ??
          AppStrings.get('category_general');
      parts.add(
        AppStrings.get(
          'showing_category_transactions',
          params: {'category': label},
        ),
      );
    }
    await _speakTimePeriodSummary(
      parts.isEmpty ? AppStrings.get('filters_cleared') : parts.join('. '),
    );
  }

  Future<void> _voiceGoToNextPage(String heard) async {
    final filtered = _filteredTransactions;
    if (filtered.isEmpty) {
      await _speakFeedback(AppStrings.get('empty_transactions'));
      return;
    }
    final totalPages = (filtered.length / _pageSize).ceil();
    if (_currentPage + 1 >= totalPages) {
      await _speakFeedback(AppStrings.get('already_on_last_page'));
      return;
    }
    if (mounted) {
      setState(() {
        _currentPage++;
      });
    }
    if (RegExp(r'\b(basahin|read)\b').hasMatch(heard)) {
      await _speakPageItems(filtered);
    } else {
      await _speakPageContents(filtered);
    }
  }

  Future<void> _voiceGoToPreviousPage(String heard) async {
    final filtered = _filteredTransactions;
    if (filtered.isEmpty) {
      await _speakFeedback(AppStrings.get('empty_transactions'));
      return;
    }
    if (_currentPage <= 0) {
      await _speakFeedback(AppStrings.get('already_on_first_page'));
      return;
    }
    if (mounted) {
      setState(() {
        _currentPage--;
      });
    }
    if (RegExp(r'\b(basahin|read)\b').hasMatch(heard)) {
      await _speakPageItems(filtered);
    } else {
      await _speakPageContents(filtered);
    }
  }

  List<TransactionEntry> get _filteredTransactions {
    var result = _transactions;

    if (_selectedTimePeriod != null) {
      final now = DateTime.now();
      late DateTime start;
      late DateTime end;
      switch (_selectedTimePeriod!) {
        case 'daily':
          start = DateTime(now.year, now.month, now.day);
          end = DateTime(now.year, now.month, now.day, 23, 59, 59);
        case 'yesterday':
          final y = now.subtract(const Duration(days: 1));
          start = DateTime(y.year, y.month, y.day);
          end = DateTime(y.year, y.month, y.day, 23, 59, 59);
        case 'weekly':
          final weekStart = now.subtract(Duration(days: now.weekday - 1));
          start = DateTime(weekStart.year, weekStart.month, weekStart.day);
          end = DateTime(now.year, now.month, now.day, 23, 59, 59);
        case 'last_week':
          final thisWeekStart = now.subtract(Duration(days: now.weekday - 1));
          final lastWeekStart = thisWeekStart.subtract(const Duration(days: 7));
          start = DateTime(
            lastWeekStart.year,
            lastWeekStart.month,
            lastWeekStart.day,
          );
          end = DateTime(
            thisWeekStart.year,
            thisWeekStart.month,
            thisWeekStart.day,
          ).subtract(const Duration(seconds: 1));
        case 'monthly':
          start = DateTime(now.year, now.month);
          end = DateTime(
            now.year,
            now.month + 1,
          ).subtract(const Duration(seconds: 1));
        case 'last_month':
          start = DateTime(now.year, now.month - 1);
          end = DateTime(
            now.year,
            now.month,
          ).subtract(const Duration(seconds: 1));
        case 'yearly':
          start = DateTime(now.year);
          end = DateTime(now.year + 1).subtract(const Duration(seconds: 1));
        case 'last_year':
          start = DateTime(now.year - 1);
          end = DateTime(now.year).subtract(const Duration(seconds: 1));
        default:
          start = DateTime(2000);
          end = DateTime(2100);
      }
      result = result
          .where(
            (tx) =>
                (tx.createdAt.isAfter(start) ||
                    tx.createdAt.isAtSameMomentAs(start)) &&
                (tx.createdAt.isBefore(end) ||
                    tx.createdAt.isAtSameMomentAs(end)),
          )
          .toList();
    }

    if (_selectedCategoryFilter != null) {
      result = result
          .where((tx) => tx.categoryId == _selectedCategoryFilter)
          .toList();
    }

    return result;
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
        if (heard.isEmpty) {
          if (result.finalResult && !_isPushToTalkActive) {
            handled = true;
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

        if (result.finalResult &&
            (VoiceCommandParser.isHelpCommand(heard) ||
                VoiceScreenGuide.isOrientationAsk(heard))) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'help',
            () => _speakFeedback(VoiceScreenGuide.help('history')),
          );
          return;
        }

        if (result.finalResult &&
            RegExp(
              r'^(undo|i-?undo|burahin ang huli|undo last|undo that|alisin ang huli)$',
              caseSensitive: false,
            ).hasMatch(heard.trim())) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'undo_last', () async {
            final latest = await DatabaseHelper.instance.getLatestTransaction();
            if (latest == null) {
              await _speakFeedback(AppStrings.get('tx_undo_none'));
              return;
            }
            final category =
                _categoryLabels[latest.categoryId] ??
                AppStrings.get('category_general');
            final spoken = latest.type == 'withdraw'
                ? AppStrings.get(
                    'tx_withdraw_spoken',
                    params: {
                      'amount': _spokenPesos(latest.amount),
                      'category': category,
                    },
                  )
                : AppStrings.get(
                    'tx_deposit_spoken',
                    params: {
                      'amount': _spokenPesos(latest.amount),
                      'category': category,
                    },
                  );
            await _confirmDeleteTransaction(latest, spoken);
          });
          return;
        }

        if (result.finalResult &&
            VoiceCommandParser.isHistoryTimeFilterHelpCommand(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'history_time_filter_help',
            () => _speakFeedback(AppStrings.get('transactions_help_tts')),
          );
          return;
        }

        if (result.finalResult &&
            VoiceCommandParser.isHistoryNextPageCommand(heard) &&
            !RegExp(r'\b(bumalik|go back)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'next_page',
            () => _voiceGoToNextPage(heard),
          );
          return;
        }

        if (result.finalResult &&
            VoiceCommandParser.isHistoryPreviousPageCommand(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'previous_page',
            () => _voiceGoToPreviousPage(heard),
          );
          return;
        }

        if (result.finalResult &&
            VoiceCommandParser.isHistoryClearFiltersCommand(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'clear_filter',
            () => _resetHistoryFilters(),
          );
          return;
        }

        if (result.finalResult &&
            VoiceCommandParser.isGoBackCommand(heard) &&
            _currentPage > 0) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'previous_page',
            () => _voiceGoToPreviousPage(heard),
          );
          return;
        }

        if (_awaitingHearMore &&
            result.finalResult &&
            RegExp(r'\b(yes|more|continue|next|read more)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'hear_more', () async {
            _awaitingHearMore = false;
            await _speakRecentTransactions(continueFromOffset: true);
          });
          return;
        }

        if (_awaitingHearMore &&
            result.finalResult &&
            RegExp(r'\b(no|stop|enough|done)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'stop_reading', () async {
            _awaitingHearMore = false;
            _recentReadOffset = 0;
            await _speakFeedback(AppStrings.get('okay_ack'));
          });
          return;
        }

        if (result.finalResult &&
            RegExp(
              r'\b(balance\s+(?:for|in|of)\s+\w+|how much.*(?:in|for)\s+\w+)\b',
            ).hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'category_balance',
            () => _speakCategoryBalance(heard),
          );
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(spending breakdown|breakdown)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'breakdown',
            () => _speakSpendingBreakdown(),
          );
          return;
        }

        // History-local actions before global/Groq so "last transaction" /
        // "read current page" are not answered with "already on history".
        if (result.finalResult) {
          final periodMatch = VoiceCommandParser.parseHistoryTimePeriod(heard);
          final categoryMatch = VoiceCommandParser.parseHistoryCategoryFilter(
            heard,
            _categoryLabels,
          );
          final clearFilters = VoiceCommandParser.isHistoryClearFiltersCommand(
            heard,
          );
          if (VoiceCommandParser.isUnknownHistoryCategoryAsk(
            heard,
            _categoryLabels,
          )) {
            handled = true;
            await _finishLocalVoiceCommand(
              heard,
              'history_unknown_category',
              () => _speakFeedback(AppStrings.get('history_unknown_category')),
            );
            return;
          }
          if (periodMatch != null || categoryMatch != null) {
            final readItems = VoiceCommandParser.isHistoryReadListCommand(
              heard,
            );
            handled = true;
            await _finishLocalVoiceCommand(
              heard,
              readItems ? 'history_read_filter' : 'history_filter',
              () => _applyVoiceHistoryFilters(
                period: periodMatch,
                categoryId: categoryMatch,
                readItems: readItems,
                clearUnspecified: clearFilters,
              ),
            );
            return;
          }
          if (clearFilters) {
            handled = true;
            await _finishLocalVoiceCommand(
              heard,
              'clear_filter',
              () => _resetHistoryFilters(),
            );
            return;
          }
        }

        if (result.finalResult &&
            VoiceCommandParser.isHistoryLastTransactionAsk(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'last_transaction', () async {
            if (_transactions.isEmpty) {
              await _speakFeedback(AppStrings.get('empty_transactions'));
            } else {
              await _speakFeedback(
                AppStrings.get(
                  'last_transaction',
                  params: {
                    'transaction': _formatTransaction(_transactions.first),
                  },
                ),
              );
            }
          });
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(last expense|latest expense)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'last_expense', () async {
            final withdrawals = _transactions.where(
              (tx) => tx.type == 'withdraw',
            );
            if (withdrawals.isEmpty) {
              await _speakFeedback(AppStrings.get('no_expenses_yet'));
            } else {
              await _speakFeedback(
                AppStrings.get(
                  'last_expense',
                  params: {
                    'transaction': _formatTransaction(withdrawals.first),
                  },
                ),
              );
            }
          });
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(latest expense|latest withdrawal)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'latest_expense', () async {
            final expenses = _transactions
                .where((t) => t.type == 'withdraw')
                .toList();
            if (expenses.isEmpty) {
              await _speakFeedback(AppStrings.get('no_expenses_yet'));
            } else {
              await _speakFeedback(
                AppStrings.get(
                  'latest_expense',
                  params: {'transaction': _formatTransaction(expenses.first)},
                ),
              );
            }
          });
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(recent|latest)\b').hasMatch(heard) &&
            !RegExp(
              r'\b(latest expense|latest withdrawal|last transaction)\b',
            ).hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'recent', () async {
            if (_transactions.isEmpty) {
              await _speakFeedback(AppStrings.get('empty_transactions'));
            } else {
              await _speakRecentTransactions();
            }
          });
          return;
        }

        if (result.finalResult &&
            VoiceCommandParser.isHistoryReadPageCommand(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'read_page',
            () => _speakPageItems(_filteredTransactions),
          );
          return;
        }

        if (result.finalResult &&
            RegExp(r'^(repeat|ulit|ulitin|again|repeat po)$').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'repeat',
            () => _speakEntrySummary(),
          );
          return;
        }

        if (result.finalResult &&
            RegExp(r'^(cancel|kanselahin|kansela)$').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'cancel',
            () => _speakFeedback(AppStrings.get('okay_ack')),
          );
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(read all|full history)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'read_all',
            () => _speakFullHistory(),
          );
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(most spent|top spending)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'most_spent',
            () => _speakMostSpentCategory(),
          );
          return;
        }

        if (await handleGlobalVoiceCommand(
          context,
          heard,
          isFinalResult: result.finalResult,
        )) {
          handled = true;
          unawaited(_stopPushToTalk());
          return;
        }

        final navigation = VoiceCommandParser.parseNavigationCommand(heard);
        if (result.finalResult && navigation != null && navigation.exitApp) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'exit', () async {
            await _speakFeedback(
              AppStrings.get('exiting_app'),
              interrupt: true,
            );
            await SystemNavigator.pop();
          });
          return;
        }

        if (result.finalResult && VoiceCommandParser.isSettingsCommand(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'settings', () async {
            final navigator = Navigator.of(context);
            final message = AppStrings.get(
              'opening_screen',
              params: {'screen': AppStrings.get('settings')},
            );
            // Prevent SettingsScreen from repeating the same opening line.
            TtsOpeningGuard.beginIfOpening(message);
            await _speakFeedback(message, interrupt: true);
            if (!mounted) return;
            navigator.push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            );
          });
          return;
        }

        if (result.finalResult && VoiceCommandParser.isHomeCommand(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'home', () async {
            final navigator = Navigator.of(context);
            await _speakFeedback(
              AppStrings.get(
                'going_back_to',
                params: {'parent': AppStrings.get('dest_home')},
              ),
              interrupt: true,
            );
            TtsOpeningGuard.markSkipNextHomeWelcome();
            TtsOpeningGuard.markNavigationSpoken();
            if (!mounted) return;
            navigator.popUntil((route) => route.isFirst);
          });
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(total deposits|total saved)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'total_deposits', () async {
            final totalSaved = _transactions
                .where((tx) => tx.type == 'deposit')
                .fold<double>(0, (sum, tx) => sum + tx.amount);
            await _speakFeedback(
              AppStrings.get(
                'total_saved_amount',
                params: {'amount': totalSaved.toStringAsFixed(0)},
              ),
            );
          });
          return;
        }

        if (result.finalResult &&
            RegExp(
              r'\b(total withdrawals|total withdrawn)\b',
            ).hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'total_withdrawals', () async {
            final totalWithdrawals = _transactions
                .where((tx) => tx.type == 'withdraw')
                .fold<double>(0, (sum, tx) => sum + tx.amount);
            await _speakFeedback(
              AppStrings.get(
                'total_withdrawn_amount',
                params: {'amount': totalWithdrawals.toStringAsFixed(0)},
              ),
            );
          });
          return;
        }

        if (result.finalResult &&
            RegExp(
              r'\b(read balance|current balance|balance|total balance|total saving|total savings|total)\b',
            ).hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'balance', () async {
            final currentBalance = await DatabaseHelper.instance
                .getCurrentBalance();
            await _speakFeedback(
              AppStrings.get(
                'current_balance_amount',
                params: {'amount': currentBalance.toStringAsFixed(0)},
              ),
            );
          });
          return;
        }

        if (result.finalResult &&
            RegExp(
              r'\b(category totals|totals per category)\b',
            ).hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'category_totals',
            () => _speakCategoryTotals(),
          );
          return;
        }

        if (result.finalResult && RegExp(r'\b(summary)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'summary',
            () => _speakSummaryContents(),
          );
          return;
        }

        if (result.finalResult &&
            RegExp(
              r'\b(transaction\s*history|history|listahan)\b',
            ).hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'history',
            () => _speakTransactionListInfo(),
          );
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(home|main menu|menu)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'home', () async {
            await handleGlobalNavDestination(context, 'home');
          });
          return;
        }

        if (result.finalResult &&
            RegExp(r'\b(back|return|bumalik)\b').hasMatch(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(heard, 'back', () async {
            await leaveThenAnnounce(
              message: AppStrings.get(
                'going_back_to',
                params: {'parent': AppStrings.get('dest_savings')},
              ),
              beforeLeave: TtsOpeningGuard.markNavigationSpoken,
              leave: () {
                if (mounted) Navigator.of(context).pop();
              },
            );
          });
          return;
        }

        if (result.finalResult &&
            VoiceCommandParser.parseReportCommand(heard)) {
          handled = true;
          await _finishLocalVoiceCommand(
            heard,
            'report',
            () => _openReportScreen(heard),
          );
          return;
        }

        if (!result.finalResult) return;
        handled = true;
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

  String _relativeDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return AppStrings.get('filter_today');
    if (diff == 1) return AppStrings.get('filter_yesterday');
    return _formatDateOnly(date);
  }

  String _formatTransaction(TransactionEntry tx) {
    final category =
        _categoryLabels[tx.categoryId] ?? AppStrings.get('category_general');
    final amount = _spokenPesos(tx.amount);
    final spoken = tx.type == 'deposit'
        ? AppStrings.get(
            'tx_deposit_spoken',
            params: {'amount': amount, 'category': category},
          )
        : AppStrings.get(
            'tx_withdraw_spoken',
            params: {'amount': amount, 'category': category},
          );
    final relDate = _relativeDate(tx.createdAt);
    final time = _formatTimeOnly(tx.createdAt);
    return AppStrings.get(
      'date_at_time',
      params: {'date': relDate, 'time': time, 'spoken': spoken},
    );
  }

  Future<void> _speakRecentTransactions({
    bool continueFromOffset = false,
  }) async {
    if (_transactions.isEmpty) {
      await _speakFeedback(AppStrings.get('no_transactions_to_read'));
      return;
    }

    final limit = await DatabaseHelper.instance.getTransactionReadoutLimit();
    final offset = continueFromOffset ? _recentReadOffset : 0;
    if (!continueFromOffset) _recentReadOffset = 0;

    final remaining = _transactions.skip(offset).take(limit).toList();
    if (remaining.isEmpty) {
      await _speakFeedback(AppStrings.get('no_more_transactions'));
      _recentReadOffset = 0;
      _awaitingHearMore = false;
      return;
    }

    final message = remaining.map(_formatTransaction).join('. ');
    await _speakFeedback(
      AppStrings.get(
        'recent_transactions_prefix',
        params: {'message': message},
      ),
    );

    _recentReadOffset = offset + remaining.length;
    if (_recentReadOffset < _transactions.length) {
      _awaitingHearMore = true;
      await _speakFeedback(AppStrings.get('hear_more_prompt'));
    } else {
      _awaitingHearMore = false;
      _recentReadOffset = 0;
    }
  }

  Future<void> _speakFullHistory() async {
    if (_transactions.isEmpty) {
      await _speakFeedback(AppStrings.get('no_transactions_yet'));
      return;
    }

    final entries = _transactions.take(10).toList();
    final prefix = _transactions.length > 10
        ? AppStrings.get('reading_latest_10')
        : AppStrings.get('reading_all_transactions');
    final message = entries
        .map((tx) {
          final category =
              _categoryLabels[tx.categoryId] ??
              AppStrings.get('category_general');
          final amount = _spokenPesos(tx.amount);
          final spoken = tx.type == 'deposit'
              ? AppStrings.get(
                  'tx_deposit_spoken',
                  params: {'amount': amount, 'category': category},
                )
              : AppStrings.get(
                  'tx_withdraw_spoken',
                  params: {'amount': amount, 'category': category},
                );
          final date = _formatDateOnly(tx.createdAt);
          return AppStrings.get(
            'spoken_on_date',
            params: {'spoken': spoken, 'date': date},
          );
        })
        .join('. ');

    await _speakFeedback('$prefix $message.');
  }

  Future<void> _speakMostSpentCategory() async {
    final withdrawals = _transactions
        .where((tx) => tx.type == 'withdraw')
        .toList();
    if (withdrawals.isEmpty) {
      await _speakFeedback(AppStrings.get('no_spending_data'));
      return;
    }

    final totals = <int, double>{};
    double totalWithdraw = 0;
    for (final tx in withdrawals) {
      totalWithdraw += tx.amount;
      totals[tx.categoryId] = (totals[tx.categoryId] ?? 0) + tx.amount;
    }

    final top = totals.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final label =
        _categoryLabels[top.key] ?? AppStrings.get('category_general');
    final percent = totalWithdraw > 0 ? (top.value / totalWithdraw) * 100 : 0;
    await _speakFeedback(
      AppStrings.get(
        'highest_expense',
        params: {'category': label, 'percent': percent.toStringAsFixed(1)},
      ),
    );
  }

  Future<void> _speakCategoryTotals() async {
    final totals = await DatabaseHelper.instance.getCategoryTotals();
    if (totals.isEmpty) {
      await _speakFeedback(AppStrings.get('no_transaction_totals'));
      return;
    }

    final ordered = totals.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final message = ordered
        .map((entry) {
          final name =
              _categoryLabels[entry.key] ?? AppStrings.get('category_general');
          return '$name ${entry.value.toStringAsFixed(0)} pesos';
        })
        .join('. ');

    await _speakFeedback(
      AppStrings.get('category_totals_prefix', params: {'message': message}),
    );
  }

  Future<void> _openReportScreen([String? heard]) async {
    if (!mounted) return;
    await ReportScreen.openFromVoice(
      context,
      sourceScreen: 'Savings',
      utterance: heard,
    );
  }

  Future<void> _requestGoBack() async {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    await leaveThenAnnounce(
      message: AppStrings.get(
        'going_back_to',
        params: {'parent': AppStrings.get('dest_savings')},
      ),
      leave: navigator.pop,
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
      controller: _listScrollController,
      headerFocus: _headerFocusNode,
      context: context,
    );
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

  Future<void> _loadTransactions() async {
    try {
      final txs = await DatabaseHelper.instance.getTransactions();
      final labels = await DatabaseHelper.instance.getCategoryLabels();
      if (!mounted) return;
      setState(() {
        _transactions = txs;
        _categoryLabels = labels.isEmpty ? _categoryLabels : labels;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    }
  }

  String _formatDateOnly(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  /// Converts a date to a conversational string such as "May 18, 2026".
  String _formatConversationalDate(DateTime date) {
    return formatConversationalDate(date);
  }

  String _formatTimeOnly(DateTime date) {
    final hour12 = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';
    return '${hour12.toString().padLeft(2, '0')}:$minute $period';
  }

  // ---------------------------------------------------------------------------
  // Filter options
  // ---------------------------------------------------------------------------

  List<_FilterOption<String?>> _periodOptions() => <_FilterOption<String?>>[
    _FilterOption<String?>(null, AppStrings.get('filter_all_time')),
    _FilterOption<String?>('daily', AppStrings.get('filter_today')),
    _FilterOption<String?>('yesterday', AppStrings.get('filter_yesterday')),
    _FilterOption<String?>('weekly', AppStrings.get('filter_this_week')),
    _FilterOption<String?>('last_week', AppStrings.get('filter_last_week')),
    _FilterOption<String?>('monthly', AppStrings.get('filter_this_month')),
    _FilterOption<String?>('last_month', AppStrings.get('filter_last_month')),
    _FilterOption<String?>('yearly', AppStrings.get('filter_this_year')),
    _FilterOption<String?>('last_year', AppStrings.get('filter_last_year')),
  ];

  List<_FilterOption<int?>> _categoryOptions() => <_FilterOption<int?>>[
    _FilterOption<int?>(null, AppStrings.get('filter_all_categories')),
    ..._categoryLabels.entries.map(
      (entry) => _FilterOption<int?>(entry.key, entry.value),
    ),
  ];

  String get _periodDisplayLabel {
    for (final option in _periodOptions()) {
      if (option.value == _selectedTimePeriod) return option.label;
    }
    return AppStrings.get('filter_all_time');
  }

  String get _categoryDisplayLabel {
    final selected = _selectedCategoryFilter;
    if (selected == null) return AppStrings.get('filter_all_categories');
    return _categoryLabels[selected] ?? AppStrings.get('category_general');
  }

  Future<_FilterOption<T>?> _showFilterPicker<T>({
    required String title,
    required String openCue,
    required List<_FilterOption<T>> options,
    required T selectedValue,
  }) {
    final choices = joinSpokenList(options.map((o) => o.label));
    final speech = choices.isEmpty
        ? openCue
        : '$openCue ${AppStrings.get('picker_choices', params: {'list': choices})}';
    unawaited(_speakFeedback(speech, interrupt: true));
    return showAppModalSheet<_FilterOption<T>>(
      context: context,
      isScrollControlled: true,
      semanticLabel: title,
      builder: (_) => _FilterPickerSheet<T>(
        title: title,
        options: options,
        selectedValue: selectedValue,
      ),
    );
  }

  Future<void> _openPeriodPicker() async {
    final options = _periodOptions();
    final picked = await _showFilterPicker<String?>(
      title: AppStrings.get('tx_pick_period_title'),
      openCue: AppStrings.get('open_period'),
      options: options,
      selectedValue: _selectedTimePeriod,
    );
    if (!mounted) return;
    if (picked == null) {
      await _speakFeedback(AppStrings.get('filter_unchanged'), interrupt: true);
      return;
    }

    _applyTimePeriodFilter(picked.value);
    await _speakFeedback(
      AppStrings.get('period_set_to', params: {'label': picked.label}),
      interrupt: true,
    );
    await _speakTimePeriodSummary(picked.label);
  }

  Future<void> _openCategoryPicker() async {
    final options = _categoryOptions();
    final picked = await _showFilterPicker<int?>(
      title: AppStrings.get('tx_pick_category_title'),
      openCue: AppStrings.get('open_category_filter'),
      options: options,
      selectedValue: _selectedCategoryFilter,
    );
    if (!mounted) return;
    if (picked == null) {
      await _speakFeedback(AppStrings.get('filter_unchanged'), interrupt: true);
      return;
    }

    setState(() {
      _selectedCategoryFilter = picked.value;
      _currentPage = 0;
    });
    await _speakFeedback(
      AppStrings.get('category_set_to', params: {'label': picked.label}),
      interrupt: true,
    );
    await _speakFeedback(
      AppStrings.get(
        'tx_filter_applied',
        params: {
          'label': picked.label,
          'count': '${_filteredTransactions.length}',
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Paging
  // ---------------------------------------------------------------------------

  void _goToPage(int page, List<TransactionEntry> filtered) {
    if (!mounted) return;
    setState(() => _currentPage = page);
    unawaited(_speakPageContents(filtered));
  }

  /// Swipe left for the next page, swipe right for the previous one. TalkBack
  /// swallows these gestures when it is running, so this is for TTS-only users.
  void _handlePageSwipe(
    DragEndDetails details,
    List<TransactionEntry> filtered,
  ) {
    const swipeVelocityThreshold = 240.0;
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < swipeVelocityThreshold) return;

    final totalPages = filtered.isEmpty
        ? 1
        : (filtered.length / _pageSize).ceil();
    if (velocity < 0) {
      if (_currentPage + 1 >= totalPages) {
        unawaited(_speakFeedback(AppStrings.get('already_on_last_page')));
        return;
      }
      _goToPage(_currentPage + 1, filtered);
    } else {
      if (_currentPage <= 0) {
        unawaited(_speakFeedback(AppStrings.get('already_on_first_page')));
        return;
      }
      _goToPage(_currentPage - 1, filtered);
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_requestGoBack());
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: ResponsiveContent(
                    minHorizontalPadding: 0,
                    child: _buildBody(),
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: AppBottomChrome(
          onBack: () => unawaited(_requestGoBack()),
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

  Widget _buildHeader() {
    return Semantics(
      sortKey: const OrdinalSortKey(0),
      container: true,
      explicitChildNodes: true,
      child: Focus(
        focusNode: _headerFocusNode,
        autofocus: true,
        child: AppScreenHeader(
          title: AppStrings.get('tx_history'),
          excludeTitleSemantics: true,
          onBack: () => unawaited(_requestGoBack()),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          semanticsLabel: AppStrings.get('loading_transactions'),
        ),
      );
    }

    if (_transactions.isEmpty) {
      return _buildEmptyState(AppStrings.get('empty_transactions'));
    }

    final filtered = _filteredTransactions;
    return Column(
      children: [
        _buildFilterBar(),
        const SizedBox(height: 10),
        Expanded(
          child: filtered.isEmpty
              ? _buildEmptyState(
                  AppStrings.get('no_transactions_filters'),
                  liveRegion: true,
                )
              : Column(
                  children: [
                    _buildPaginationBar(filtered),
                    const SizedBox(height: 12),
                    Expanded(
                      child: Semantics(
                        sortKey: const OrdinalSortKey(2),
                        child: _buildTransactionList(filtered),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(String message, {bool liveRegion = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Semantics(
          label: talkBackText(message),
          liveRegion: liveRegion,
          readOnly: true,
          excludeSemantics: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  /// Full-width stacked pickers so long period/category labels can wrap.
  Widget _buildFilterBar() {
    return Semantics(
      sortKey: const OrdinalSortKey(1),
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.cardFill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardBorder, width: 1.5),
          boxShadow: AppColors.cardShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14.5),
          child: Column(
            children: [
              _buildFilterRow(
                icon: Icons.calendar_month_rounded,
                caption: AppStrings.get('period_label'),
                value: _periodDisplayLabel,
                semanticLabel: AppStrings.get(
                  'tx_filter_period_button',
                  params: {'value': _periodDisplayLabel},
                ),
                isActive: _selectedTimePeriod != null,
                isFirst: true,
                onTap: () => unawaited(_openPeriodPicker()),
              ),
              Divider(height: 1, thickness: 1, color: AppColors.hairline),
              _buildFilterRow(
                icon: Icons.sell_rounded,
                caption: AppStrings.get('category_label'),
                value: _categoryDisplayLabel,
                semanticLabel: AppStrings.get(
                  'tx_filter_category_button',
                  params: {'value': _categoryDisplayLabel},
                ),
                isActive: _selectedCategoryFilter != null,
                isLast: !_hasActiveFilters,
                onTap: () => unawaited(_openCategoryPicker()),
              ),
              if (_hasActiveFilters) ...[
                Divider(
                  height: 1,
                  thickness: 1,
                  color: AppColors.hairline,
                ),
                _buildFilterRow(
                  icon: Icons.filter_alt_off_rounded,
                  caption: AppStrings.get('tx_reset_filters'),
                  value: AppStrings.get('tx_reset_filters_value'),
                  semanticLabel: AppStrings.get('tx_reset_filters_semantics'),
                  isActive: true,
                  isLast: true,
                  trailing: Icons.close_rounded,
                  onTap: () => unawaited(_resetHistoryFilters()),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterRow({
    required IconData icon,
    required String caption,
    required String value,
    required String semanticLabel,
    required bool isActive,
    required VoidCallback onTap,
    bool isFirst = false,
    bool isLast = false,
    IconData trailing = Icons.expand_more_rounded,
  }) {
    final radius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(14.5) : Radius.zero,
      bottom: isLast ? const Radius.circular(14.5) : Radius.zero,
    );

    return Semantics(
      button: true,
      label: talkBackText(semanticLabel),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: isActive ? AppColors.iconTile : AppColors.cardFill,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isActive ? AppColors.cardFill : AppColors.iconTile,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: AppColors.onSurfaceBrand, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          value,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.onSurfaceBrand,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    trailing,
                    color: AppColors.onSurfaceBrand,
                    size: 26,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPaginationBar(List<TransactionEntry> filtered) {
    final totalPages = (filtered.length / _pageSize).ceil();
    final pageItems = filtered
        .skip(_currentPage * _pageSize)
        .take(_pageSize)
        .length;
    final hasPrevious = _currentPage > 0;
    final hasNext = _currentPage < totalPages - 1;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.cardFill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.cardBorder, width: 1.5),
          ),
          child: Row(
            children: [
              _buildPageButton(
                icon: Icons.arrow_back_rounded,
                enabled: hasPrevious,
                label: hasPrevious
                    ? AppStrings.get('previous_page')
                    : AppStrings.get('previous_page_disabled'),
                onTap: () => _goToPage(_currentPage - 1, filtered),
              ),
              Expanded(
                child: _buildPageIndicator(
                  totalPages: totalPages,
                  pageItems: pageItems,
                  total: filtered.length,
                ),
              ),
              _buildPageButton(
                icon: Icons.arrow_forward_rounded,
                enabled: hasNext,
                label: hasNext
                    ? AppStrings.get('next_page')
                    : AppStrings.get('next_page_disabled'),
                onTap: () => _goToPage(_currentPage + 1, filtered),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildReadPageButton(filtered),
      ],
    );
  }

  Widget _buildPageButton({
    required IconData icon,
    required bool enabled,
    required String label,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: talkBackText(label),
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      child: SizedBox(
        width: 56,
        height: 56,
        child: IconButton(
          key: Key(
            icon == Icons.arrow_forward_rounded
                ? 'history_next_page'
                : 'history_previous_page',
          ),
          onPressed: enabled ? onTap : null,
          icon: Icon(
            icon,
            color: enabled ? AppColors.onSurfaceBrand : AppColors.textMuted,
            size: 28,
          ),
        ),
      ),
    );
  }

  Widget _buildPageIndicator({
    required int totalPages,
    required int pageItems,
    required int total,
  }) {
    final pageText = AppStrings.get(
      'pagination_info',
      params: {'page': '${_currentPage + 1}', 'totalPages': '$totalPages'},
    );
    final countText = AppStrings.get(
      'pagination_count',
      params: {'count': '$pageItems', 'total': '$total'},
    );

    return MergeSemantics(
      child: Column(
        children: [
          Semantics(
            label: talkBackText(pageText),
            liveRegion: true,
            excludeSemantics: true,
            child: Text(
              pageText.replaceFirst(RegExp(r'\.$'), ''),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.onSurfaceBrand,
                fontSize: 16,
                fontWeight: FontWeight.w900,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Semantics(
            label: talkBackText(countText),
            excludeSemantics: true,
            child: Text(
              countText,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The detail that no longer plays automatically on entry.
  ///
  /// The spoken name matches the visible text (WCAG 2.5.3 Label in Name) and
  /// the count goes in the hint, so TalkBack reads name, role, then how much
  /// it is about to read out.
  Widget _buildReadPageButton(List<TransactionEntry> filtered) {
    final pageCount = filtered
        .skip(_currentPage * _pageSize)
        .take(_pageSize)
        .length;
    void readPage() => unawaited(_speakPageItems(filtered));

    return Semantics(
      button: true,
      enabled: pageCount > 0,
      label: talkBackText(
        AppStrings.get('tx_read_page'),
        hint: AppStrings.get(
          'tx_read_page_hint',
          params: {'count': '$pageCount'},
        ),
      ),
      excludeSemantics: true,
      onTap: pageCount > 0 ? readPage : null,
      child: SizedBox(
        width: double.infinity,
        // 56dp keeps the target well above the 44dp WCAG 2.5.5 minimum.
        height: 56,
        child: OutlinedButton.icon(
          onPressed: pageCount > 0 ? readPage : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.onSurfaceBrand,
            backgroundColor: AppColors.cardFill,
            side: BorderSide(color: AppColors.cardBorder, width: 2),
            minimumSize: const Size(56, 56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          icon: const Icon(Icons.volume_up_rounded, size: 26),
          label: Text(
            AppStrings.get('tx_read_page'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  Widget _buildTransactionList(List<TransactionEntry> filtered) {
    final pageItems = filtered
        .skip(_currentPage * _pageSize)
        .take(_pageSize)
        .toList();

    return GestureDetector(
      onHorizontalDragEnd: (details) => _handlePageSwipe(details, filtered),
      child: SingleChildScrollView(
        controller: _listScrollController,
        padding: EdgeInsets.zero,
        child: Column(
          children: [for (final tx in pageItems) _buildTransactionCard(tx)],
        ),
      ),
    );
  }

  Widget _buildTransactionCard(TransactionEntry tx) {
    final isWithdraw = tx.type == 'withdraw';
    final bgTone = isWithdraw
        ? const Color(0xFFF8DCDC)
        : const Color(0xFFD7F0DE);
    final iconColor = isWithdraw
        ? const Color(0xFFDF1D1D)
        : const Color(0xFF0C9A46);
    final amountColor = isWithdraw
        ? const Color(0xFFE10000)
        : const Color(0xFF009F43);
    final category =
        _categoryLabels[tx.categoryId] ?? AppStrings.get('category_general');
    final amount = _spokenPesos(tx.amount);
    final spoken = isWithdraw
        ? AppStrings.get(
            'tx_withdraw_spoken',
            params: {'amount': amount, 'category': category},
          )
        : AppStrings.get(
            'tx_deposit_spoken',
            params: {'amount': amount, 'category': category},
          );
    final semanticLabel = AppStrings.get(
      'tx_row_semantics',
      params: {
        'spoken': spoken,
        'date': _formatConversationalDate(tx.createdAt),
        'time': _formatTimeOnly(tx.createdAt),
      },
    );
    final signedAmount = isWithdraw
        ? '-${_pesos(tx.amount)}'
        : '+${_pesos(tx.amount)}';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.cardFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder, width: 1.5),
        boxShadow: AppColors.cardShadow,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: talkBackText(semanticLabel),
              excludeSemantics: true,
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: bgTone,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      isWithdraw
                          ? Icons.north_east_rounded
                          : Icons.south_west_rounded,
                      color: iconColor,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isWithdraw
                              ? AppStrings.get('manual_entry_expense')
                              : AppStrings.get('manual_entry_income'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                category,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppColors.onSurfaceBrand,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              signedAmount,
                              style: TextStyle(
                                color: amountColor,
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${_formatConversationalDate(tx.createdAt)} \u00b7 ${_formatTimeOnly(tx.createdAt)}',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          Semantics(
            button: true,
            label: talkBackText(
              AppStrings.get('tx_delete_a11y'),
              hint: spoken,
            ),
            excludeSemantics: true,
            onTap: () => unawaited(_confirmDeleteTransaction(tx, spoken)),
            child: IconButton(
              tooltip: AppStrings.get('tx_delete'),
              onPressed: () =>
                  unawaited(_confirmDeleteTransaction(tx, spoken)),
              icon: Icon(
                Icons.delete_outline_rounded,
                color: AppColors.onSurfaceBrand,
                size: 28,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeleteTransaction(
    TransactionEntry tx,
    String spoken,
  ) async {
    final id = tx.id;
    if (id == null) return;
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: AppStrings.get('tx_delete_confirm_title'),
      message: AppStrings.get(
        'tx_delete_confirm_body',
        params: {'spoken': spoken},
      ),
      cancelLabel: AppStrings.get('cancel'),
      confirmLabel: AppStrings.get('tx_delete_confirm_yes'),
      tone: AppConfirmTone.danger,
      icon: Icons.delete_outline_rounded,
      speak: (speech) => _speakFeedback(speech, interrupt: true),
    );
    if (!confirmed || !mounted) return;
    final removed = await DatabaseHelper.instance.deleteTransactionById(id);
    if (!mounted) return;
    if (!removed) {
      await _speakFeedback(AppStrings.get('tx_delete_failed'));
      return;
    }
    final balance = await DatabaseHelper.instance.getCurrentBalance();
    final message = AppStrings.get(
      'tx_delete_success',
      params: {'balance': balance.toStringAsFixed(0)},
    );
    await _loadTransactions();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    await _speakFeedback(message, interrupt: true);
  }

  /// Peso sign for the screen only.
  String _pesos(double amount) => '\u20b1${amount.toStringAsFixed(0)}';

  /// Amounts meant to be heard. TTS voices skip or mangle the "\u20b1" glyph,
  /// so spoken text always uses the currency word.
  String _spokenPesos(double amount) =>
      '${spokenInteger(amount.round())} ${AppStrings.get('currency_spoken')}';
}

/// A single selectable option in a [_FilterPickerSheet].
class _FilterOption<T> {
  const _FilterOption(this.value, this.label);

  final T value;
  final String label;
}

/// Full-height bottom sheet list picker. Pops the chosen [_FilterOption] so a
/// dismissed sheet stays distinguishable from picking a `null` value such as
/// "All time".
class _FilterPickerSheet<T> extends StatelessWidget {
  const _FilterPickerSheet({
    required this.title,
    required this.options,
    required this.selectedValue,
  });

  final String title;
  final List<_FilterOption<T>> options;
  final T selectedValue;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSheetTitleBar(
            title: title,
            onClose: () => Navigator.of(context).pop(),
            closeLabel: AppStrings.get('report_close_button_semantics'),
          ),
          Expanded(
            child: ListView.builder(
              controller: PrimaryScrollController.maybeOf(context),
              addSemanticIndexes: false,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              itemCount: options.length,
              itemBuilder: (context, index) {
                final option = options[index];
                final selected = option.value == selectedValue;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    button: true,
                    selected: selected ? true : null,
                    excludeSemantics: true,
                    label: talkBackItemPosition(
                      label: option.label,
                      index: index + 1,
                      count: options.length,
                    ),
                    onTap: () => Navigator.of(context).pop(option),
                    child: Material(
                      color: selected ? AppColors.navy : AppColors.cardFill,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.of(context).pop(option),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 64),
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected
                                  ? AppColors.navy
                                  : AppColors.cardBorder,
                              width: 2,
                            ),
                          ),
                          child: ExcludeSemantics(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    option.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      color: selected
                                          ? AppColors.onBrandFill
                                          : AppColors.textPrimary,
                                      height: 1.25,
                                    ),
                                  ),
                                ),
                                if (selected)
                                  const Padding(
                                    padding: EdgeInsets.only(left: 8),
                                    child: Icon(
                                      Icons.check_rounded,
                                      size: 26,
                                      color: AppColors.onBrandFill,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
