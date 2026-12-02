import '../utils/app_strings.dart';
import 'voice_command_service.dart';

/// Which settings surface the user is on when speaking.
enum SettingsVoiceSurface {
  main,
  accessibility,
  renameCategories,
}

/// Parsed settings voice intent (regex-first; Groq fills gaps when online).
enum SettingsVoiceAction {
  help,
  back,
  backToSettings,
  home,
  changeName,
  saveName,
  readCurrentName,
  readCategoryName,
  listCategories,
  languageTagalog,
  languageEnglish,
  autoFlashOn,
  autoFlashOff,
  openAccessibility,
  openRenameCategories,
  renameCategory,
  saveCategories,
  resetCategories,
  clearHistory,
  voiceOn,
  voiceOff,
  ttsOn,
  ttsOff,
  doubleTapOn,
  doubleTapOff,
  speechFaster,
  speechSlower,
  speechRate,
  resetSpeech,
  volumeUp,
  volumeDown,
  volume,
  darkModeOn,
  darkModeOff,
  quickNavOn,
  quickNavOff,
  autoScanOn,
  autoScanOff,
  describeScreen,
  explainRenameWhat,
  countCategories,
  readCategoryOrdinal,
  unknown,
}

class SettingsVoiceIntent {
  const SettingsVoiceIntent(this.action, {this.value});

  final SettingsVoiceAction action;
  final String? value;

  bool get isActionable => action != SettingsVoiceAction.unknown;
}

/// Natural Taglish/English routing for settings, accessibility, and categories.
class SettingsVoiceParser {
  SettingsVoiceParser._();

  static final RegExp _nameEdgeFiller = RegExp(
    r'^(?:to|two|too|tu|sa|ng|ay|mo|mong|ang|the|as|into|is|na|po|lang|naman|please|now|muna|ko|aking|dito|rito|here)\b\s*|\s*\b(?:to|two|too|tu|sa|ng|ay|mo|mong|ang|the|as|into|is|na|po|lang|naman|please|now|muna|ko|aking|dito|rito|here)$',
    caseSensitive: false,
  );

  static SettingsVoiceIntent parse(
    String rawInput, {
    SettingsVoiceSurface surface = SettingsVoiceSurface.main,
    Map<int, String> categoryLabels = const {},
  }) {
    final text = VoiceCommandParser.normalize(rawInput).trim();
    if (text.isEmpty) {
      return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
    }

    if (VoiceCommandParser.isHelpCommand(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.help);
    }

    if (surface == SettingsVoiceSurface.accessibility &&
        (_isResetSpeech(text) ||
            VoiceCommandParser.isRestorePreviousStateCommand(text))) {
      return const SettingsVoiceIntent(SettingsVoiceAction.resetSpeech);
    }

    if (surface != SettingsVoiceSurface.accessibility &&
        (_isResetCategories(text) ||
            VoiceCommandParser.isRestorePreviousStateCommand(text))) {
      return const SettingsVoiceIntent(SettingsVoiceAction.resetCategories);
    }

    if (_isDescribeScreen(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.describeScreen);
    }

    if (_isHome(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.home);
    }

    if (_isBackToSettings(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.backToSettings);
    }

    if (_isBack(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.back);
    }

    final language = _parseLanguageSwitch(text);
    if (language != null) {
      return language;
    }

    // Read-only queries before mutating commands.
    if (_isReadCurrentNameQuery(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.readCurrentName);
    }

    if (surface == SettingsVoiceSurface.renameCategories) {
      if (_isWhatCanChangeQuery(text)) {
        return const SettingsVoiceIntent(SettingsVoiceAction.explainRenameWhat);
      }
      if (_isHowManyCategoriesQuery(text)) {
        return const SettingsVoiceIntent(SettingsVoiceAction.countCategories);
      }
      final ordinalAsk = _extractCategoryOrdinalAsk(
        text,
        categoryLabels: categoryLabels,
      );
      if (ordinalAsk != null) {
        return SettingsVoiceIntent(
          SettingsVoiceAction.readCategoryOrdinal,
          value: '${ordinalAsk.id}:${ordinalAsk.label}',
        );
      }
    }

    final categoryQueryId = _extractCategoryNameQuery(
      text,
      surface: surface,
    );
    if (categoryQueryId != null) {
      return SettingsVoiceIntent(
        SettingsVoiceAction.readCategoryName,
        value: '$categoryQueryId',
      );
    }

    final listCategories = _isListCategoriesQuery(text, surface: surface);
    if (listCategories) {
      return const SettingsVoiceIntent(SettingsVoiceAction.listCategories);
    }

    final tagalogRename = _parseTagalogCategoryRename(text);
    if (tagalogRename != null) {
      if (surface != SettingsVoiceSurface.renameCategories) {
        return const SettingsVoiceIntent(
          SettingsVoiceAction.openRenameCategories,
        );
      }
      return SettingsVoiceIntent(
        SettingsVoiceAction.renameCategory,
        value: '${tagalogRename.id}:${tagalogRename.label}',
      );
    }

    final rename = VoiceCommandParser.parseCategoryRenameWithLabels(
      text,
      categoryLabels,
    );
    if (rename != null) {
      if (surface != SettingsVoiceSurface.renameCategories) {
        return const SettingsVoiceIntent(
          SettingsVoiceAction.openRenameCategories,
        );
      }
      return SettingsVoiceIntent(
        SettingsVoiceAction.renameCategory,
        value: '${rename.id}:${rename.label}',
      );
    }

    if (_isOpenRenameCategories(text) &&
        surface != SettingsVoiceSurface.renameCategories) {
      return const SettingsVoiceIntent(SettingsVoiceAction.openRenameCategories);
    }

    final name = _extractName(text);
    if (name != null) {
      return SettingsVoiceIntent(SettingsVoiceAction.changeName, value: name);
    }

    if (_matches(
      text,
      r'\b(save name|save my name|i save ang pangalan|isave ang pangalan|'
      r'itago ang pangalan|save)\b',
    )) {
      if (surface == SettingsVoiceSurface.renameCategories) {
        return const SettingsVoiceIntent(SettingsVoiceAction.saveCategories);
      }
      return const SettingsVoiceIntent(SettingsVoiceAction.saveName);
    }

    if (_matches(
      text,
      r'\b(save categories|save changes|save category|i save ang categor|'
      r'isave ang categor|itago ang categor)\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.saveCategories);
    }

    if (_isResetCategories(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.resetCategories);
    }

    if (_matches(
      text,
      r'\b(accessibility|accessibility\s+settings?|mga\s+accessibility|'
      r'access\s+settings?|voice\s+settings?|tts\s+settings?|mga\s+setting\s+ng\s+boses)\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.openAccessibility);
    }

    if (_matches(
      text,
      r'\b(clear history|delete history|clear transactions|burahin ang history|'
      r'burahin ang (mga )?transaksyon|tanggalin ang history)\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.clearHistory);
    }

    if (_isAutoFlashOn(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.autoFlashOn);
    }

    if (_isAutoFlashOff(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.autoFlashOff);
    }

    if (_isAutoScanOn(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.autoScanOn);
    }

    if (_isAutoScanOff(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.autoScanOff);
    }

    if (_isDarkModeOn(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.darkModeOn);
    }

    if (_isDarkModeOff(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.darkModeOff);
    }

    if (_isQuickNavOn(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.quickNavOn);
    }

    if (_isQuickNavOff(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.quickNavOff);
    }

    if (_matches(
      text,
      r'\b(turn on voice|enable voice|voice on|voice commands on|'
      r'i on ang voice|i-on ang voice|buksan ang voice|eon ang voice|ion ang voice)\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.voiceOn);
    }

    if (_matches(
      text,
      r'\b(turn off voice|disable voice|voice off|voice commands off|'
      r'i off ang voice|i-off ang voice|'
      r'patayin(?:\s+mo)?(?:\s+(?:ung|yung|ang))?\s+voice|'
      r'pataying(?:\s+(?:ang|ung|yung))?\s+voice)\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.voiceOff);
    }

    if (_matches(
      text,
      r'\b(turn on (text to speech|tts)|tts on|speech on|text to speech on|'
      r'i on ang tts|i-on ang tts|i on ang boses|'
      r'i-?on ang (?:text(?:\s+to)?\s+speech|tts|boses)|'
      r'buksan ang (?:text(?:\s+to)?\s+speech|tts|boses))\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.ttsOn);
    }

    if (_matches(
      text,
      r'\b(turn off (text to speech|tts)|tts off|speech off|text to speech off|'
      r'i off ang tts|i-off ang tts|'
      r'patayin(?:\s+mo)?(?:\s+(?:ung|yung|ang))?'
      r'(?:\s+(?:text(?:\s+to)?\s+speech|tts|boses)))\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.ttsOff);
    }

    if (_matches(
      text,
      r'\b(double tap on|enable double tap|turn on double tap|'
      r'i on ang double tap)\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.doubleTapOn);
    }

    if (_matches(
      text,
      r'\b(double tap off|disable double tap|turn off double tap|'
      r'i off ang double tap)\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.doubleTapOff);
    }

    final volumePercent = _parseSpeechVolumePercent(text);
    if (volumePercent != null) {
      return SettingsVoiceIntent(
        SettingsVoiceAction.volume,
        value: '$volumePercent',
      );
    }

    final ratePercent = _parseSpeechRatePercent(text);
    if (ratePercent != null) {
      return SettingsVoiceIntent(
        SettingsVoiceAction.speechRate,
        value: '$ratePercent',
      );
    }

    if (_isResetSpeech(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.resetSpeech);
    }

    // Speed/rate must not match volume phrases ("increase speech volume").
    if (_matches(
      text,
      r'\b(increase(?:\s+the)?\s+speech\s+(?:rate|speed)|'
      r'speed up(?:\s+speech)?|faster speech|speech faster|'
      r'mas mabilis(?:\s+ang\s+(?:boses|speech|tts))?|'
      r'pabilisin(?:\s+ang\s+(?:boses|speech|tts|bilis))?|'
      r'lakasan ang bilis|bilisan(?:\s+ang\s+(?:boses|speech))?)\b',
    ) &&
        !_mentionsVolumeOnly(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.speechFaster);
    }

    if (_matches(
      text,
      r'\b(decrease(?:\s+the)?\s+speech\s+(?:rate|speed)|'
      r'slow down(?:\s+speech)?|slower speech|speech slower|'
      r'mas mabagal(?:\s+ang\s+(?:boses|speech|tts))?|'
      r'pabagalin(?:\s+ang\s+(?:boses|speech|tts|bilis))?|'
      r'hinaan ang bilis|bagalan(?:\s+ang\s+(?:boses|speech))?)\b',
    ) &&
        !_mentionsVolumeOnly(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.speechSlower);
    }

    if (_matches(
      text,
      r'\b(increase(?:\s+the)?(?:\s+speech)?\s+volume|'
      r'increase(?:\s+\w+){0,2}\s+volume|louder|volume up|'
      r'lakasan(?:\s+(?:ang|mo))?\s+(?:boses|volume)|'
      r'taasan(?:\s+mo)?(?:\s+ng)?\s+(?:boses|volume)|'
      r'taas ang volume|mas malakas|palakasin|'
      r'turn up(?:\s+the)?\s+(?:speech\s+)?volume)\b',
    ) &&
        !_mentionsSpeedOnly(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.volumeUp);
    }

    if (_matches(
      text,
      r'\b(decrease(?:\s+the)?(?:\s+speech)?\s+volume|'
      r'quieter|volume down|hinaan(?:\s+(?:ang|mo))?\s+(?:boses|volume)|'
      r'baba ang volume|mas mahina|'
      r'turn down(?:\s+the)?\s+(?:speech\s+)?volume)\b',
    ) &&
        !_mentionsSpeedOnly(text)) {
      return const SettingsVoiceIntent(SettingsVoiceAction.volumeDown);
    }

    final systemControl = VoiceCommandParser.parseSystemControlCommand(text);
    if (systemControl == 'tts_off') {
      return const SettingsVoiceIntent(SettingsVoiceAction.ttsOff);
    }
    if (systemControl == 'tts_on') {
      return const SettingsVoiceIntent(SettingsVoiceAction.ttsOn);
    }
    if (systemControl == 'voice_off') {
      return const SettingsVoiceIntent(SettingsVoiceAction.voiceOff);
    }

    return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
  }

  static bool _matches(String text, String pattern) =>
      RegExp(pattern, caseSensitive: false).hasMatch(text);

  /// `'tl'` / `'en'` when [rawInput] is a language switch, otherwise null.
  static String? parseLanguageCode(
    String rawInput, {
    bool requireSwitchVerb = true,
  }) {
    final text = VoiceCommandParser.normalize(rawInput).trim();
    if (text.isEmpty) return null;
    final intent = _parseLanguageSwitch(
      text,
      requireSwitchVerb: requireSwitchVerb,
    );
    if (intent == null) return null;
    if (intent.action == SettingsVoiceAction.languageEnglish) return 'en';
    if (intent.action == SettingsVoiceAction.languageTagalog) return 'tl';
    return null;
  }

  static SettingsVoiceIntent? _parseLanguageSwitch(
    String text, {
    bool requireSwitchVerb = false,
  }) {
    final hasSwitchVerb = _matches(
      text,
      r'\b(wika|language|lenggwahe|lengwahe|gawin|palitan|switch|cellphone|'
      r'phone|app|gawin mong|turn|change|palit|ipalit|i[- ]?on|'
      r'turn\s+to|change\s+to|set\s+to|gawing)\b',
    );
    if (requireSwitchVerb && !hasSwitchVerb) {
      return null;
    }
    if (_matches(
      text,
      r'\b(tagalog|taglish|filipino|pilipino|fil)\b',
    )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.languageTagalog);
    }
    // STT often writes barangay "tagalag" for "tagalog". Only treat it as a
    // language command when the user is clearly talking about the app wika.
    if (_matches(text, r'\btagalag\b') &&
        _matches(
          text,
          r'\b(wika|language|lenggwahe|lengwahe|gawin|palitan|switch|cellphone|'
          r'phone|app|turn|change)\b',
        )) {
      return const SettingsVoiceIntent(SettingsVoiceAction.languageTagalog);
    }
    if (_matches(text, r'\b(english|ingles)\b')) {
      return const SettingsVoiceIntent(SettingsVoiceAction.languageEnglish);
    }
    return null;
  }

  static bool _isResetSpeech(String text) => _matches(
        text,
        r'\b(?:'
        r'reset\s+accessibil\w*(?:\s+settings?)?|'
        r'i[\s-]*reset(?:\s+(?:ang|the|mga))*\s+(?:settings?|speech|tts|bilis|volume|boses|accessibil|speed)|'
        r'reset(?:\s+(?:the|ang|mga))*\s+(?:speech|tts|bilis|volume|speed|rate|settings?)|'
        r'reset(?:\s+(?:speech|tts))?\s+(?:speed|volume|rate|bilis|boses)|'
        r'reset\s+speed\s+and\s+volume|reset\s+volume\s+and\s+speed|'
        r'default(?:\s+(?:speech|tts|bilis|volume|settings?))|'
        r'change to default'
        r')\b',
      );

  static bool _mentionsVolumeOnly(String text) =>
      RegExp(r'\b(volume|lakas|boses)\b').hasMatch(text) &&
      !RegExp(r'\b(speed|rate|bilis)\b').hasMatch(text);

  static bool _mentionsSpeedOnly(String text) =>
      RegExp(r'\b(speed|rate|bilis)\b').hasMatch(text) &&
      !RegExp(r'\b(volume|lakas)\b').hasMatch(text);

  static int? _spokenPercentToken(String text) {
    if (RegExp(r'\b(zero|wala|mute|silent|off)\b').hasMatch(text)) return 0;
    if (RegExp(r'\b(one hundred|sangdaan|sandaang|maximum|max|full)\b')
        .hasMatch(text)) {
      return 100;
    }
    if (RegExp(r'\b(fifty|singkuwenta|limampu)\b').hasMatch(text)) return 50;
    if (RegExp(r'\b(twenty five|twenty-five|bente singko)\b').hasMatch(text)) {
      return 25;
    }
    if (RegExp(r"\b(seventy five|seventy-five|pitumpu't lima)\b")
        .hasMatch(text)) {
      return 75;
    }
    return null;
  }

  /// STT often turns "fifty" into "250" and "seventy five" into "750".
  static int? _salvagePercentDigits(int n) {
    if (n >= 0 && n <= 100) return n;
    if (n > 100 && n <= 1000 && n % 10 == 0) {
      final maybe = n ~/ 10;
      if (maybe >= 0 && maybe <= 100) return maybe;
    }
    return null;
  }

  static int? _parseSpeechVolumePercent(String text) {
    if (!RegExp(
      r'\b(volume|lakas(?:\s+ng)?\s+boses|speech\s+volume|set\s+(?:the\s+)?volume)\b',
    ).hasMatch(text)) {
      return null;
    }
    if (RegExp(r'\b(speed|rate|bilis)\b').hasMatch(text) &&
        !RegExp(r'\bvolume\b').hasMatch(text)) {
      return null;
    }
    final spoken = _spokenPercentToken(text);
    if (spoken != null) return spoken;
    var match = RegExp(
      r'(?:volume|lakas)\s*(?:to|sa|=|:)?\s*(\d{1,3})\s*(?:%|percent|porsyento|porsiento)?',
    ).firstMatch(text);
    match ??= RegExp(
      r'(\d{1,3})\s*(?:%|percent|porsyento|porsiento)',
    ).firstMatch(text);
    match ??= RegExp(r'\b(\d{1,3})\b').firstMatch(text);
    if (match == null) return null;
    final n = int.tryParse(match.group(1) ?? '');
    if (n == null) return null;
    return _salvagePercentDigits(n);
  }

  static int? _parseSpeechRatePercent(String text) {
    if (_mentionsVolumeOnly(text)) return null;
    final hasRateCue = RegExp(
      r'\b(speech|tts|bilis|speed|rate)\b',
    ).hasMatch(text);
    if (!hasRateCue &&
        !RegExp(
          r'\b(set|gawin|baguhin|palitan)\b.+\b\d{1,3}\s*(?:%|percent)?',
        ).hasMatch(text)) {
      return null;
    }
    final spoken = _spokenPercentToken(text);
    if (spoken != null) {
      if (spoken < 20) return 20;
      if (spoken > 100) return 100;
      return spoken;
    }
    // Prefer "set speech speed to 100%" / "set speed 50" style.
    var match = RegExp(
      r'(?:speech|tts)?\s*(?:speed|rate|bilis)\s*(?:to|sa|=|:)?\s*'
      r'(\d{1,3})\s*(?:%|percent|porsyento|porsiento)?',
    ).firstMatch(text);
    match ??= RegExp(
      r'(\d{1,3})\s*(?:%|percent|porsyento|porsiento)',
    ).firstMatch(text);
    match ??= hasRateCue ? RegExp(r'\b(\d{1,3})\b').firstMatch(text) : null;
    if (match == null) return null;
    final n = int.tryParse(match.group(1) ?? '');
    if (n == null) return null;
    final salvaged = _salvagePercentDigits(n);
    if (salvaged == null) return null;
    if (salvaged < 20) return 20;
    return salvaged;
  }

  static bool _isDarkModeOn(String text) => _matches(
        text,
        r'\b(?:turn\s+on\s+dark(?:\s+mode)?|enable\s+dark(?:\s+mode)?|'
        r'dark\s+mode\s+on|i[-\s]?on(?:\s+ang)?\s+dark(?:\s+mode)?|'
        r'buksan(?:\s+ang)?\s+dark(?:\s+mode)?)\b',
      );

  static bool _isDarkModeOff(String text) => _matches(
        text,
        r'\b(?:turn\s+off\s+dark(?:\s+mode)?|disable\s+dark(?:\s+mode)?|'
        r'dark\s+mode\s+off|light\s+mode(?:\s+on)?|'
        r'i[-\s]?off(?:\s+ang)?\s+dark(?:\s+mode)?|'
        r'patayin(?:\s+ang)?\s+dark(?:\s+mode)?)\b',
      );

  static bool _isQuickNavOn(String text) {
    if (_matches(
      text,
      r'\b(?:turn\s+on\s+(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw)|'
      r'enable\s+(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?)|'
      r'(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw)\s+on|'
      r'i[-\s]?on(?:\s+ang)?\s+(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw)|'
      r'buksan(?:\s+ang)?\s+(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw))\b',
    )) {
      return true;
    }
    // Bare "easy navigation" means turn it on (not a help lecture).
    return RegExp(
      r'^(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw)$',
    ).hasMatch(text.trim());
  }

  static bool _isQuickNavOff(String text) => _matches(
        text,
        r'\b(?:turn\s+off\s+(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw)|'
        r'disable\s+(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?)|'
        r'(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw)\s+off|'
        r'i[-\s]?off(?:\s+ang)?\s+(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw)|'
        r'patayin(?:\s+ang)?\s+(?:easy\s+nav(?:igation)?|quick\s+nav(?:igation)?|madaling\s+paggalaw))\b',
      );

  static bool _isAutoScanOn(String text) => _matches(
        text,
        r'\b(?:turn\s+on\s+auto\s*scan|enable\s+auto\s*scan|'
        r'auto\s*scan\s+on|kusang\s+scan\s+on|'
        r'i[-\s]?on(?:\s+ang)?\s+auto\s*scan|'
        r'buksan(?:\s+ang)?\s+auto\s*scan|'
        r'i[-\s]?on(?:\s+ang)?\s+kusang\s+scan|'
        r'buksan(?:\s+ang)?\s+kusang\s+scan)\b',
      );

  static bool _isAutoScanOff(String text) => _matches(
        text,
        r'\b(?:turn\s+off\s+auto\s*scan|disable\s+auto\s*scan|'
        r'auto\s*scan\s+off|kusang\s+scan\s+off|'
        r'i[-\s]?off(?:\s+ang)?\s+auto\s*scan|'
        r'patayin(?:\s+ang)?\s+auto\s*scan|'
        r'i[-\s]?off(?:\s+ang)?\s+kusang\s+scan|'
        r'patayin(?:\s+ang)?\s+kusang\s+scan)\b',
      );

  static bool _isResetCategories(String text) =>
      VoiceCommandParser.isRestorePreviousStateCommand(text) ||
      _matches(
        text,
      r'\b(?:reset(?:\s+(?:the\s+)?)?(?:mga\s+)?(?:kategor|categor|pangalan|names?)|'
      r'default(?:\s+(?:mga\s+)?)?(?:kategor|categor|pangalan|names?)|'
      r'i-?reset(?:\s+mo)?(?:\s+ang)?(?:\s+(?:mga\s+)?)?(?:kategor|categor|pangalan|names?)|'
      r'restore\s+default|'
      r'set(?:\s+it)?(?:\s+to)?\s+default|'
      r'sa\s+dati(?:\s+\w+){0,6}(?:kategor|categor|nakasulat|pangalan)|'
      r'original(?:\s+(?:mga\s+)?)?(?:names?|kategor|categor|pangalan))\b',
      );

  static bool _isDescribeScreen(String text) => _matches(
        text,
        r'\b(?:ano(?:ng)?(?:\s+nga)?(?:\s+ulit)?\s+(?:ang\s+)?meron\s+'
        r'(?:dito|sa\s+(?:screen|eskren|scrin|akin|phone|cellphone))|'
        r'ano(?:ng)?(?:\s+nga)?(?:\s+ulit)?\s+(?:yung|ang)\s+(?:nasa|laman(?:\s+ng)?)\s+(?:screen|eskren)|'
        r'anong\s+(?:laman|nakalagay|nakasulat|nasa)\s+sa?\s*(?:screen|eskren|ko)|'
        r'anong nasa screen ko|'
        r'what(?:s|\s+is|\s+are)?\s+on\s+(?:my\s+|the\s+|this\s+)?screen|'
        r'describe(?:\s+the)?\s+screen|'
        r'anong\s+screen\s+(?:ito|to)|'
        r'read(?:\s+the)?\s+screen|'
        r'basahin(?:\s+mo)?(?:\s+ang)?\s+screen)\b',
      );

  static bool _isHome(String text) {
    if (VoiceCommandParser.isRestorePreviousStateCommand(text)) return false;
    return VoiceCommandParser.isHomeCommand(text) ||
        _matches(text, r'\b(punta sa home|main menu|bumalik sa home)\b');
  }

  static bool _isBack(String text) {
    if (VoiceCommandParser.isRestorePreviousStateCommand(text)) return false;
    if (VoiceCommandParser.isHomeCommand(text)) return false;
    if (VoiceCommandParser.isGoBackCommand(text)) return true;
    // On settings surfaces, "bumalik sa nakaraang page" still leaves —
    // pagination only exists on history.
    return RegExp(r'\b(bumalik|go back)\b').hasMatch(text);
  }

  static bool _isBackToSettings(String text) => _matches(
        text,
        r'\b(back to settings|settings screen|bumalik sa settings|'
        r'balik sa settings|sa settings)\b',
      );

  static bool _isReadCurrentNameQuery(String text) {
    if (_matches(text, r'\b(?:palitan|change|set|gawing|gawin|save)\b')) {
      return false;
    }
    if (_matches(
      text,
      r'\b(?:anong|ano ang|what is|whats|what s)\s+(?:my\s+)?pangalan\b',
    )) {
      if (_matches(text, r'\b(?:kategor|categor|unang|una|first|category)\b')) {
        return false;
      }
      return true;
    }
    return _matches(
      text,
      r'\b(?:pangalan ko ba|what is my name|whats my name|what s my name|sino ako|'
      r'what do you call me|anong tawag mo sa(?:kin)?|'
      r'pangalan ng app|pangalan ng ap|name ng app|gamit ng ap)\b',
    );
  }

  static bool _isWhatCanChangeQuery(String text) {
    if (_matches(
      text,
      r'\b(gusto|gawin|gawing|i-?rename|rename|set category)\b',
    )) {
      return false;
    }
    return _matches(
          text,
          r'\b(?:ano|anong|ano ba|ano bang)\b.*\b(?:pwede|pwedeng|puwede|puwedeng)\b.*\b(?:baguhin|palitan|i-?edit)\b',
        ) ||
        _matches(
          text,
          r'\bwhat can (?:i|you|we)\s+(?:change|edit|rename|modify)\b',
        ) ||
        _matches(
          text,
          r'\b(?:anong|ano ang)\s+(?:mga\s+)?(?:pwede|pwedeng)\s+(?:kong\s+)?(?:baguhin|palitan)\b',
        );
  }

  static bool _isHowManyCategoriesQuery(String text) {
    if (_matches(text, r'\b(gawin|gawing|i-?rename|rename|set category)\b')) {
      return false;
    }
    if (!_matches(text, r'\b(?:ilan|ilang|how many|how much)\b')) {
      return false;
    }
    return _matches(
          text,
          r'\b(?:pwede|pwedeng|puwede|puwedeng|baguhin|palitan|kategor|categor|names?|pangalan)\b',
        ) ||
        _matches(text, r'\bhow many (?:categories|names|can)\b');
  }

  static ({int id, String label})? _extractCategoryOrdinalAsk(
    String text, {
    Map<int, String> categoryLabels = const {},
  }) {
    if (_matches(
      text,
      r'\b(gawin|gawing|palitan mo|i-?rename|rename|set category)\b',
    )) {
      return null;
    }
    final askingSlot = _matches(
      text,
      r'\b(?:pang\s*ilan|pangilan|pang-ilan|ika|anong numero|what number|'
      r'which (?:one|number|slot)|where is|saan (?:ang|yung)|pang ilan)\b',
    );
    if (!askingSlot) return null;

    final labels = Map<int, String>.from(_defaultCategoryLabels);
    labels.addAll(categoryLabels);

    var bestId = 0;
    var bestLabel = '';
    var bestLen = 0;
    for (final entry in labels.entries) {
      final aliases = _categoryAliases(entry.key, entry.value);
      for (final alias in aliases) {
        if (alias.length < 3) continue;
        if (!RegExp('\\b${RegExp.escape(alias)}\\b').hasMatch(text)) {
          continue;
        }
        if (alias.length >= bestLen) {
          bestLen = alias.length;
          bestId = entry.key;
          bestLabel = entry.value;
        }
      }
    }
    if (bestId < 1) return null;
    return (id: bestId, label: bestLabel);
  }

  static const Map<int, String> _defaultCategoryLabels = {
    1: 'Food',
    2: 'Transportation',
    3: 'Bills',
    4: 'Health',
    5: 'General',
  };

  static List<String> _categoryAliases(int id, String label) {
    final out = <String>{
      VoiceCommandParser.normalize(label).trim(),
    };
    switch (id) {
      case 1:
        out.addAll(['food', 'pagkain', 'pag kain']);
      case 2:
        out.addAll([
          'transportation',
          'transportasyon',
          'transpo',
          'transport',
        ]);
      case 3:
        out.addAll(['bills', 'bill', 'pills', 'bayarin', 'bills']);
      case 4:
        out.addAll(['health', 'kalusugan', 'healths']);
      case 5:
        out.addAll(['general', 'pangkalahatan', 'jeneral']);
    }
    out.removeWhere((item) => item.isEmpty);
    return out.toList(growable: false);
  }

  static String spokenOrdinalSlot(int id) {
    return AppStrings.get('ordinal_slot_$id');
  }

  static bool _isListCategoriesQuery(
    String text, {
    SettingsVoiceSurface surface = SettingsVoiceSurface.main,
  }) {
    if (VoiceCommandParser.isRestorePreviousStateCommand(text) ||
        _matches(text, r'\b(?:i-?balik|ibalik|reset)\b.*\bsa\s+dati\b') ||
        _matches(
          text,
          r'\b(rename|palitan|gawing|gawin|i-?rename|baguhin)\b',
        ) ||
        _matches(
          text,
          r'\bchange\s+(the\s+)?(name\s+of\s+)?(kategor|categor)',
        )) {
      return false;
    }
    if (_matches(
      text,
      r'\b(?:pagpipilian|pagpipiliian|list the categories|'
      r'what are the categories again)\b',
    )) {
      return true;
    }
    if (_matches(text, r'\blist\s+all\s+(categor|names?|pangalan)')) {
      return true;
    }
    if (surface == SettingsVoiceSurface.renameCategories &&
        _matches(
          text,
          r'\b(list|listahan|nakasulat|ano.?ano)\b',
        ) &&
        !_matches(text, r'\b(?:gawin|gawing|palitan|rename|change)\b')) {
      return true;
    }
    if (_matches(text, r'\b(kategor|categor)') &&
        _matches(
          text,
          r'\b(listahan|listahang|list|ibigay|basahin|sabihin|nakasulat|nakalagay|'
          r'ano(?:ng)?(\s+mga)?|mga\s+pangalan)\b',
        )) {
      return true;
    }
    if (_matches(
      text,
      r'\b(?:anong\s+(?:mga\s+)?kategor|what\s+(?:are\s+)?(?:my\s+)?categor|'
      r'list\s+(?:all\s+)?categor|mga\s+kategorya\s+ang\s+meron|'
      r'anong\s+mga\s+kategorya|saan\s+ang\s+mga\s+kategor)\b',
    )) {
      return true;
    }
    if (!_matches(text, r'\b(?:kategor|categor|pangalan)')) {
      return false;
    }
    return _matches(
          text,
          r'\b(?:ano\s+ano|anong\s+mga)(?:\s+ang\s+mga)?\s+pangalan\b.*\b(?:nakalagay|nakasulat|dito|kategor)',
        ) ||
        _matches(
          text,
          r'\bmga\s+pangalan\s+na\s+(nakalagay|nakasulat)\b',
        ) ||
        _matches(
          text,
          r'\bano\s+ang\s+mga\s+pangalan\b.*\b(?:nakalagay|nakasulat|kategor|dito)',
        );
  }

  static int? _extractCategoryNameQuery(
    String text, {
    SettingsVoiceSurface surface = SettingsVoiceSurface.main,
  }) {
    const ordinalPatterns = <String, int>{
      'unang': 1,
      'una': 1,
      'panguna': 1,
      'umpisa': 1,
      'first': 1,
      'one': 1,
      'isa': 1,
      '1st': 1,
      '1': 1,
      'pangalawa': 2,
      'pangalawang': 2,
      'ikalawa': 2,
      'ikalawang': 2,
      'second': 2,
      'two': 2,
      'dalawa': 2,
      '2nd': 2,
      '2': 2,
      'pangatlo': 3,
      'pangatlong': 3,
      'ikatlo': 3,
      'ikatlong': 3,
      'third': 3,
      'three': 3,
      'tatlo': 3,
      '3rd': 3,
      '3': 3,
      'pang apat': 4,
      'pang-apat': 4,
      'pangapat': 4,
      'fourth': 4,
      'four': 4,
      'apat': 4,
      '4th': 4,
      '4': 4,
      'panglima': 5,
      'fifth': 5,
      'five': 5,
      'lima': 5,
      '5th': 5,
      '5': 5,
      'huling': 5,
      'huli': 5,
      'last': 5,
      'panghuling': 5,
      'panhuling': 5,
      'panghuli': 5,
      'final': 5,
    };

    if (!_matches(text, r'\b(?:anong|ano|what|whats|pangalan|name|ulit|again)\b')) {
      return null;
    }
    final onRename = surface == SettingsVoiceSurface.renameCategories;
    if (!onRename && !_matches(text, r'\b(?:kategor|categor)')) {
      return null;
    }

    if (RegExp(r'\bsunod(?:\s+ng)?\s+una\b').hasMatch(text)) {
      return 2;
    }

    for (final entry in ordinalPatterns.entries) {
      if (RegExp('\\b${RegExp.escape(entry.key)}\\b').hasMatch(text)) {
        return entry.value;
      }
    }

    final numeric = RegExp(
      r'\b(?:kategor|categor)\s*(?:number\s+)?([1-5])\b',
    ).firstMatch(text);
    if (numeric != null) {
      return int.tryParse(numeric.group(1)!);
    }

    return null;
  }

  static bool _isOpenRenameCategories(String text) {
    if (VoiceCommandParser.isRenameCategoriesCommand(text)) return true;
    return _matches(
      text,
      r'\b(?:gustong\s+(?:palitan|baguhin)|'
      r'gusto\s+(?:ko|kong)\s+(?:palitan|baguhin)|open\s+rename|'
      r'buksan(?:\s+ang)?\s+(?:rename\s+)?categor|'
      r'(?:palitan|baguhin)(?:\s+ang|\s+yung|\s+ung|\s+ng)?\s+'
      r'(?:pangalan\s+ng\s+)?(?:mga\s+)?categor|'
      r'(?:palitan|baguhin)\s+yung\s+pangalan\s+ng\s+mga\s+kategor|'
      r'rename\s+categor|category\s+names|mga\s+pangalan\s+ng\s+kategor|'
      r'check\s+ng\s+categor|palitan\s+yung\s+check)\b',
    );
  }

  static bool _isAutoFlashOn(String text) => _matches(
        text,
        r'\b(?:auto\s*flash\s*on|turn\s*on\s*(?:auto\s*)?flash|enable\s*(?:auto\s*)?flash|'
        r'buksan(?:\s+ang)?\s*(?:auto\s*)?flash|'
        r'(?:i[-\s]?on|eon|ion|buksan|paki[-\s]?on|please\s+on)\s+(?:ang\s+)?'
        r'(?:auto\s*)?(?:flash|autoplus|auto\s*plus|autoflash))\b',
      );

  static bool _isAutoFlashOff(String text) => _matches(
        text,
        r'\b(?:auto\s*flash\s*off|turn\s*off\s*(?:auto\s*)?flash|disable\s*(?:auto\s*)?flash|'
        r'patayin(?:\s+ang)?\s*(?:auto\s*)?flash|'
        r'(?:i[-\s]?off|patayin|paki[-\s]?off|please\s+off|pakioff)\s+(?:ang\s+)?'
        r'(?:auto\s*)?(?:flash|autoplus|auto\s*plus|autoflash))\b',
      );

  static ({int id, String label})? _parseTagalogCategoryRename(String text) {
    const ordinal =
        r'(unang|una|panguna|umpisa|first|pangalawang?|ikalawang?|second|'
        r'pangatlong?|ikatlong?|third|pang-?apat|pangapat|ikaapat|fourth|'
        r'panglima|ikalima|fifth|huli|huling|panghuling|panghuli|last|'
        r'1st|2nd|3rd|4th|5th|'
        r'1|2|3|4|5|one|two|three|four|five)';
    final patterns = <RegExp>[
      // "gawing pagkain nung una" — nung/noong before ung/ng so they do not
      // steal the determiner, and a dedicated gawing form (STT often drops mong).
      RegExp(
        r'\bgawing\s+(.+?)\s+(?:nung|noong|niyung)\s+'
        '$ordinal\b',
      ),
      // "gawin mong sapatos yung pangalawang kategorya"
      RegExp(
        r'\b(?:gawin\s+mong?|gawing|gawin\s+na|palitan(?:\s+(?:mo|ang|ng|yung|ung|nung))?)\s+'
        r'(.+?)\s+(?:nung|noong|niyung|ang|yung|ung|ng)\s+'
        '$ordinal\\s+(?:kategor|categor)\\w*\\b',
      ),
      // "gawin mong pangkain yung una" (rename screen; no "kategorya" word)
      RegExp(
        r'\b(?:gawin\s+mong?|gawing|gawin\s+na)\s+'
        r'(.+?)\s+(?:nung|noong|niyung|ang|yung|ung|ng)\s+'
        '$ordinal\b',
      ),
      RegExp(
        r'\b(?:i[- ]?update|update)\s+(?:mo\s+)?'
        r'(?:ung|yung|ang|the)?\s*'
        '$ordinal'
        r'(?:\s+at)?\s+(?:gawin\s+mong?|gawing|to)\s+(.+)$',
      ),
      RegExp(
        r'\b(?:gawin\s+mong?|gawing|gawin\s+na|palitan\s+(?:ang|ng|yung)?)\s+(.+?)\s+'
        r'noong\s+(?:unang|una|first|number\s+one|1|isa)\s+(?:kategor|categor)\w*\b',
      ),
      RegExp(
        r'\b(?:gawing|gawin\s+na|palitan\s+(?:ang|ng|yung|nung)?)\s+(.+?)\s+'
        r'(?:ang|yung|ng|nung|noong)\s+(?:unang|first|number\s+one|1|isa)\s+(?:kategor|categor)\w*\b',
      ),
      RegExp(
        r'\b(?:gawing|palitan)\s+(.+?)\s+(?:ang|yung|nung)\s+(?:kategor|categor)\s*'
        r'(?:number\s+)?(1|2|3|4|5|one|two|three|four|five|unang|pangalawa|pangatlo)\b',
      ),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(text);
      if (match == null) continue;
      var rawLabel = match.group(1)?.trim() ?? '';
      var idToken = match.groupCount >= 2 ? match.group(2) : null;
      if (idToken != null &&
          _ordinalTokenToId(rawLabel) != null &&
          _ordinalTokenToId(idToken) == null) {
        final swap = rawLabel;
        rawLabel = idToken;
        idToken = swap;
      }
      final label = _sanitizeCategoryLabel(rawLabel);
      if (label.isEmpty) continue;

      final id = idToken == null ? 1 : _ordinalTokenToId(idToken);
      if (id == null) continue;
      return (id: id, label: _titleCase(label));
    }

    // "yung pangatlong kategorya baguhin mo at gawing pera"
    if (!_matches(text, r'\b(baguhin|palitan|gawin|gawing|rename|change)\b')) {
      return null;
    }
    final ordinalHit = RegExp(
      '\\b$ordinal\\s+(?:kategor|categor)\\w*',
    ).firstMatch(text);
    final labelHit = RegExp(
      r'\b(?:gawing|gawin(?:\s+(?:mong?|na))?|palitan(?:\s+(?:mo\s+)?sa)?)\s+'
      r'([a-z0-9]+(?:\s+[a-z0-9]+){0,3})\s*$',
    ).firstMatch(text);
    if (ordinalHit == null || labelHit == null) return null;
    final id = _ordinalTokenToId(ordinalHit.group(1)!);
    final label = _sanitizeCategoryLabel(labelHit.group(1) ?? '');
    if (id == null || label.isEmpty) return null;
    return (id: id, label: _titleCase(label));
  }

  static int? _ordinalTokenToId(String token) {
    final normalized = token.trim().toLowerCase();
    const map = {
      '1': 1,
      'one': 1,
      'unang': 1,
      'una': 1,
      'panguna': 1,
      'umpisa': 1,
      'isa': 1,
      'first': 1,
      '1st': 1,
      '2': 2,
      'two': 2,
      'pangalawa': 2,
      'pangalawang': 2,
      'ikalawa': 2,
      'ikalawang': 2,
      'second': 2,
      '2nd': 2,
      '3': 3,
      'three': 3,
      'pangatlo': 3,
      'pangatlong': 3,
      'ikatlo': 3,
      'ikatlong': 3,
      'third': 3,
      '3rd': 3,
      '4': 4,
      'four': 4,
      'apat': 4,
      'fourth': 4,
      'pang-apat': 4,
      'pangapat': 4,
      'ikaapat': 4,
      '4th': 4,
      '5': 5,
      'five': 5,
      'lima': 5,
      'fifth': 5,
      'panglima': 5,
      'ikalima': 5,
      'huling': 5,
      'panghuli': 5,
      'last': 5,
      '5th': 5,
    };
    return map[normalized];
  }

  static String _sanitizeCategoryLabel(String raw) {
    var cleaned = raw.trim();
    cleaned = cleaned.replaceAll(
      RegExp(r'\b(?:ang|yung|ng|na|po|lang|naman|please|the|category|kategorya)\b'),
      ' ',
    );
    return cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String? _extractName(String text) {
    final patterns = <RegExp>[
      // "gawin mong sam ang pangalan ko" / "gawing sam ang pangalan"
      RegExp(
        r'\b(?:gawin\s+mong?|gawing)\s+(.+?)\s+ang\s+(?:aking\s+)?pangalan(?:\s+ko)?\b',
      ),
      RegExp(
        r'\b(?:palitan\s+)?mo\s+ang\s+pangalan\s+(?:to|ay|as|ng|into|sa)\s+(.+)$',
      ),
      RegExp(
        r'\b(?:change|update|set|palitan)\s+(?:mo\s+)?(?:ang\s+)?(?:my\s+)?(?:pangalan|name)\s+'
        r'(?:to|as|into|ng|ay|sa)\s+(.+)$',
      ),
      RegExp(
        r'\b(?:gawin|palitan)\s+(?:mo\s+)?(?:ang\s+)?pangalan(?:\s+ko)?\s+'
        r'(?:sa|to|ay|na|into)\s+(.+)$',
      ),
      RegExp(
        r'\b(?:my name is|call me|pangalan ko ay|ang pangalan ko ay|name is)\s+(.+)$',
      ),
      RegExp(r'^(?:pangalan ko ay|ang pangalan ko ay)\s+(.+)$'),
      RegExp(r'\b(?:save name|i save)\s+(.+)$'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(text);
      final raw = match?.group(1)?.trim();
      if (raw == null || raw.isEmpty) continue;
      final cleaned = _sanitizePersonName(raw);
      if (cleaned.length >= 2 && cleaned.length <= 40) {
        return _titleCase(cleaned);
      }
    }
    return null;
  }

  /// Strips connector/filler words STT often mis-hears as part of a name.
  static String _sanitizePersonName(String raw) {
    var cleaned = raw
        .replaceAll(
          RegExp(r'\b(please|po|lang|naman|now|muna)\b'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    while (cleaned.isNotEmpty) {
      final next = cleaned.replaceFirst(_nameEdgeFiller, '').trim();
      if (next == cleaned) break;
      cleaned = next;
    }

    return cleaned;
  }

  static String _titleCase(String value) {
    return value
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  /// Maps Groq JSON action strings to [SettingsVoiceIntent].
  static SettingsVoiceIntent fromCloudAction(String action, {String? value}) {
    final key = action.trim().toLowerCase().replaceAll(' ', '_');
    const map = <String, SettingsVoiceAction>{
      'help': SettingsVoiceAction.help,
      'back': SettingsVoiceAction.back,
      'back_to_settings': SettingsVoiceAction.backToSettings,
      'home': SettingsVoiceAction.home,
      'change_name': SettingsVoiceAction.changeName,
      'save_name': SettingsVoiceAction.saveName,
      'read_current_name': SettingsVoiceAction.readCurrentName,
      'read_category_name': SettingsVoiceAction.readCategoryName,
      'list_categories': SettingsVoiceAction.listCategories,
      'explain_rename_what': SettingsVoiceAction.explainRenameWhat,
      'count_categories': SettingsVoiceAction.countCategories,
      'read_category_ordinal': SettingsVoiceAction.readCategoryOrdinal,
      'language_tagalog': SettingsVoiceAction.languageTagalog,
      'language_english': SettingsVoiceAction.languageEnglish,
      'auto_flash_on': SettingsVoiceAction.autoFlashOn,
      'auto_flash_off': SettingsVoiceAction.autoFlashOff,
      'auto_scan_on': SettingsVoiceAction.autoScanOn,
      'auto_scan_off': SettingsVoiceAction.autoScanOff,
      'dark_mode_on': SettingsVoiceAction.darkModeOn,
      'dark_mode_off': SettingsVoiceAction.darkModeOff,
      'quick_nav_on': SettingsVoiceAction.quickNavOn,
      'quick_nav_off': SettingsVoiceAction.quickNavOff,
      'easy_nav_on': SettingsVoiceAction.quickNavOn,
      'easy_nav_off': SettingsVoiceAction.quickNavOff,
      'open_accessibility': SettingsVoiceAction.openAccessibility,
      'open_rename_categories': SettingsVoiceAction.openRenameCategories,
      'rename_category': SettingsVoiceAction.renameCategory,
      'save_categories': SettingsVoiceAction.saveCategories,
      'reset_categories': SettingsVoiceAction.resetCategories,
      'describe_screen': SettingsVoiceAction.describeScreen,
      'read_screen': SettingsVoiceAction.describeScreen,
      'clear_history': SettingsVoiceAction.clearHistory,
      'voice_on': SettingsVoiceAction.voiceOn,
      'voice_off': SettingsVoiceAction.voiceOff,
      'tts_on': SettingsVoiceAction.ttsOn,
      'tts_off': SettingsVoiceAction.ttsOff,
      'double_tap_on': SettingsVoiceAction.doubleTapOn,
      'double_tap_off': SettingsVoiceAction.doubleTapOff,
      'speech_faster': SettingsVoiceAction.speechFaster,
      'speech_slower': SettingsVoiceAction.speechSlower,
      'speech_rate': SettingsVoiceAction.speechRate,
      'reset_speech': SettingsVoiceAction.resetSpeech,
      'volume_up': SettingsVoiceAction.volumeUp,
      'volume_down': SettingsVoiceAction.volumeDown,
      'volume': SettingsVoiceAction.volume,
      'speech_volume': SettingsVoiceAction.volume,
      'unknown': SettingsVoiceAction.unknown,
    };
    final resolved = map[key] ?? SettingsVoiceAction.unknown;
    if (resolved == SettingsVoiceAction.unknown) {
      return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
    }

    var safeValue = value?.trim();
    if (resolved == SettingsVoiceAction.changeName && safeValue != null) {
      safeValue = _sanitizePersonName(safeValue);
      if (safeValue.isEmpty) {
        return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
      }
      safeValue = _titleCase(safeValue);
    }

    if (resolved == SettingsVoiceAction.readCategoryName && safeValue != null) {
      final id = int.tryParse(safeValue);
      if (id == null || id < 1 || id > 5) {
        return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
      }
    }

    if (resolved == SettingsVoiceAction.renameCategory && safeValue != null) {
      final parts = safeValue.split(':');
      if (parts.length < 2) {
        return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
      }
      final id = int.tryParse(parts.first.trim());
      final label = _sanitizeCategoryLabel(parts.sublist(1).join(':'));
      if (id == null || id < 1 || id > 5 || label.isEmpty) {
        return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
      }
      safeValue = '$id:${_titleCase(label)}';
    }

    if (resolved == SettingsVoiceAction.speechRate && safeValue != null) {
      final n = double.tryParse(safeValue);
      if (n == null) {
        return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
      }
      final percent = n > 1.5 ? n.round() : (n * 100).round();
      if (percent < 20 || percent > 100) {
        return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
      }
      safeValue = '$percent';
    }

    if (resolved == SettingsVoiceAction.volume && safeValue != null) {
      final n = double.tryParse(safeValue);
      if (n == null) {
        return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
      }
      final percent = n > 1.5 ? n.round() : (n * 100).round();
      if (percent < 0 || percent > 100) {
        return const SettingsVoiceIntent(SettingsVoiceAction.unknown);
      }
      safeValue = '$percent';
    }

    return SettingsVoiceIntent(resolved, value: safeValue);
  }
}
