import 'package:flutter/foundation.dart';

import '../utils/app_strings.dart';

/// Rewrites currency symbols as words for speech.
///
/// TTS voices either skip "\u20b1" or read it as an unrelated character, so
/// "\u20b11050" came out as a bare "1050" or worse. Handled centrally because
/// the glyph is used in strings across several screens.
String spellOutCurrency(String input) {
  if (!input.contains('\u20b1') && !input.contains('\u00e2\u201a\u00b1')) {
    return input;
  }
  final word = AppStrings.get('currency_spoken');
  return input
      // Mis-encoded peso sign that survived an earlier edit.
      .replaceAll('\u00e2\u201a\u00b1', '\u20b1')
      // "₱1,050.00" -> "1,050.00 pesos" (denomination then unit).
      .replaceAllMapped(
        RegExp(r'\u20b1\s*(\d[\d,]*(?:\.\d+)?)'),
        (match) => '${match.group(1)} $word',
      )
      // A lone symbol with no number attached.
      .replaceAll('\u20b1', ' $word ');
}

/// Joins items for speech / TalkBack without a comma, which Filipino
/// TalkBack reads as "kuwit" and English TalkBack as "comma".
String joinSpokenList(Iterable<String> parts) {
  final items = parts
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (items.isEmpty) return '';
  if (items.length == 1) return items.first;
  final andWord = AppStrings.get('word_and');
  if (items.length == 2) return '${items[0]} $andWord ${items[1]}';
  return '${items.sublist(0, items.length - 1).join(' ')} $andWord ${items.last}';
}

/// TalkBack / TTS label. Same as [compactTtsMessage]; use on Semantics.
String a11yText(String input) => compactTtsMessage(input);

/// Builds one TalkBack [Semantics.label] from [label] and optional [hint].
///
/// Android TalkBack joins a separate label and hint with a comma, and
/// Filipino TalkBack reads that comma as "kuwit". Never pass both to
/// [Semantics]; fold the hint into this string and leave [Semantics.hint]
/// null.
String? talkBackLabel(String? label, {String? hint}) {
  final parts = <String>[
    if (label != null) a11yText(label),
    if (hint != null) a11yText(hint),
  ].where((part) => part.isNotEmpty).toList(growable: false);
  if (parts.isEmpty) return null;
  if (parts.length == 1) return parts.first;
  return a11yText(parts.join('. '));
}

/// Non-null [talkBackLabel] for call sites that already have a string.
String talkBackText(String label, {String? hint}) {
  return talkBackLabel(label, hint: hint) ?? '';
}

/// Spoken month name for the active language (1–12).
String localizedMonthName(int month, {bool short = false}) {
  final m = month.clamp(1, 12);
  return AppStrings.get(short ? 'month_${m}_short' : 'month_$m');
}

/// Display date such as "May 18, 2026" / "Mayo 18, 2026".
String formatConversationalDate(DateTime date) {
  return '${localizedMonthName(date.month)} ${date.day}, ${date.year}';
}

/// Short date with time, e.g. "May 18, 2026 · 3:04 PM".
String formatWhenDateTime(DateTime date) {
  final hour12 = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  final period = date.hour >= 12 ? 'PM' : 'AM';
  return '${localizedMonthName(date.month, short: true)} ${date.day}, ${date.year} · $hour12:$minute $period';
}

/// Position in a picker list. Uses digits so Tagalog TalkBack says
/// "2 sa 3" instead of mixing "dalawa of tatlo".
String talkBackItemPosition({
  required String label,
  required int index,
  required int count,
}) {
  return talkBackText(
    AppStrings.get(
      'item_position',
      params: {'label': label, 'index': '$index', 'count': '$count'},
    ),
  );
}

const Set<int> pesoCoinDenominations = {1, 5, 10};
const Set<int> pesoSpokenDenominations = {
  1,
  5,
  10,
  20,
  50,
  100,
  200,
  500,
  1000,
};

/// Number words for a peso denomination, without "bill" / "piso".
String spokenPesoAmount(int amount) {
  if (!pesoSpokenDenominations.contains(amount)) return '$amount';
  return AppStrings.get('peso_spoken_$amount');
}

String spokenCountWord(int count) {
  if (count >= 1 && count <= 10) {
    return AppStrings.get('count_spoken_$count');
  }
  return '$count';
}

/// "isang 500 pesos" — count word + numeral, not "500 Pesos, 1 piraso".
String spokenReportQty({required int value, required int count}) {
  return AppStrings.get(
    'report_qty_spoken',
    params: {
      'count': spokenCountWord(count <= 0 ? 1 : count),
      'value': '$value',
    },
  );
}

/// Slow, letter-by-letter case number for TTS / TalkBack.
String spokenCaseNumber(String caseId) {
  final parts = caseId.trim().split(RegExp(r'[-_\s]+'));
  if (parts.isEmpty || (parts.length == 1 && parts.first.isEmpty)) {
    return caseId.trim();
  }
  return parts
      .map((part) => part.split('').join(' '))
      .where((part) => part.isNotEmpty)
      .join('. ');
}

/// Whole-peso totals for TalkBack / TTS so 1219 is not "twelve nineteen".
String spokenInteger(int amount) {
  if (AppStrings.activeLanguage == 'en') {
    return _spokenIntegerEn(amount);
  }
  return _spokenIntegerTl(amount);
}

String _spokenIntegerEn(int amount) {
  if (amount < 0) return 'negative ${_spokenIntegerEn(-amount)}';
  if (amount == 0) return 'zero';
  if (amount >= 1000000) return '$amount';
  const ones = [
    '',
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
    'eleven',
    'twelve',
    'thirteen',
    'fourteen',
    'fifteen',
    'sixteen',
    'seventeen',
    'eighteen',
    'nineteen',
  ];
  const tens = [
    '',
    '',
    'twenty',
    'thirty',
    'forty',
    'fifty',
    'sixty',
    'seventy',
    'eighty',
    'ninety',
  ];
  String belowHundred(int n) {
    if (n < 20) return ones[n];
    final ten = n ~/ 10;
    final one = n % 10;
    if (one == 0) return tens[ten];
    return '${tens[ten]} ${ones[one]}';
  }

  String belowThousand(int n) {
    final hundreds = n ~/ 100;
    final rem = n % 100;
    if (hundreds == 0) return belowHundred(rem);
    if (rem == 0) return '${ones[hundreds]} hundred';
    return '${ones[hundreds]} hundred ${belowHundred(rem)}';
  }

  final thousands = amount ~/ 1000;
  final rest = amount % 1000;
  if (thousands == 0) return belowThousand(rest);
  final head = thousands == 1 ? 'one thousand' : '${belowThousand(thousands)} thousand';
  if (rest == 0) return head;
  return '$head ${belowThousand(rest)}';
}

String _spokenIntegerTl(int amount) {
  if (amount < 0) return 'negatibong ${_spokenIntegerTl(-amount)}';
  if (amount == 0) return 'sero';
  if (amount >= 1000000) return '$amount';
  const ones = [
    '',
    'isa',
    'dalawa',
    'tatlo',
    'apat',
    'lima',
    'anim',
    'pito',
    'walo',
    'siyam',
  ];
  const teens = [
    'sampu',
    'labing isa',
    'labindalawa',
    'labintatlo',
    'labing apat',
    'labinlima',
    'labing anim',
    'labimpito',
    'labingwalo',
    'labinsiyam',
  ];
  const tens = [
    '',
    '',
    'dalawampu',
    'tatlumpu',
    'apatnapu',
    'limampu',
    'animnapu',
    'pitumpu',
    'walumpu',
    'siyamnapu',
  ];
  const hundreds = [
    '',
    'isang daan',
    'dalawang daan',
    'tatlong daan',
    'apat na daan',
    'limang daan',
    'anim na daan',
    'pitong daan',
    'walong daan',
    'siyam na daan',
  ];

  String belowHundred(int n) {
    if (n < 10) return ones[n];
    if (n < 20) return teens[n - 10];
    final ten = n ~/ 10;
    final one = n % 10;
    if (one == 0) return tens[ten];
    return '${tens[ten]} at ${ones[one]}';
  }

  String belowThousand(int n) {
    final hundred = n ~/ 100;
    final rem = n % 100;
    if (hundred == 0) return belowHundred(rem);
    if (rem == 0) return hundreds[hundred];
    return '${hundreds[hundred]} at ${belowHundred(rem)}';
  }

  final thousands = amount ~/ 1000;
  final rest = amount % 1000;
  if (thousands == 0) return belowThousand(rest);
  final head = thousands == 1
      ? 'isang libo'
      : '${belowThousand(thousands)} libo';
  if (rest == 0) return head;
  return '$head at ${belowThousand(rest)}';
}

/// Rewrites peso amounts in a sentence so TalkBack does not digit-spell them.
///
/// Speaks denomination then unit: "five hundred pesos".
String rewriteMoneyAmountsForSpeech(String input) {
  final unitWord = AppStrings.get('currency_spoken');
  return input.replaceAllMapped(
    RegExp(
      r'(?:'
      r'(?:(?:pesos?|piso|php)\s+)|' // unit-first already → flip
      r'(?:\u20b1\s*)' // peso glyph
      r')?'
      r'(\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?'
      r'(?:\s*(?:pesos?|piso|php))?', // unit-after
      caseSensitive: false,
    ),
    (match) {
      final raw = match.group(1)!.replaceAll(',', '');
      final number = int.tryParse(raw.split('.').first);
      if (number == null) return match.group(0)!;
      final spoken = spokenInteger(number);
      final full = match.group(0)!;
      final hasUnit = RegExp(
        r'pesos?|piso|php|\u20b1',
        caseSensitive: false,
      ).hasMatch(full);
      if (!hasUnit) return spoken;
      return '$spoken $unitWord';
    },
  );
}

/// Localized phrase for one denomination group.
///
/// Tagalog omits "bill" and uses number words so TalkBack does not mix
/// English "one" with Filipino "isang daan".
String spokenDenominationPhrase({
  required int amount,
  required int count,
  bool? isCoin,
}) {
  final coin = isCoin ?? pesoCoinDenominations.contains(amount);
  final amountSpeech = spokenPesoAmount(amount);
  if (count <= 1) {
    return AppStrings.get(
      coin ? 'denom_coin_spoken' : 'denom_bill_spoken',
      params: {'amount': amountSpeech},
    );
  }
  return AppStrings.get(
    coin ? 'denom_coins_spoken' : 'denom_bills_spoken',
    params: {'count': spokenCountWord(count), 'amount': amountSpeech},
  );
}

/// "{amount} piso/pesos" for totals, using words for known bills.
String spokenMoneyTotal(int total) {
  final unit = AppStrings.get('currency_spoken');
  if (pesoSpokenDenominations.contains(total)) {
    return '${spokenPesoAmount(total)} $unit';
  }
  return '$total $unit';
}

/// Removes punctuation that TTS and TalkBack pronounce out loud.
///
/// Filipino voices read a stray or doubled period as "tuldok", and both
/// Filipino TalkBack ("kuwit") and English TalkBack ("comma") speak `,`.
/// Building messages by joining localized strings makes this easy to
/// reintroduce, so it is scrubbed centrally rather than per caller.
String sanitizeSpokenPunctuation(String input) {
  var text = input;

  // 1,000 / 1,050.50 — grouping commas are not a spoken pause.
  for (var i = 0; i < 4; i++) {
    final next = text.replaceAllMapped(
      RegExp(r'(\d),(\d{3})'),
      (match) => '${match.group(1)}${match.group(2)}',
    );
    if (next == text) break;
    text = next;
  }

  // 2:30 PM — avoid "colon" / "tuldok kuwit".
  text = text.replaceAllMapped(
    RegExp(r'(\d):(\d{2})'),
    (match) => '${match.group(1)} ${match.group(2)}',
  );

  // Tagalog / Taglish, oo/hindi.
  final orWord = AppStrings.get('word_or');
  text = text.replaceAllMapped(
    RegExp(r'(\S)\s*/\s*(\S)'),
    (match) => '${match.group(1)} $orWord ${match.group(2)}',
  );

  // "confirm, or no" stays one clause.
  text = text.replaceAll(RegExp(r',\s+or\s+'), ' or ');
  text = text.replaceAll(RegExp(r',\s+o\s+'), ' o ');

  // Remaining list commas become a pause, never "kuwit" / "comma".
  text = text.replaceAll(',', '.');
  text = text.replaceAll(':', '.');
  text = text.replaceAll(';', '.');
  text = text.replaceAll(RegExp(r'[()]'), ' ');

  text = text
      // ".." / ". ." / "?." -> a single terminator.
      .replaceAllMapped(
        RegExp(r'([.!?…])(?:[ \t]*[.!?…])+'),
        (match) => match.group(1)!,
      )
      // Mixed pairs such as ".?" already collapsed above.
      .replaceAllMapped(RegExp(r',[ \t]*([.!?…])'), (match) => match.group(1)!)
      .replaceAllMapped(RegExp(r'([.!?…])[ \t]*,'), (match) => match.group(1)!);

  // Reattach a mark that drifted away from its word, so the sentence break
  // survives for pacing instead of being dropped.
  text = text.replaceAllMapped(
    RegExp(r'\s+([.!?…])'),
    (match) => match.group(1)!,
  );
  // Only a leading mark can still be on its own, and it has nothing to end.
  text = text.replaceAll(RegExp(r'^[\s.!?…]+'), '');
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String compactTtsMessage(String input, {int maxWords = 400}) {
  final normalized = sanitizeSpokenPunctuation(
    rewriteMoneyAmountsForSpeech(spellOutCurrency(input)),
  );
  if (normalized.isEmpty) return normalized;

  final words = normalized.split(' ').where((word) => word.isNotEmpty).toList();
  if (words.length <= maxWords) return normalized;

  debugPrint(
    '[TTS] compactTtsMessage truncated from ${words.length} to $maxWords words',
  );
  return words.take(maxWords).join(' ');
}

/// Splits a spoken message on sentence / line breaks only.
/// Avoids comma splits so pacing stays natural.
List<String> splitSpeechChunks(String input) {
  final normalized = compactTtsMessage(input);
  if (normalized.isEmpty) return const [];

  final parts = normalized
      .split(RegExp(r'(?<=[.!?…])\s+|\n+'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList(growable: false);

  if (parts.isEmpty) return [normalized];
  return parts;
}

class TtsOpeningGuard {
  static bool _openingAnnouncementActive = false;
  static DateTime? _openingStartedAt;
  static bool _skipNextScreenEntry = false;
  static bool _userInteractionPending = false;
  static bool _skipNextHomeWelcome = false;
  static DateTime? _skipHomeWelcomeAt;
  static DateTime? _protectSpeechUntil;
  static String? _lastSpokenPhrase;
  static DateTime? _lastSpokenPhraseAt;
  static const Duration _openingTtl = Duration(seconds: 8);
  static const Duration _skipHomeWelcomeTtl = Duration(seconds: 6);
  static const Duration _speechProtectWindow = Duration(seconds: 3);
  /// Same line must not loop from probe / resume / setState double-fires.
  /// A fresh user action ([noteUserInteraction]) may re-speak immediately.
  static const Duration identicalPhraseCooldown = Duration(milliseconds: 3200);

  static const List<String> _destinationGuideKeys = [
    'guide_home',
    'guide_camera',
    'guide_savings',
    'guide_settings',
    'guide_accessibility',
    'guide_rename',
    'guide_report',
    'guide_history',
    'guide_wallet_check',
    'open_home',
    'open_camera',
    'open_wallet',
    'open_wallet_check',
    'open_settings',
    'open_report',
    'open_history',
    'open_rename',
    'open_select_money',
    'open_barangay',
    'open_period',
    'open_category_filter',
  ];

  static bool isOpeningAnnouncement(String text) {
    final normalized = text.trim().toLowerCase();
    if (normalized.startsWith('opening ') ||
        normalized.startsWith('binubuksan ')) {
      return true;
    }
    final compact = compactTtsMessage(text).toLowerCase();
    if (compact.isEmpty) return false;
    for (final key in _destinationGuideKeys) {
      if (compact == compactTtsMessage(AppStrings.get(key)).toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  static void noteUserInteraction() {
    _userInteractionPending = true;
    _openingAnnouncementActive = false;
    _openingStartedAt = null;
    // Allow the next speak to repeat the same phrase after a deliberate tap/voice.
    _lastSpokenPhrase = null;
    _lastSpokenPhraseAt = null;
  }

  static bool consumeUserInteractionInterrupt() {
    if (!_userInteractionPending) return false;
    _userInteractionPending = false;
    return true;
  }

  static void beginIfOpening(String text) {
    if (!isOpeningAnnouncement(text)) return;
    _openingAnnouncementActive = true;
    _openingStartedAt = DateTime.now();
    // Do not set [_skipNextScreenEntry] here. Each destination speaks its own
    // short open cue; auto-skip from beginIfOpening caused silent screen opens
    // when the prior cue died mid-navigation.
  }

  /// Kept for call sites that announce navigation. Opening skip uses
  /// [beginIfOpening] only, so going back cannot mute the next screen.
  static void markNavigationSpoken() {}

  /// Explicit skip only — used when a navigator cue is confirmed playing.
  static void markSkipNextScreenEntry() {
    _skipNextScreenEntry = true;
  }

  /// Skip a destination's opening/guide only when explicitly marked and the
  /// navigator cue is still protected. Stale skips must not mute the next screen.
  static bool shouldSkipScreenEntry() {
    if (!_skipNextScreenEntry) return false;
    _skipNextScreenEntry = false;
    return shouldProtectSpeech();
  }

  /// Keeps "Bumabalik..." alive when the leaving screen's dispose tries to
  /// stop TTS.
  static void protectSpeech() {
    _protectSpeechUntil = DateTime.now().add(_speechProtectWindow);
  }

  static void clearSpeechProtection() {
    _protectSpeechUntil = null;
  }

  static bool shouldProtectSpeech() {
    final until = _protectSpeechUntil;
    if (until == null) return false;
    if (DateTime.now().isBefore(until)) return true;
    _protectSpeechUntil = null;
    return false;
  }

  /// Home should not replay the full welcome right after a child said
  /// "Bumabalik sa home."
  static void markSkipNextHomeWelcome() {
    _skipNextHomeWelcome = true;
    _skipHomeWelcomeAt = DateTime.now();
  }

  static bool consumeSkipHomeWelcome() {
    if (!_skipNextHomeWelcome) return false;
    final markedAt = _skipHomeWelcomeAt;
    _skipNextHomeWelcome = false;
    _skipHomeWelcomeAt = null;
    if (markedAt != null &&
        DateTime.now().difference(markedAt) > _skipHomeWelcomeTtl) {
      return false;
    }
    return true;
  }

  static void clear() {
    _openingAnnouncementActive = false;
    _openingStartedAt = null;
  }

  /// Record a phrase that was handed to TTS / TalkBack.
  static void rememberSpoken(String text) {
    final normalized = text.trim();
    if (normalized.isEmpty) return;
    _lastSpokenPhrase = normalized;
    _lastSpokenPhraseAt = DateTime.now();
  }

  /// True when [text] was just spoken and should not be restarted.
  static bool isRecentIdenticalPhrase(String text) {
    final normalized = text.trim();
    if (normalized.isEmpty || _lastSpokenPhrase == null) return false;
    if (_lastSpokenPhrase != normalized) return false;
    final at = _lastSpokenPhraseAt;
    if (at == null) return false;
    return DateTime.now().difference(at) < identicalPhraseCooldown;
  }

  static void resetForTest() {
    clear();
    _skipNextScreenEntry = false;
    _skipNextHomeWelcome = false;
    _skipHomeWelcomeAt = null;
    _protectSpeechUntil = null;
    _userInteractionPending = false;
    _lastSpokenPhrase = null;
    _lastSpokenPhraseAt = null;
  }

  static bool shouldSuppress({required String text, required bool interrupt}) {
    _expireIfStale();
    final normalized = text.trim();
    // Probe / resume / setState often re-fire with interrupt:true; still block
    // the same line unless [noteUserInteraction] cleared the phrase memory.
    if (isRecentIdenticalPhrase(normalized)) {
      return true;
    }
    if (!_openingAnnouncementActive) return false;
    // Another "Binubuksan..." / "Opening..." is already playing.
    if (isOpeningAnnouncement(text)) return true;
    if (interrupt) {
      clear();
      return false;
    }
    return true;
  }

  static void _expireIfStale() {
    final startedAt = _openingStartedAt;
    if (startedAt == null) return;
    if (DateTime.now().difference(startedAt) <= _openingTtl) return;
    clear();
  }
}
