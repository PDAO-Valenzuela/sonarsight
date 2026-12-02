import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../config/ai_rules.dart';
import '../database/database_helper.dart';
import '../models/transaction_entry.dart';
import '../utils/app_strings.dart';
import 'groq_gateway.dart';
import 'voice_command_parser.dart';
import 'voice_interaction_helper.dart';

class AISummaryService {
  /// Last Groq model/raw used by wallet insight (for terminal logging).
  static String? lastGroqModel;
  static String? lastGroqRaw;
  static String? lastFactsSent;
  static String? lastRouteType;
  /// Cloud-first only — no on-device GGUF / fllama path.
  /// When online, natural-language wallet queries go to Groq; offline or on
  /// API failure, [generateOfflineDeterministicSummary] answers from SQLite.
  static const bool _forceGroqOnly = true;

  static const List<String> _groqModelCandidates = [
    'openai/gpt-oss-20b',
    'openai/gpt-oss-120b',
    'qwen/qwen3.6-27b',
    'allam-2-7b',
  ];

  /// Incremented when a new insight starts or [cancelPendingInsight] runs so
  /// in-flight Groq output can be discarded (e.g. user said "back").
  static int _activeRequestId = 0;

  /// Drops any in-flight wallet insight so it cannot speak after navigation.
  static void cancelPendingInsight() {
    _activeRequestId++;
  }

  String get _systemPrompt => AppStrings.activeLanguage == 'en'
      ? AIRules.systemPromptEnglish
      : AIRules.systemPromptTaglish;

  /// Cloud-first wallet insight with deterministic SQLite fallback offline.
  /// A newer ask supersedes any in-flight request (returns null for the old one).
  Future<String?> getWalletInsight(
    List<TransactionEntry> transactions, {
    String userPrompt = '',
  }) async {
    final currentId = ++_activeRequestId;
    lastGroqModel = null;
    lastGroqRaw = null;
    lastFactsSent = null;
    lastRouteType = null;
    String? reply;
    try {
      if (userPrompt.isNotEmpty && _isCrisisPrompt(userPrompt)) {
        if (currentId != _activeRequestId) return null;
        lastRouteType = 'LOCAL_CRISIS';
        reply = AIRules.crisisResponseTaglish;
        return reply;
      }
      if (userPrompt.isNotEmpty && _isInvestmentTopic(userPrompt)) {
        if (currentId != _activeRequestId) return null;
        lastRouteType = 'LOCAL_INVESTMENT';
        reply = AppStrings.activeLanguage == 'en'
            ? AIRules.investmentRefusalEnglish
            : AIRules.investmentRefusalTaglish;
        return reply;
      }
      if (userPrompt.isNotEmpty && _isOutOfScope(userPrompt)) {
        if (currentId != _activeRequestId) return null;
        lastRouteType = 'LOCAL_OUT_OF_SCOPE';
        reply = AppStrings.activeLanguage == 'en'
            ? AIRules.outOfScopeRefusalEnglish
            : AIRules.outOfScopeRefusalTaglish;
        return reply;
      }
      // Do not reject typed Ask AI here. Voice already filters unclear STT
      // in SavingsScreen; typed questions should reach Groq / offline summary.

      // Fact questions answered from SQLite only — never invent or lecture.
      if (userPrompt.isNotEmpty &&
          (SavingsVoiceCommandParser.isBiggestSpendAsk(userPrompt) ||
              SavingsVoiceCommandParser.isLowestSpendAsk(userPrompt) ||
              SavingsVoiceCommandParser.isIncomeSourceAsk(userPrompt) ||
              SavingsVoiceCommandParser.isDailyBudgetAsk(userPrompt))) {
        if (currentId != _activeRequestId) return null;
        lastRouteType = 'LOCAL_SQLITE_FACT';
        reply = await generateOfflineDeterministicSummary(
          transactions,
          userPrompt: userPrompt,
        );
        return reply;
      }

      final anonymizedSummary = await _generateLocalSummary(transactions);
      if (currentId != _activeRequestId) return null;
      final aiInput = _buildAiInput(anonymizedSummary, userPrompt);
      lastFactsSent = aiInput;

      final online = await _hasInternetConnection();
      if (currentId != _activeRequestId) return null;

      assert(_forceGroqOnly, 'Local GGUF path removed; cloud-first only');
      if (online && GroqGateway.canCall) {
        try {
          var text = _sanitizeModelText(await _requestGroqInsight(aiInput));
          if (currentId != _activeRequestId) return null;
          if (SavingsVoiceCommandParser.isDailyBudgetAsk(userPrompt) &&
              looksLikeZeroSpendJoke(text)) {
            text = dailyBudgetAdvice(
              remainingBalance: _netBalance(transactions),
              userPrompt: userPrompt,
            );
            lastRouteType = 'GROQ_BUDGET_FIX';
          } else {
            lastRouteType = 'GROQ';
          }
          if (_looksLikeUnclearInsight(text)) {
            lastRouteType = 'LOCAL_UNCLEAR';
            reply = AppStrings.get('ask_ai_offtopic');
            return reply;
          }
          reply = text;
          return reply;
        } catch (e) {
          debugPrint('Groq request failed, using local summary: $e');
          lastRouteType = 'OFFLINE_AFTER_GROQ_ERROR';
        }
      } else if (!GroqGateway.canCall) {
        debugPrint(
          'Groq gateway unavailable — local wallet summary, not an internet issue',
        );
        lastRouteType = 'OFFLINE_NO_GATEWAY';
      } else {
        debugPrint('No network interface — using local wallet summary');
        lastRouteType = 'OFFLINE_NO_NETWORK';
      }

      if (currentId != _activeRequestId) return null;
      if (!_looksLikeWalletQuestion(userPrompt)) {
        lastRouteType = 'LOCAL_OFFTOPIC';
        reply = AppStrings.get('ask_ai_offtopic');
        return reply;
      }
      reply = await _generateOfflineDeterministicSummary(
        transactions,
        userPrompt: userPrompt,
        announceOffline: !online && GroqGateway.canCall,
      );
      return reply;
    } finally {
      if (reply != null) {
        VoiceCommandLog.walletAi(
          input: userPrompt,
          routeType: lastRouteType ?? 'UNKNOWN',
          response: reply,
          factsPreview: lastFactsSent,
          groqModel: lastGroqModel,
          groqRaw: lastGroqRaw,
        );
      }
    }
  }

  /// Deterministic SQLite analyzer used when offline or when Groq fails.
  Future<String> _generateOfflineDeterministicSummary(
    List<TransactionEntry> transactions, {
    String userPrompt = '',
    bool announceOffline = false,
  }) =>
      generateOfflineDeterministicSummary(
        transactions,
        userPrompt: userPrompt,
        announceOffline: announceOffline,
      );

  /// Builds a concise bilingual summary from local SQLite data only.
  Future<String> generateOfflineDeterministicSummary(
    List<TransactionEntry> transactions, {
    String userPrompt = '',
    bool announceOffline = false,
  }) async {
    final labels = await DatabaseHelper.instance.getCategoryLabels();

    var totalIncome = 0.0;
    var totalExpense = 0.0;
    final netByCategory = <int, double>{};
    final incomeByCategory = <int, double>{};

    for (final tx in transactions) {
      final signed = tx.type == 'deposit' ? tx.amount : -tx.amount;
      if (tx.type == 'deposit') {
        totalIncome += tx.amount;
        incomeByCategory[tx.categoryId] =
            (incomeByCategory[tx.categoryId] ?? 0) + tx.amount;
      } else if (tx.type == 'withdraw') {
        totalExpense += tx.amount;
      }
      netByCategory[tx.categoryId] =
          (netByCategory[tx.categoryId] ?? 0) + signed;
    }

    final totalBalance = totalIncome - totalExpense;
    final query = SavingsVoiceCommandParser.parse(
      userPrompt,
      labels: labels,
    );
    final focusCategoryId =
        query.categoryId ??
        SavingsVoiceCommandParser.detectCategoryId(
          userPrompt,
          labels: labels,
        );
    final isEn = AppStrings.activeLanguage == 'en';
    final totalText = totalBalance.toStringAsFixed(0);

    final buffer = StringBuffer();
    if (announceOffline) {
      buffer.write(
        isEn ? 'No internet. ' : 'Walang internet. ',
      );
    }

    if (query.kind == SavingsOfflineQueryKind.balance) {
      buffer.write(
        isEn
            ? 'Your current balance is $totalText pesos.'
            : 'Ang kasalukuyang balanse mo ay $totalText pesos.',
      );
      return buffer.toString().trim();
    }

    if (query.kind == SavingsOfflineQueryKind.categoryBalance &&
        focusCategoryId != null) {
      final label = labels[focusCategoryId] ?? AppStrings.get('category_general');
      final catTotal = (netByCategory[focusCategoryId] ?? 0).toStringAsFixed(0);
      buffer.write(
        isEn
            ? 'For $label, you have $catTotal pesos.'
            : 'Para sa $label, may $catTotal pesos ka.',
      );
      return buffer.toString().trim();
    }

    if (query.kind == SavingsOfflineQueryKind.recentTransactions) {
      final recent = transactions.take(3).toList();
      if (recent.isEmpty) {
        buffer.write(
          isEn
              ? 'You have no recorded transactions.'
              : 'Wala kang naitalang transaksyon.',
        );
        return buffer.toString().trim();
      }
      final recentParts = recent.map((tx) {
        final category =
            labels[tx.categoryId] ?? AppStrings.get('category_general');
        final amount = tx.amount.toStringAsFixed(0);
        final kind = tx.type == 'deposit'
            ? (isEn ? 'added' : 'naidagdag')
            : (isEn ? 'spent' : 'nagastos');
        return isEn
            ? '$kind ₱$amount on $category'
            : '$kind ng ₱$amount sa $category';
      }).join('. ');
      buffer.write(
        isEn
            ? 'Your recent transactions: $recentParts.'
            : 'Ang mga kamakailang transaksyon mo: $recentParts.',
      );
      return buffer.toString().trim();
    }

    if (query.kind == SavingsOfflineQueryKind.walletInsight) {
      if (SavingsVoiceCommandParser.isIncomeSourceAsk(userPrompt)) {
        buffer.write(
          _incomeSourceAnswer(
            incomeByCategory: incomeByCategory,
            labels: labels,
            isEn: isEn,
          ),
        );
        return buffer.toString().trim();
      }
      if (SavingsVoiceCommandParser.isBiggestSpendAsk(userPrompt)) {
        buffer.write(
          _biggestSpendAnswer(
            transactions: transactions,
            labels: labels,
            isEn: isEn,
          ),
        );
        return buffer.toString().trim();
      }
      if (SavingsVoiceCommandParser.isLowestSpendAsk(userPrompt)) {
        buffer.write(
          _lowestSpendAnswer(
            transactions: transactions,
            labels: labels,
            isEn: isEn,
          ),
        );
        return buffer.toString().trim();
      }
      if (SavingsVoiceCommandParser.isDailyBudgetAsk(userPrompt)) {
        buffer.write(
          dailyBudgetAdvice(
            remainingBalance: totalBalance,
            userPrompt: userPrompt,
            isEn: isEn,
          ),
        );
        return buffer.toString().trim();
      }
      final recentDays = SavingsVoiceCommandParser.parseRecentDayCount(
        userPrompt,
      );
      if (recentDays != null) {
        buffer.write(
          _offlineRecentDaysAnswer(
            transactions: transactions,
            days: recentDays,
            isEn: isEn,
          ),
        );
        return buffer.toString().trim();
      }
      final dateAnswer = _offlineDateSpendingAnswer(
        transactions: transactions,
        userPrompt: userPrompt,
        labels: labels,
        isEn: isEn,
      );
      if (dateAnswer != null) {
        buffer.write(dateAnswer);
        return buffer.toString().trim();
      }
    }

    if (isEn) {
      buffer.write('Your total savings is ₱$totalText. ');
    } else {
      buffer.write('Ang kabuuang savings mo ay ₱$totalText. ');
    }

    if (focusCategoryId != null) {
      final label = labels[focusCategoryId] ?? AppStrings.get('category_general');
      final catTotal = (netByCategory[focusCategoryId] ?? 0).toStringAsFixed(0);
      if (isEn) {
        buffer.write('For $label, you have ₱$catTotal. ');
      } else {
        buffer.write('Para sa $label, may ₱$catTotal ka. ');
      }
    } else if (netByCategory.isNotEmpty) {
      final parts = netByCategory.entries
          .map((e) {
            final name = labels[e.key] ?? AppStrings.get('category_general');
            final amt = e.value.toStringAsFixed(0);
            return isEn ? '$name ₱$amt' : '$name ₱$amt';
          })
          .take(4)
          .join('. ');
      if (isEn) {
        buffer.write('Category totals: $parts. ');
      } else {
        buffer.write('Sa bawat kategorya: $parts. ');
      }
    }

    final recent = transactions.take(3).toList();
    if (recent.isNotEmpty) {
      final recentParts = recent.map((tx) {
        final category = labels[tx.categoryId] ?? AppStrings.get('category_general');
        final amount = tx.amount.toStringAsFixed(0);
        final kind = tx.type == 'deposit'
            ? (isEn ? 'in' : 'pasok')
            : (isEn ? 'out' : 'labas');
        return isEn
            ? '$kind ₱$amount ($category)'
            : '$kind ₱$amount sa $category';
      }).join('. ');
      if (isEn) {
        buffer.write('Recent: $recentParts.');
      } else {
        buffer.write('Kamakailan: $recentParts.');
      }
    }

    return buffer.toString().trim();
  }

  static String _offlineRecentDaysAnswer({
    required List<TransactionEntry> transactions,
    required int days,
    required bool isEn,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = today.subtract(Duration(days: days - 1));
    var saved = 0.0;
    var spent = 0.0;
    for (final tx in transactions) {
      final local = tx.createdAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      if (day.isBefore(start) || day.isAfter(today)) continue;
      if (tx.type == 'deposit') {
        saved += tx.amount;
      } else if (tx.type == 'withdraw') {
        spent += tx.amount;
      }
    }
    final net = saved - spent;
    if (saved <= 0 && spent <= 0) {
      return isEn
          ? 'You have no recorded transactions in the last $days days.'
          : 'Wala kang naitalang transaksyon sa nakaraang $days araw.';
    }
    final netText = net.toStringAsFixed(0);
    return isEn
        ? 'In the last $days days you saved ${saved.toStringAsFixed(0)} pesos. Net is $netText pesos.'
        : 'Sa nakaraang $days araw, naipon mo ay ${saved.toStringAsFixed(0)} pesos. Net ay $netText pesos.';
  }

  /// Natural one-sentence spending for kahapon / today / this week / this month.
  static String? _offlineDateSpendingAnswer({
    required List<TransactionEntry> transactions,
    required String userPrompt,
    required Map<int, String> labels,
    required bool isEn,
  }) {
    final text = userPrompt.toLowerCase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime start;
    DateTime end;
    String whenPhrase;

    if (RegExp(r'\b(kahapon|yesterday)\b').hasMatch(text)) {
      start = today.subtract(const Duration(days: 1));
      end = today;
      whenPhrase = isEn ? 'yesterday' : 'kahapon';
    } else if (RegExp(r'\b(kanina|umaga|this morning)\b').hasMatch(text)) {
      start = today;
      end = today.add(const Duration(days: 1));
      whenPhrase = isEn ? 'this morning' : 'kaninang umaga';
    } else if (RegExp(r'\b(ngayon|today)\b').hasMatch(text)) {
      start = today;
      end = today.add(const Duration(days: 1));
      whenPhrase = isEn ? 'today' : 'ngayon';
    } else if (RegExp(r'\b(linggo|week)\b').hasMatch(text)) {
      start = today.subtract(Duration(days: today.weekday - 1));
      end = today.add(const Duration(days: 1));
      whenPhrase = isEn ? 'this week' : 'ngayong linggo';
    } else if (RegExp(r'\b(buwan|month)\b').hasMatch(text)) {
      start = DateTime(today.year, today.month, 1);
      end = today.add(const Duration(days: 1));
      whenPhrase = isEn ? 'this month' : 'ngayong buwan';
    } else {
      return null;
    }

    final expenses = transactions.where((tx) {
      if (tx.type != 'withdraw') return false;
      final local = tx.createdAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      return !day.isBefore(start) && day.isBefore(end);
    }).toList();

    final total = expenses.fold<double>(0, (sum, tx) => sum + tx.amount);
    if (expenses.isEmpty || total <= 0) {
      return isEn
          ? 'You have no recorded spending $whenPhrase.'
          : 'Wala kang naitalang gastos $whenPhrase.';
    }

    String? topCategory;
    if (expenses.isNotEmpty) {
      final byCategory = <int, double>{};
      for (final tx in expenses) {
        byCategory[tx.categoryId] =
            (byCategory[tx.categoryId] ?? 0) + tx.amount;
      }
      final top = byCategory.entries.reduce(
        (a, b) => a.value >= b.value ? a : b,
      );
      topCategory = labels[top.key];
    }

    final amount = total.toStringAsFixed(0);
    if (topCategory != null && topCategory.isNotEmpty) {
      return isEn
          ? 'You spent ₱$amount $whenPhrase, mostly on $topCategory.'
          : 'Nagastos mo $whenPhrase ay $amount pesos, karamihan sa $topCategory.';
    }
    return isEn
        ? 'You spent ₱$amount $whenPhrase.'
        : 'Nagastos mo $whenPhrase ay $amount pesos.';
  }

  static const int _maxSpokenWords = 45;

  String _sanitizeModelText(String text) {
    var clean = text.replaceAll(
      RegExp(r'<think>[\s\S]*?<\/think>', caseSensitive: false),
      '',
    );
    clean = clean.replaceAll(
      RegExp(r'<think>[\s\S]*$', caseSensitive: false),
      '',
    );
    clean = clean.replaceAll(
      RegExp(r'<\/?[a-zA-Z0-9_\-]+>', caseSensitive: false),
      '',
    );
    clean = clean.trim();

    if (clean.isEmpty) {
      return text.trim();
    }
    // Prefer full sentences under the cap — never mid-phrase cut-offs.
    final words = clean.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length <= _maxSpokenWords) return clean;
    final clipped = words.take(_maxSpokenWords).join(' ');
    final sentenceEnd = RegExp(r'.*?[.!?…]').firstMatch(clipped);
    if (sentenceEnd != null && sentenceEnd.group(0)!.trim().split(RegExp(r'\s+')).length >= 6) {
      return sentenceEnd.group(0)!.trim();
    }
    return '$clipped.';
  }

  double _netBalance(List<TransactionEntry> transactions) {
    var income = 0.0;
    var expense = 0.0;
    for (final tx in transactions) {
      if (tx.type == 'deposit') {
        income += tx.amount;
      } else if (tx.type == 'withdraw') {
        expense += tx.amount;
      }
    }
    return income - expense;
  }

  /// Groq sometimes "answers" a daily-budget question with a joke: spend
  /// nothing if you want to save everything. Blind TTS must never say that.
  @visibleForTesting
  static bool looksLikeZeroSpendJoke(String text) {
    final lower = text.toLowerCase();
    return RegExp(
      r'walang gastusin|spend nothing|spend zero|zero every day|'
      r'dapat walang|huwag gumastos|don.t spend|dont spend|'
      r'itabi ang lahat',
    ).hasMatch(lower);
  }

  /// Remaining balance spread across the days named in the question.
  @visibleForTesting
  static String dailyBudgetAdvice({
    required double remainingBalance,
    required String userPrompt,
    bool? isEn,
  }) {
    final english = isEn ?? AppStrings.activeLanguage == 'en';
    final days = SavingsVoiceCommandParser.dailyBudgetDayCount(userPrompt);
    if (remainingBalance <= 0) {
      return english
          ? 'You have no remaining money, so there is no daily spending budget.'
          : 'Wala kang natitirang pera, kaya walang araw-arawang budget.';
    }
    final perDay = (remainingBalance / days).floor();
    final total = remainingBalance.toStringAsFixed(0);
    if (english) {
      return 'About ₱$perDay each day for $days days, from your remaining ₱$total.';
    }
    return 'Mga $perDay pesos bawat araw sa $days araw, mula sa natitira mong $total.';
  }

  static bool _looksLikeUnclearInsight(String text) {
    final lower = text.toLowerCase();
    return lower.contains('hindi naging malinaw') ||
        lower.contains('paki-ulit ang iyong tanong') ||
        lower.contains('that was not clear') ||
        lower.contains('please repeat your question') ||
        lower.contains("didn't catch") ||
        lower.contains('did not catch') ||
        lower.contains('need a clearer') ||
        lower.contains('could you clarify') ||
        lower.contains('clearer wallet question');
  }

  static String _incomeSourceAnswer({
    required Map<int, double> incomeByCategory,
    required Map<int, String> labels,
    required bool isEn,
  }) {
    if (incomeByCategory.isEmpty) {
      return isEn
          ? 'You have no recorded money coming in yet.'
          : 'Wala pang naitalang perang pumasok.';
    }
    final ranked = incomeByCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final parts = ranked.take(5).map((e) {
      final name = labels[e.key] ?? AppStrings.get('category_general');
      final amt = e.value.toStringAsFixed(0);
      return isEn ? '$name $amt pesos' : '$name $amt pesos';
    }).join(', ');
    return isEn
        ? 'Your money came from $parts.'
        : 'Ang pera mo ay galing sa $parts.';
  }

  static String _lowestSpendAnswer({
    required List<TransactionEntry> transactions,
    required Map<int, String> labels,
    required bool isEn,
  }) {
    TransactionEntry? lowest;
    for (final tx in transactions) {
      if (tx.type != 'withdraw') continue;
      if (lowest == null || tx.amount < lowest.amount) {
        lowest = tx;
      }
    }
    if (lowest == null) {
      return isEn
          ? 'You have no recorded expenses yet.'
          : 'Wala ka pang naitalang gastos.';
    }
    final label = labels[lowest.categoryId] ?? AppStrings.get('category_general');
    final amount = lowest.amount.toStringAsFixed(0);
    return isEn
        ? 'Your lowest spend is $amount pesos on $label.'
        : 'Pinakamababa mong nagastos ay $amount pesos sa $label.';
  }

  /// Biggest spending by category total (not a single transaction).
  static String _biggestSpendAnswer({
    required List<TransactionEntry> transactions,
    required Map<int, String> labels,
    required bool isEn,
  }) {
    final spendByCategory = <int, double>{};
    var totalExpense = 0.0;
    for (final tx in transactions) {
      if (tx.type != 'withdraw') continue;
      totalExpense += tx.amount;
      spendByCategory[tx.categoryId] =
          (spendByCategory[tx.categoryId] ?? 0) + tx.amount;
    }
    if (spendByCategory.isEmpty || totalExpense <= 0) {
      return isEn
          ? 'You have no recorded expenses yet.'
          : 'Wala ka pang naitalang gastos.';
    }
    final top = spendByCategory.entries.reduce(
      (a, b) => a.value >= b.value ? a : b,
    );
    final label = labels[top.key] ?? AppStrings.get('category_general');
    final amount = top.value.toStringAsFixed(0);
    final percent = ((top.value / totalExpense) * 100).round();
    return isEn
        ? 'Your biggest spending is $label at $amount pesos, about $percent percent of your expenses.'
        : 'Pinakamalaking gastos mo ay $label, $amount pesos, mga $percent percent ng iyong gastos.';
  }

  /// Aggregates totals locally. Includes registered user name for "what's my name".
  Future<String> _generateLocalSummary(
    List<TransactionEntry> transactions,
  ) async {
    final labels = await DatabaseHelper.instance.getCategoryLabels();
    final profile = await DatabaseHelper.instance.getFirstUser();
    final userName = profile?.name.trim() ?? '';
    final defaultName = AppStrings.get('default_user_name');
    final namedUser =
        userName.isNotEmpty && userName != defaultName ? userName : '';

    var totalIncome = 0.0;
    var totalExpense = 0.0;
    final spendByCategory = <int, double>{};
    final incomeByCategory = <int, double>{};

    for (final tx in transactions) {
      if (tx.type == 'deposit') {
        totalIncome += tx.amount;
        incomeByCategory[tx.categoryId] =
            (incomeByCategory[tx.categoryId] ?? 0) + tx.amount;
      } else if (tx.type == 'withdraw') {
        totalExpense += tx.amount;
        spendByCategory[tx.categoryId] =
            (spendByCategory[tx.categoryId] ?? 0) + tx.amount;
      }
    }

    final currentBalance = totalIncome - totalExpense;

    String topCategory = 'None';
    if (spendByCategory.isNotEmpty) {
      final top = spendByCategory.entries.reduce(
        (a, b) => a.value >= b.value ? a : b,
      );
      topCategory = labels[top.key] ?? AppStrings.get('category_general');
    }

    String lowestSpend = 'none';
    TransactionEntry? lowestTx;
    for (final tx in transactions) {
      if (tx.type != 'withdraw') continue;
      if (lowestTx == null || tx.amount < lowestTx.amount) {
        lowestTx = tx;
      }
    }
    if (lowestTx != null) {
      final name =
          labels[lowestTx.categoryId] ?? AppStrings.get('category_general');
      lowestSpend =
          '${lowestTx.amount.toStringAsFixed(0)} PHP on $name';
    }

    final balance = currentBalance.toStringAsFixed(0);
    final income = totalIncome.toStringAsFixed(0);
    final expense = totalExpense.toStringAsFixed(0);

    final categorySpendParts = spendByCategory.entries
        .map(
          (e) =>
              '${labels[e.key] ?? AppStrings.get('category_general')}: ${e.value.toStringAsFixed(0)} PHP',
        )
        .toList();
    final categoryIncomeParts = incomeByCategory.entries
        .map(
          (e) =>
              '${labels[e.key] ?? AppStrings.get('category_general')}: ${e.value.toStringAsFixed(0)} PHP',
        )
        .toList();

    const maxRecent = 20;
    final today = DateTime.now();
    final todayStart = DateTime(today.year, today.month, today.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final todayLabel =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final yesterdayLabel =
        '${yesterdayStart.year}-${yesterdayStart.month.toString().padLeft(2, '0')}-${yesterdayStart.day.toString().padLeft(2, '0')}';
    var spentYesterday = 0.0;
    var spentToday = 0.0;
    var savedLastTwoDays = 0.0;
    var spentLastTwoDays = 0.0;
    final twoDayStart = todayStart.subtract(const Duration(days: 1));
    for (final tx in transactions) {
      final local = tx.createdAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      if (tx.type == 'withdraw') {
        if (day == yesterdayStart) spentYesterday += tx.amount;
        if (day == todayStart) spentToday += tx.amount;
      }
      if (!day.isBefore(twoDayStart) && !day.isAfter(todayStart)) {
        if (tx.type == 'deposit') {
          savedLastTwoDays += tx.amount;
        } else if (tx.type == 'withdraw') {
          spentLastTwoDays += tx.amount;
        }
      }
    }
    final recent = transactions.take(maxRecent).map((tx) {
      final category = labels[tx.categoryId] ?? AppStrings.get('category_general');
      final amount = tx.amount.toStringAsFixed(0);
      final kind = tx.type == 'deposit' ? 'income' : 'expense';
      final d = tx.createdAt;
      final date =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final hour12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
      final minute = d.minute.toString().padLeft(2, '0');
      final ampm = d.hour >= 12 ? 'PM' : 'AM';
      final clock = '$hour12:$minute $ampm';
      return '$date at $clock $kind $amount PHP ($category)';
    }).toList();

    final isTaglish = AppStrings.activeLanguage != 'en';
    final nameLine = namedUser.isEmpty
        ? (isTaglish
            ? 'Walang custom na registered user name.'
            : 'No custom registered user name.')
        : (isTaglish
            ? 'Registered user name: $namedUser.'
            : 'Registered user name: $namedUser.');
    final header = isTaglish
        ? 'Wika: Taglish. Petsa ngayon: $todayLabel. $nameLine '
              'Kasalukuyang Balanse: $balance PHP, '
              'Pumasok na Pera: $income PHP, '
              'Nagastos: $expense PHP, '
              'Pinakamalaking Gastos: $topCategory. '
              'Pinakamababang Gastos: $lowestSpend.'
        : 'Language: English. Today\'s date: $todayLabel. $nameLine '
              'Current Balance: $balance PHP, '
              'Money In: $income PHP, '
              'Money Out: $expense PHP, '
              'Top Spending Category: $topCategory. '
              'Lowest expense: $lowestSpend.';

    final spendLabel = isTaglish
        ? 'Gastos per kategorya'
        : 'Spending by category';
    final incomeLabel = isTaglish ? 'Kita per kategorya' : 'Income by category';
    final recentLabel = isTaglish
        ? 'Kamakailang transaksyon'
        : 'Recent transactions';

    final spendLine = categorySpendParts.isEmpty
        ? '$spendLabel: none.'
        : '$spendLabel: ${categorySpendParts.join('; ')}.';
    final incomeLine = categoryIncomeParts.isEmpty
        ? '$incomeLabel: none.'
        : '$incomeLabel: ${categoryIncomeParts.join('; ')}.';
    final recentLine = recent.isEmpty
        ? '$recentLabel: none.'
        : '$recentLabel: ${recent.join('; ')}.';

    // Always list every wallet category (1–5), even with ₱0 activity.
    final availableCats = labels.entries
        .map((e) => '${e.key}=${e.value}')
        .join('; ');
    final availableLine = isTaglish
        ? 'Lahat ng available na kategorya (kahit walang transaksyon): $availableCats.'
        : 'All available categories (even with zero activity): $availableCats.';

    return '$header $availableLine $spendLine $incomeLine $recentLine '
        'Kahapon ($yesterdayLabel) nagastos: ${spentYesterday.toStringAsFixed(0)} PHP. '
        'Ngayon ($todayLabel) nagastos: ${spentToday.toStringAsFixed(0)} PHP. '
        'Last 2 days saved: ${savedLastTwoDays.toStringAsFixed(0)} PHP. '
        'Last 2 days spent: ${spentLastTwoDays.toStringAsFixed(0)} PHP. '
        'Each recent transaction includes calendar date AND clock time. '
        'If asked what categories exist / ano ang mga kategorya, list ALL '
        'available categories from the facts — not only ones with money. '
        'Use these category totals and recent transactions when asked about '
        'a specific category. Do not invent amounts. '
        'Never treat a lone letter (a–d) or lone digit (1–5) as a full '
        'wallet question; ask for a clearer question instead.';
  }

  String _buildAiInput(String summary, String userPrompt) {
    final languageName =
        AppStrings.activeLanguage == 'en' ? 'English' : 'Taglish';
    final languageLock =
        'App language is $languageName. Reply only in $languageName.';
    final prompt = userPrompt.trim();
    if (prompt.isEmpty) {
      return '$languageLock\n'
          'No question. One short wallet balance sentence from the facts.\n\n'
          'Wallet facts: $summary';
    }

    return '$languageLock\n'
        'Same style as SonarSight global voice guide: 1–2 short spoken '
        'sentences, max 45 words, finish every sentence. No small talk. '
        'STT may glue Tagalog — infer wallet meaning. '
        'Answer only from wallet facts in the app. Never invent amounts. '
        'If the question is loan/utang/off-app money advice, refuse briefly '
        'and offer wallet balance or spending from the facts instead. '
        'Lead with the answer.\n'
        'Question: $prompt\n'
        'Wallet facts: $summary';
  }

  bool _looksLikeWalletQuestion(String userPrompt) {
    if (SavingsVoiceCommandParser.looksLikeWalletUtterance(userPrompt)) {
      return true;
    }
    final lower = userPrompt.toLowerCase();
    const keys = [
      'balance',
      'gastos',
      'spend',
      'category',
      'kategorya',
      'wallet',
      'pera',
      'peso',
      'save',
      'naipon',
      'kahapon',
      'history',
      'transact',
      'magkano',
      'how much',
      'have',
      'natitira',
      'ipon',
      'scan',
      'camera',
      'settings',
      'expense',
      'deposit',
    ];
    return keys.any(lower.contains);
  }

  bool _isOutOfScope(String userPrompt) {
    final lower = userPrompt.toLowerCase();
    return AIRules.outOfScopeBlocklist.any((word) => lower.contains(word));
  }

  bool _isInvestmentTopic(String userPrompt) {
    final lower = userPrompt.toLowerCase();
    return AIRules.investmentBlocklist.any((word) => lower.contains(word));
  }

  bool _isCrisisPrompt(String userPrompt) {
    final lower = userPrompt.toLowerCase();
    return AIRules.crisisBlocklist.any((word) => lower.contains(word));
  }

  Future<String> _requestGroqInsight(String anonymizedSummary) async {
    final normalized = anonymizedSummary.toLowerCase();
    if (AIRules.crisisBlocklist.any((word) => normalized.contains(word))) {
      return AIRules.crisisResponseTaglish;
    }

    if (!GroqGateway.canCall) {
      throw StateError('Groq gateway is not configured');
    }

    Object? lastError;
    final modelsToTry = List<String>.from(_groqModelCandidates);

    for (final model in modelsToTry) {
      try {
        final text = await _postGroqCompletion(
          model: model,
          anonymizedSummary: anonymizedSummary,
        );
        lastGroqModel = model;
        lastGroqRaw = text;
        debugPrint('Groq insight succeeded with model=$model');
        return text;
      } on StateError catch (e) {
        lastError = e;
        if (!_isGroqModelUnavailableError(e)) rethrow;
        debugPrint(
          'Groq model $model unavailable; trying next candidate. ($e)',
        );
      }
    }

    throw StateError(
      'All Groq model candidates failed'
      '${lastError == null ? '' : ': $lastError'}',
    );
  }

  bool _isGroqModelUnavailableError(StateError error) {
    final message = error.message.toLowerCase();
    return message.contains('http 400') ||
        message.contains('http 404') ||
        message.contains('model_decommissioned') ||
        message.contains('model_not_found') ||
        message.contains('model not found') ||
        message.contains('does not exist') ||
        message.contains('decommissioned');
  }

  Future<String> _postGroqCompletion({
    required String model,
    required String anonymizedSummary,
  }) async {
    if (kDebugMode) {
      final preview = anonymizedSummary.trim();
      debugPrint('[WALLET AI → GROQ] model=$model');
      debugPrint(
        '[WALLET AI → GROQ] user payload: '
        '${preview.length > 500 ? '${preview.substring(0, 500)}…' : preview}',
      );
    }

    final response = await GroqGateway.chatCompletions(
      {
        'model': model,
        'messages': [
          {'role': 'system', 'content': _systemPrompt},
          {'role': 'user', 'content': anonymizedSummary},
        ],
      },
      purpose: 'wallet',
      timeout: const Duration(seconds: 12),
    );

    if (response.statusCode != 200) {
      throw StateError('Groq HTTP ${response.statusCode}: ${response.body}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw StateError('Unexpected Groq response shape');
    }

    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      throw StateError('Groq response missing choices');
    }

    final first = choices.first;
    if (first is! Map) {
      throw StateError('Groq choice is not an object');
    }

    final message = first['message'];
    final content = message is Map ? message['content'] : null;
    final text = '$content'.trim();
    if (text.isEmpty) {
      throw StateError('Empty Groq completion');
    }

    return text;
  }

  Future<bool> _hasInternetConnection() async {
    // Trust the radio. A short DNS probe to example.com often fails on
    // working mobile/Wi-Fi and made wallet insight claim the user was offline.
    final connectivityResults = await Connectivity().checkConnectivity();
    return connectivityResults.any(
      (result) => result != ConnectivityResult.none,
    );
  }
}
