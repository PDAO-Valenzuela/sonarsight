import '../models/savings_goal.dart';
import 'voice_command_service.dart';

/// Offline savings voice intents parsed before any cloud AI call.
enum SavingsOfflineQueryKind {
  balance,
  categoryBalance,
  recentTransactions,
  walletInsight,
}

class SavingsOfflineQuery {
  const SavingsOfflineQuery(this.kind, {this.categoryId});

  final SavingsOfflineQueryKind kind;
  final int? categoryId;
}

class WalletMutationCommand {
  const WalletMutationCommand({
    required this.type,
    required this.amount,
    this.categoryId,
  });

  /// `deposit` or `withdraw`.
  final String type;
  final double amount;
  final int? categoryId;
}

/// Local wallet questions for income, spending, and the savings goal.
enum WalletTrackingAsk {
  income,
  expense,
  summary,
  goalProgress,
  openGoal,
  setGoal,
  clearGoal,
  createGoal,
  contributeGoal,
  listGoals,
}

class WalletTrackingCommand {
  const WalletTrackingCommand(
    this.ask, {
    this.amount,
    this.title,
    this.categoryId,
    this.repeatPeriod,
  });

  final WalletTrackingAsk ask;
  final double? amount;
  final String? title;
  final int? categoryId;
  final GoalRepeatPeriod? repeatPeriod;
}

/// Natural Taglish/English keyword routing for blind-friendly wallet queries.
///
/// Users do not need strict commands — free-form phrases like "magkano na
/// natitira" stay on SQLite. Date and spending questions like "gastos ko
/// kahapon" go to Groq when online.
class SavingsVoiceCommandParser {
  SavingsVoiceCommandParser._();

  static final RegExp _balancePattern = RegExp(
    r'\b('
    r'magkano na|pagkano|magkanu|'
    r'balance|balanse|natitira|natitirang|'
    // Bare "how much" alone is too greedy ("how much for a loan").
    r'how much(?:\s+do\s+i\s+have|\s+(?:is\s+)?(?:my|left|remaining)|'
    r'\s+(?:money|pera|balance|balanse|ipon|savings))|'
    r'what is my balance|check balance|check savings|'
    r'ano ang (balance|balanse|ipon)|ilan ang (pera|ipon)|'
    r'gaano karami|magkanopera|pagkanopera|kanopera'
    r')\b',
    caseSensitive: false,
  );

  /// Loan / credit asks must never collapse into wallet balance.
  static final RegExp _nonBalanceMoneyAskPattern = RegExp(
    r'\b('
    r'loan|utang|umutang|mag\-?utang|borrow|lending|credit|'
    r'interest|interest rate|mortgage|pangako|hulugan'
    r')\b',
    caseSensitive: false,
  );

  /// Spending / date questions must not collapse into "current balance".
  static final RegExp _spendingOverridePattern = RegExp(
    r'\b('
    r'gastos|gastusin|nagastos|ginastos|paggasta|spending|spent|paid|'
    r'kahapon|yesterday|ngayon|today|kanina|'
    r'linggo|week|buwan|month|'
    r'pinakamalaki|pinakamaliit|pinakamababa(?:ng)?|nanggaling|galing|'
    r'saan|where|kailan|when|'
    r'oras|time|bakit|why|paano|how did|'
    r'loan|utang|umutang|mag\-?utang|borrow'
    r')\b',
    caseSensitive: false,
  );

  /// Date / spending questions go to Groq (online) or a date-aware SQLite
  /// fallback. Bare "recent / history / listahan" still lists last transactions.
  static final RegExp _insightDateOrSpendingPattern = RegExp(
    r'\b('
    r'kahapon|yesterday|ngayon|today|kanina|'
    r'linggo|week|buwan|month|'
    r'gastos|gastusin|nagastos|ginastos|paggasta|spending|spent|paid|'
    r'pinakamalaki|pinakamaliit|pinakamababa(?:ng)?|nanggaling|galing|'
    r'saan|where|kailan|when|'
    r'oras|time|bakit|why|paano|how did'
    r')\b',
    caseSensitive: false,
  );

  static final RegExp _historyPattern = RegExp(
    r'\b('
    r'recent|transactions|transaction|history|kasaysayan|'
    r'transaksyon|listahan|huling|last transaction|'
    r'nakaraan|nakaraang|kamakailan'
    r')\b',
    caseSensitive: false,
  );

  static final RegExp _bareRecentListPattern = RegExp(
    r'\b('
    r'recent|history|kasaysayan|listahan|kamakailan|'
    r'huling transaksyon|last transaction|mga transaksyon'
    r')\b',
    caseSensitive: false,
  );

  static final RegExp _foodPattern = RegExp(
    r'\b(pagkain|pangkain|food|kain|pagkain ko|kainan|lutong|grocery)\b',
    caseSensitive: false,
  );
  static final RegExp _transpoPattern = RegExp(
    r'\b(pamasahe|transpo|transportation|transport|commute|jeep|trike|'
    r'bus|sakay)\b',
    caseSensitive: false,
  );
  static final RegExp _billsPattern = RegExp(
    r'\b(bills|bill|pills|pils|bayarin|kuryente|tubig|rent|upa|utilities)\b',
    caseSensitive: false,
  );
  static final RegExp _medicinePattern = RegExp(
    r'\b(gamot|medicine|health|kalusugan|ospital|pharmacy|botika)\b',
    caseSensitive: false,
  );
  static final RegExp _othersPattern = RegExp(
    r'\b(others|other|general|iba|ibang|pangkalahatan|misc|miscellaneous)\b',
    caseSensitive: false,
  );

  static List<({RegExp pattern, int categoryId})> get _categoryPatterns => [
        (pattern: _foodPattern, categoryId: 1),
        (pattern: _transpoPattern, categoryId: 2),
        (pattern: _billsPattern, categoryId: 3),
        (pattern: _medicinePattern, categoryId: 4),
        (pattern: _othersPattern, categoryId: 5),
      ];

  /// Maps free-form speech to a deterministic offline handler or [walletInsight].
  static SavingsOfflineQuery parse(
    String rawInput, {
    Map<int, String>? labels,
  }) {
    final text = VoiceCommandParser.normalize(rawInput).trim().toLowerCase();
    if (text.isEmpty) {
      return const SavingsOfflineQuery(SavingsOfflineQueryKind.walletInsight);
    }

    final categoryId = detectCategoryId(text, labels: labels);
    final spendingAsk = _spendingOverridePattern.hasMatch(text);

    if (categoryId != null &&
        !spendingAsk &&
        (_looksLikeBalanceQuery(text) || _isCategoryOnlyQuery(text))) {
      return SavingsOfflineQuery(
        SavingsOfflineQueryKind.categoryBalance,
        categoryId: categoryId,
      );
    }

    // "magkano ang gastos ko kahapon" is a spending question, not current
    // remaining balance. Only a bare balance ask skips Groq.
    if (_looksLikeBalanceQuery(text) && !spendingAsk) {
      return const SavingsOfflineQuery(SavingsOfflineQueryKind.balance);
    }

    // "Magkano ang nagastos ko kahapon" must go to Groq (or date-aware
    // SQLite), not a dump of the last three mixed deposits.
    if (isDailyBudgetAsk(text)) {
      return const SavingsOfflineQuery(SavingsOfflineQueryKind.walletInsight);
    }
    if (isIncomeSourceAsk(text) ||
        isLowestSpendAsk(text) ||
        isBiggestSpendAsk(text)) {
      return const SavingsOfflineQuery(SavingsOfflineQueryKind.walletInsight);
    }
    if (_insightDateOrSpendingPattern.hasMatch(text) &&
        !_isBareRecentListAsk(text)) {
      return const SavingsOfflineQuery(SavingsOfflineQueryKind.walletInsight);
    }

    if (_historyPattern.hasMatch(text)) {
      return const SavingsOfflineQuery(
        SavingsOfflineQueryKind.recentTransactions,
      );
    }

    if (categoryId != null) {
      return SavingsOfflineQuery(
        SavingsOfflineQueryKind.categoryBalance,
        categoryId: categoryId,
      );
    }

    return const SavingsOfflineQuery(SavingsOfflineQueryKind.walletInsight);
  }

  /// "How much should I spend each day this week so I can save..."
  static bool isDailyBudgetAsk(String rawInput) {
    final text = VoiceCommandParser.normalize(rawInput).trim().toLowerCase();
    if (text.isEmpty) return false;
    final wantsAmount = RegExp(
      r'\b(magkano|ilan|how much|dapat|should|pwede|maaari)\b',
    ).hasMatch(text);
    final spendWord = RegExp(
      r'\b(gastos|gastusin|gumastos|spending|spend|budget)\b',
    ).hasMatch(text);
    final perDay = RegExp(
      r'\b(araw[\s\-]?araw|every day|per day|daily|bawat araw)\b',
    ).hasMatch(text);
    final saveGoal = RegExp(
      r'\b(matipid|makatipid|tipid|makaipon|ipon|save|savings)\b',
    ).hasMatch(text);
    if (perDay && spendWord) return true;
    if (wantsAmount && spendWord && (perDay || saveGoal)) return true;
    if (wantsAmount && perDay && saveGoal) return true;
    return false;
  }

  /// Days to spread remaining balance across for a daily-budget question.
  static int dailyBudgetDayCount(String rawInput) {
    final text = VoiceCommandParser.normalize(rawInput).trim().toLowerCase();
    if (RegExp(r'\b(buwan|month)\b').hasMatch(text)) return 30;
    if (RegExp(r'\b(linggo|week)\b').hasMatch(text)) return 7;
    return 7;
  }

  /// "Saan nanggaling ang pera ko" — income sources by category.
  static bool isIncomeSourceAsk(String rawInput) {
    final text = VoiceCommandParser.normalize(rawInput).trim().toLowerCase();
    if (text.isEmpty) return false;
    return RegExp(
      r'\b('
      r'nanggaling|nangaling|galing\s+ang\s+pera|where.{0,24}(from|come)|'
      r'saan.{0,24}(pera|ipon|kita|income)|source'
      r')\b',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// "Magkano yung pinakamababang ginastos ko at saan"
  static bool isLowestSpendAsk(String rawInput) {
    final text = VoiceCommandParser.normalize(rawInput).trim().toLowerCase();
    if (text.isEmpty) return false;
    return RegExp(
      r'\b('
      r'pinaka[\s\-]?mababa(?:ng)?|pinakamaliit|lowest|least\s+spend|'
      r'smallest\s+(spend|expense|gastos)'
      r')\b',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// "What's my biggest spending" / "pinakamalaking gastos"
  static bool isBiggestSpendAsk(String rawInput) {
    final text = VoiceCommandParser.normalize(rawInput).trim().toLowerCase();
    if (text.isEmpty) return false;
    return RegExp(
      r'\b('
      r'pinaka[\s\-]?malaki(?:ng)?(?:\s+gastos)?|'
      r'biggest(?:\s+(?:spend|spending|expense|gastos))?|'
      r'highest(?:\s+(?:spend|spending|expense|gastos))?|'
      r'most\s+(?:spent|spending|expensive)|'
      r'top\s+(?:spend|spending|expense|category)'
      r')\b',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// True when the utterance is a wallet / spending / history ask — not
  /// leftover STT noise that should be answered with "Paki-ulit?".
  static bool looksLikeWalletUtterance(String rawInput) {
    final text = VoiceCommandParser.normalize(rawInput).trim().toLowerCase();
    if (text.isEmpty) return false;
    if (VoiceCommandParser.isHelpCommand(text)) return false;
    final nav = VoiceCommandParser.parseGlobalNavIntent(text);
    if (nav != null && nav != 'history' && nav != 'savings') return false;
    if (_balancePattern.hasMatch(text) || _looksLikeBalanceQuery(text)) {
      return true;
    }
    if (isDailyBudgetAsk(text)) return true;
    if (isIncomeSourceAsk(text) ||
        isLowestSpendAsk(text) ||
        isBiggestSpendAsk(text)) {
      return true;
    }
    if (RegExp(
      r'\b('
      r'gastos|gastusin|nagastos|ginastos|paggasta|spending|spent|paid|'
      r'balance|balanse|natitira|magkano|ipon|wallet|alkansya|'
      r'recent|history|kasaysayan|transaksyon|transaction|'
      r'listahan|kamakailan|pinakamalaki|pinakamaliit|pinakamababa(?:ng)?|'
      r'nanggaling|galing|saan|where|pera|'
      r'naipon|naitabi|'
      r'kahapon|yesterday|ngayon|today|kanina|'
      r'araw|linggo|buwan|days?|weeks?|months?'
      r')\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return true;
    }
    if (detectCategoryId(text) != null &&
        (_looksLikeBalanceQuery(text) ||
            _spendingOverridePattern.hasMatch(text))) {
      return true;
    }
    return false;
  }

  static bool _isBareRecentListAsk(String text) {
    if (!_bareRecentListPattern.hasMatch(text)) return false;
    return !RegExp(
      r'\b(kahapon|yesterday|ngayon|today|linggo|week|buwan|month|'
      r'gastos|nagastos|ginastos|paggasta|spending|spent|paid|magkano)\b',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// True for remaining-balance asks, including STT merges like "pagkanopera".
  /// Does not treat every "magkano" / "pera" as current balance.
  static bool _looksLikeBalanceQuery(String text) {
    if (_nonBalanceMoneyAskPattern.hasMatch(text)) return false;
    if (_spendingOverridePattern.hasMatch(text) &&
        !RegExp(
          r'\b(balance|balanse|natitira|natitirang|ipon|savings)\b',
          caseSensitive: false,
        ).hasMatch(text)) {
      // "magkano ang gastos" / "how much spent" are not remaining balance.
      if (RegExp(
        r'\b(gastos|gastusin|nagastos|ginastos|spending|spent|paid|loan|utang)\b',
        caseSensitive: false,
      ).hasMatch(text)) {
        return false;
      }
    }
    if (_balancePattern.hasMatch(text)) return true;
    // Bare "magkano" / "how much" alone → balance. With other topics → not.
    if (RegExp(r'^(magkano|pagkano|magkanu|how much)[\s.?!]*$',
            caseSensitive: false)
        .hasMatch(text.trim())) {
      return true;
    }
    if (RegExp(r'\bmagkano\b').hasMatch(text) &&
        !_spendingOverridePattern.hasMatch(text) &&
        !_nonBalanceMoneyAskPattern.hasMatch(text)) {
      // Require wallet leftover cues when the phrase continues.
      return RegExp(
        r'\b(pera|ipon|balanse|balance|natitira|savings|ko|left|have)\b',
        caseSensitive: false,
      ).hasMatch(text);
    }
    final compact = text.replaceAll(' ', '');
    if (RegExp(
      r'(pagkano|magkano|magkanu|ilan|gaano).{0,8}(pera|ipon|balanse)|'
      r'(pagkanopera|magkanopera|kanopera)',
    ).hasMatch(compact) &&
        !_spendingOverridePattern.hasMatch(text) &&
        !_nonBalanceMoneyAskPattern.hasMatch(text)) {
      return true;
    }
    return false;
  }

  static final RegExp _mutationDeposit = RegExp(
    r'\b(magdagdag|dagdag(?:an)?|idadagdag|i[\s-]?dagdag|deposit|add(?:\s+(?:money|to))?)\b',
    caseSensitive: false,
  );
  static final RegExp _mutationWithdraw = RegExp(
    r'\b(bawasan|bawas(?:an)?|magbawas|i[\s-]?bawas|withdraw|gastos|gastusin|expense|spend|subtract|deduct)\b',
    caseSensitive: false,
  );

  /// "dagdag mo ng 58 pesos ang food" / "bawasan ng 58 ung pera ko sa pagkain".
  static WalletMutationCommand? parseWalletMutation(
    String rawInput, {
    Map<int, String>? labels,
  }) {
    final text = VoiceCommandParser.normalize(rawInput).trim();
    if (text.isEmpty) return null;
    final isDeposit = _mutationDeposit.hasMatch(text);
    final isWithdraw = _mutationWithdraw.hasMatch(text);
    if (!isDeposit && !isWithdraw) return null;
    if (RegExp(
      r'\b(magkano|saan|kailan|bakit|paano|ilan|gaano)\b',
    ).hasMatch(text)) {
      return null;
    }
    final withAmounts = _canonicalizeSpokenAmounts(text);
    final amount = parseMoneyAmount(withAmounts);
    if (amount == null || amount <= 0) return null;
    return WalletMutationCommand(
      type: _lastMutationType(text, isDeposit: isDeposit, isWithdraw: isWithdraw),
      amount: amount,
      categoryId: detectCategoryId(text, labels: labels),
    );
  }

  /// When both add and subtract words appear, the last verb wins.
  static String _lastMutationType(
    String text, {
    required bool isDeposit,
    required bool isWithdraw,
  }) {
    if (isDeposit && isWithdraw) {
      var lastDeposit = -1;
      var lastWithdraw = -1;
      for (final match in _mutationDeposit.allMatches(text)) {
        lastDeposit = match.end;
      }
      for (final match in _mutationWithdraw.allMatches(text)) {
        lastWithdraw = match.end;
      }
      return lastWithdraw > lastDeposit ? 'withdraw' : 'deposit';
    }
    return isWithdraw ? 'withdraw' : 'deposit';
  }

  static final RegExp _genericWalletNoun = RegExp(
    r'^(pera|ipon|savings|saving|account|wallet|money|balanse|balance|'
    r'ko|mo|my|the|a|an|pesos?|php|akin|iyo)$',
  );

  /// True when the utterance names a category-like noun that is not one of
  /// the five wallet buckets (e.g. "ung laruan").
  static bool mentionsUnknownCategory(String rawInput) {
    if (detectCategoryId(rawInput) != null) return false;
    final text = VoiceCommandParser.normalize(rawInput);
    for (final match in RegExp(
      r'\b(?:sa|ung|yung|ang|kay|para\s+sa|to)\s+([a-z]+)\b',
    ).allMatches(text)) {
      final noun = match.group(1) ?? '';
      if (noun.isEmpty || _genericWalletNoun.hasMatch(noun)) continue;
      if (RegExp(r'^\d').hasMatch(noun)) continue;
      return true;
    }
    return false;
  }

  static String _canonicalizeSpokenAmounts(String text) {
    const words = <String, String>{
      'bente': '20',
      'beinte': '20',
      'twenty': '20',
      'singko': '5',
      'cinco': '5',
      'five': '5',
      'diyes': '10',
      'dyes': '10',
      'ten': '10',
      'fifty': '50',
      'limampu': '50',
      'thirty': '30',
      'tatlumpu': '30',
      'forty': '40',
      'apatnapu': '40',
      'sixty': '60',
      'animnapu': '60',
      'seventy': '70',
      'pitumpu': '70',
      'eighty': '80',
      'walumpu': '80',
      'ninety': '90',
      'siyamnapu': '90',
      'isang daan': '100',
      'one hundred': '100',
      'isangdaan': '100',
      'dalawang daan': '200',
      'two hundred': '200',
      'limang daan': '500',
      'five hundred': '500',
      'isang libo': '1000',
      'one thousand': '1000',
    };
    var out = text;
    for (final entry in words.entries) {
      out = out.replaceAllMapped(
        RegExp('\\b${entry.key}\\b'),
        (_) => entry.value,
      );
    }
    // normalize() turns "1,000" into "1 000" — glue thousand groups back.
    return _joinGroupedThousands(out);
  }

  /// "1 000" / "1,000" / "12 345.50" → a single digit string.
  static String _joinGroupedThousands(String text) {
    return text.replaceAllMapped(
      RegExp(r'\b(\d{1,3}(?:[ ,]\d{3})+)(?:\.(\d{1,2}))?\b'),
      (match) {
        final whole = match.group(1)!.replaceAll(RegExp(r'[ ,]'), '');
        final decimals = match.group(2);
        return decimals == null ? whole : '$whole.$decimals';
      },
    );
  }

  /// First money-like number in [text], after thousand-group repair.
  ///
  /// Handles STT/normalize turning `1,000` into `1 000`.
  static double? parseMoneyAmount(String text) {
    final joined = _joinGroupedThousands(text.replaceAll(',', ' '));
    final match = RegExp(r'(\d+(?:\.\d{1,2})?)').firstMatch(joined);
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  /// "dalawang araw" / "last 2 days" — calendar-day window for wallet asks.
  static int? parseRecentDayCount(String rawInput) {
    final text = VoiceCommandParser.normalize(rawInput);
    if (text.isEmpty) return null;
    final mapped = <RegExp, int>{
      RegExp(r'\b(isang|one|1)\s+(araw|day)\b'): 1,
      RegExp(r'\b(dalawang|two|2)\s+(araw|days?)\b'): 2,
      RegExp(r'\b(tatlong|three|3)\s+(araw|days?)\b'): 3,
      RegExp(r'\b(apat na|four|4)\s+(araw|days?)\b'): 4,
      RegExp(r'\b(limang|five|5)\s+(araw|days?)\b'): 5,
      RegExp(r'\b(anim na|six|6)\s+(araw|days?)\b'): 6,
      RegExp(r'\b(pitong|seven|7)\s+(araw|days?)\b'): 7,
    };
    for (final entry in mapped.entries) {
      if (entry.key.hasMatch(text)) return entry.value;
    }
    return null;
  }

  /// Returns a default category id when the utterance names one category.
  static int? detectCategoryId(
    String text, {
    Map<int, String>? labels,
  }) {
    if (labels != null && labels.isNotEmpty) {
      final fromLabels = VoiceCommandParser.parseCategoryChoiceWithLabels(
        text,
        labels,
      );
      if (fromLabels != null) return fromLabels;
    }
    final normalized = VoiceCommandParser.normalize(text).trim().toLowerCase();
    if (normalized.isEmpty) return null;

    for (final entry in _categoryPatterns) {
      if (entry.pattern.hasMatch(normalized)) {
        return entry.categoryId;
      }
    }
    return null;
  }

  /// Income, all-time spending, or savings-goal asks. Null leaves the
  /// utterance on the existing balance / mutation / insight path.
  ///
  /// A date word ("kahapon", "this week") is not stolen from wallet insight.
  static WalletTrackingCommand? parseTracking(String rawInput) {
    final normalized = VoiceCommandParser.normalize(rawInput).trim();
    if (normalized.isEmpty) return null;
    final text = _canonicalizeSpokenAmounts(normalized);

    final dated = RegExp(
      r'\b(kahapon|yesterday|ngayon|today|kanina|linggo|week|buwan|month|taon|year)\b',
      caseSensitive: false,
    ).hasMatch(text);

    final mentionsGoal = RegExp(
      r'\b(goal|target|layunin|goals|mga layunin)\b',
      caseSensitive: false,
    ).hasMatch(text);
    if (mentionsGoal) {
      if (RegExp(
        r'\b(clear|remove|delete|dismiss|burahin|alisin|erase|bura|tanggalin)\b',
        caseSensitive: false,
      ).hasMatch(text)) {
        return const WalletTrackingCommand(WalletTrackingAsk.clearGoal);
      }
      if (RegExp(
        r'\b(list|mga layunin|all goals|lahat ng layunin|show goals)\b',
        caseSensitive: false,
      ).hasMatch(text)) {
        return const WalletTrackingCommand(WalletTrackingAsk.listGoals);
      }
      final amount = parseMoneyAmount(text);
      final title = _extractGoalTitle(text);
      final repeatPeriod = parseGoalRepeatPeriod(text);
      final isContribute = RegExp(
        r'\b(add|dagdag|idadagdag|contribute|ilagay|magdagdag)\b',
        caseSensitive: false,
      ).hasMatch(text);
      final isCreate = RegExp(
        r'\b(new|bagong|create|gumawa|mag\-?set|set|itakda|reach|abot)\b',
        caseSensitive: false,
      ).hasMatch(text);
      final categoryId = detectCategoryId(text);
      if (isContribute && amount != null) {
        return WalletTrackingCommand(
          WalletTrackingAsk.contributeGoal,
          amount: amount,
          title: title,
          categoryId: categoryId,
        );
      }
      if ((isCreate ||
              title != null ||
              categoryId != null ||
              repeatPeriod != null) &&
          amount != null) {
        return WalletTrackingCommand(
          WalletTrackingAsk.createGoal,
          amount: amount,
          title: title,
          categoryId: categoryId,
          repeatPeriod: repeatPeriod,
        );
      }
      if (amount != null) {
        return WalletTrackingCommand(
          WalletTrackingAsk.setGoal,
          amount: amount,
          categoryId: categoryId,
          repeatPeriod: repeatPeriod,
        );
      }
      if (RegExp(
        r'\b(open|settings|itakda|buksan|set|change|palitan)\b',
        caseSensitive: false,
      ).hasMatch(text)) {
        return const WalletTrackingCommand(WalletTrackingAsk.openGoal);
      }
      if (RegExp(
        r'\b(progress|gaano|kalapit|status|nasaan|where|check|ano|what|balance|balanse|magkano|how much)\b',
        caseSensitive: false,
      ).hasMatch(text)) {
        return const WalletTrackingCommand(WalletTrackingAsk.goalProgress);
      }
      return const WalletTrackingCommand(WalletTrackingAsk.openGoal);
    }

    if (dated) return null;

    if (RegExp(
      r'^(income|kita)$|\b(total income|kabuuang kita|money in|pumasok na pera|how much income|magkano ang kita)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return const WalletTrackingCommand(WalletTrackingAsk.income);
    }
    if (RegExp(
      r'\b(total expenses|total gastos|kabuuang gastos|all expenses|lahat ng gastos)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return const WalletTrackingCommand(WalletTrackingAsk.expense);
    }
    if (RegExp(
      r'\b(income and balance|kita at balanse|kita at balance|wallet summary|buod ng pitaka|buod ng wallet)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return const WalletTrackingCommand(WalletTrackingAsk.summary);
    }
    return null;
  }

  /// Daily / weekly / monthly from phrases like "set a weekly goal of 500".
  static GoalRepeatPeriod? parseGoalRepeatPeriod(String text) {
    final normalized = VoiceCommandParser.normalize(text);
    if (RegExp(
      r'\b(daily|everyday|every\s+day|each\s+day|araw[- ]?araw|'
      r'araw\-?araw|araw)\b',
      caseSensitive: false,
    ).hasMatch(normalized)) {
      return GoalRepeatPeriod.daily;
    }
    if (RegExp(
      r'\b(weekly|weeky|wekkly|wekly|every\s+week|each\s+week|'
      r'lingguhan|linggo)\b',
      caseSensitive: false,
    ).hasMatch(normalized)) {
      return GoalRepeatPeriod.weekly;
    }
    if (RegExp(
      r'\b(monthly|every\s+month|each\s+month|buwanan|buwan)\b',
      caseSensitive: false,
    ).hasMatch(normalized)) {
      return GoalRepeatPeriod.monthly;
    }
    if (RegExp(
      r'\b(one[\s-]?time|once|isang\s+beses)\b',
      caseSensitive: false,
    ).hasMatch(normalized)) {
      return GoalRepeatPeriod.once;
    }
    return null;
  }

  /// Pulls a short goal name from phrases like "new goal telepono 5000".
  static String? _extractGoalTitle(String text) {
    final match = RegExp(
      r'\b(?:new|bagong|create|set|itakda)?\s*(?:a\s+|an\s+)?'
      r'(?:daily|weekly|weeky|wekkly|monthly|one[\s-]?time|once|araw[- ]?araw|'
      r'lingguhan|buwanan)?\s*'
      r'(?:goal|layunin|target)\s+'
      r'([a-zA-ZÀ-ÿ0-9]+(?:\s+[a-zA-ZÀ-ÿ0-9]+){0,3})',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    var title = (match.group(1) ?? '').trim();
    title = title
        .replaceAll(RegExp(r'\b\d+(?:\.\d+)?\b'), ' ')
        .replaceAll(
          RegExp(
            r'\b('
            r'pesos?|piso|php|bills?|amount|halaga|na|ng|sa|to|for|para|'
            r'of|reach|abot|target|goal|layunin|'
            r'daily|weekly|weeky|wekkly|monthly|once|one|time|'
            r'araw|linggo|buwan|araw[- ]?araw|lingguhan|buwanan|'
            r'food|pagkain|transpo|pamasahe|gamot|medicine|others|other|'
            r'general|iba'
            r')\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.length < 2) return null;
    return title;
  }

  static bool _isCategoryOnlyQuery(String text) {
    final stripped = text
        .replaceAll(_balancePattern, ' ')
        .replaceAll(RegExp(r'\b(for|sa|ng|ko|my|the|a|an|para)\b'), ' ')
        .trim();
    if (stripped.isEmpty) return true;
    return _categoryPatterns.any((entry) => entry.pattern.hasMatch(stripped));
  }
}
