import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../database/database_helper.dart';
import '../utils/app_strings.dart';
import 'accessible_announce.dart';
import 'groq_gateway.dart';
import 'settings_intent_service.dart';
import 'tts_service.dart';
import 'voice_command_service.dart';

class VoiceGuideHit {
  const VoiceGuideHit({
    required this.say,
    required this.dest,
    this.followup,
    this.value,
    this.kind = 'do',
  });

  final String say;
  final String dest;
  final String? followup;
  final String? value;
  final String kind;

  bool get hasWork =>
      say.trim().isNotEmpty || dest != 'none' || followup != null;
}

/// Constrained app controller for Hold-to-Speak users.
///
/// It can only navigate and trigger actions the app already supports.
/// TalkBack / screen-reader sessions skip this so extra TTS does not fight
/// the reader.
class VoiceGuideService {
  VoiceGuideService._();

  static const Duration _timeout = Duration(seconds: 8);
  static const List<String> _models = [
    'openai/gpt-oss-20b',
    'qwen/qwen3.6-27b',
  ];
  static const int _maxSayWords = 45;
  static const Duration _historyTtl = Duration(minutes: 3);
  static const int _historyTurns = 6;

  static int _requestGen = 0;
  static final List<Map<String, String>> _history = [];
  static DateTime? _historyAt;

  static const Set<String> _destinations = {
    'camera',
    'savings',
    'wallet_check',
    'settings',
    'report',
    'history',
    'home',
    'back',
    'accessibility',
    'rename_categories',
    'exit',
    'none',
  };

  static const Set<String> _followups = {
    'read_balance',
    'speech_faster',
    'speech_slower',
    'speech_status',
    'report_counterfeit',
    'report_app',
    'read_page',
    'read_screen',
    'language_tagalog',
    'language_english',
    'set_volume',
    'set_speech_rate',
    'quick_nav_on',
    'quick_nav_off',
  };

  static String _lastSayNorm = '';

  static const Map<String, String> _destAliases = {
    'scan': 'camera',
    'scanner': 'camera',
    'wallet': 'savings',
    'pitaka': 'savings',
    'ipon': 'savings',
    'ai': 'wallet_check',
    'chatbot': 'wallet_check',
    'chatbots': 'wallet_check',
    'chat bot': 'wallet_check',
    'ask_ai': 'wallet_check',
    'suriin': 'wallet_check',
    'help': 'none',
    'unknown': 'none',
  };

  static void cancelInFlight() {
    _requestGen++;
  }

  static void clearHistory() {
    _history.clear();
    _historyAt = null;
    _lastSayNorm = '';
  }

  /// True when [say] is the same line we just spoke. Clears history so Groq
  /// does not keep copying the previous reply.
  static bool isRepeatedSay(String say) {
    final norm = say.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    if (norm.isEmpty) return false;
    if (norm == _lastSayNorm) {
      clearHistory();
      return true;
    }
    _lastSayNorm = norm;
    return false;
  }

  /// "How fast is speech now" — not a request to speed up.
  static bool isSpeechStatusAsk(String utterance) {
    final text = VoiceCommandParser.normalize(utterance);
    if (text.isEmpty) return false;
    if (RegExp(
      r'\b(pabilisin|pabagalin|bilisan|bagalan|speed up|slow down|'
      r'faster|slower|increase|decrease)\b',
    ).hasMatch(text)) {
      return false;
    }
    return RegExp(
      r'\b(gaano kabilis|anong bilis|ano ang bilis|how fast|how slow|'
      r'current speed|speech speed now|bilis (?:ng|nang) (?:pagsasalita|boses))\b',
    ).hasMatch(text);
  }

  /// Voice-primary only: Hold-to-Speak on, TTS on, TalkBack off.
  static bool get isEligible {
    if (isScreenReaderEnabled()) return false;
    if (!DatabaseHelper.voiceCommandsEnabledNotifier.value) return false;
    return TtsService.instance.isEnabled;
  }

  static const String _systemPrompt = '''
You control SonarSight, a Philippine money-reader and wallet app.
You are NOT a chatbot. Do only what the app can do. Replies must be short.
Return ONLY JSON:
{"say":"<one short sentence>","dest":"<one>","followup":"<optional>","value":"<optional>","kind":"do|explain|suggest"}
dest: camera, savings, wallet_check, settings, accessibility, report, history, home, back, rename_categories, exit, none
followup (omit unless needed):
- read_balance = speak wallet total after opening wallet
- speech_faster / speech_slower = nudge TTS speed (use dest none; app applies now)
- set_speech_rate = set absolute speed; put 20-100 in value (e.g. "50"). dest none
- set_volume = set absolute volume; put 0-100 in value. "zero" → value "0". dest none
- language_tagalog / language_english = switch app language now. dest none
- quick_nav_on / quick_nav_off = easy navigation toggle. dest none
- read_page = read current history page (when on history). dest none
- read_screen = describe/read current screen. dest none
- report_counterfeit = open fake-money report
- report_app = open app-problem report
kind:
- do = navigate or change a setting. Prefer followup that EXECUTES the change.
- explain = user asked how a feature works. dest none. One short how-to.
- suggest = ONLY clear off-topic (weather, jokes). Never for misheard gibberish.
Rules:
- Max 22 words in say. No lists of more than 4 items. No small talk.
- Match the user's language (Tagalog, Taglish, or English).
- Off-topic (weather, jokes, news, trivia): kind suggest. Never answer it.
- Misheard / unclear / nonsense (e.g. "to feel"): kind do, dest none, empty say — app will ask to try again. Do NOT invent a home tutorial.
- You cannot send SMS, call, browse, or do anything outside this app.
- camera = scan / read money. savings = wallet / pitaka / expenses.
- wallet_check = open Wallet Check AI chat. "wallet check", "AI", "chatbot", "ask AI", "suriin ang wallet".
- Global anytime: home, help (dest none + short say of commands), report, settings, language_tagalog/language_english.
- Non-global screen commands: stay on this screen (dest none) and set the matching followup. Do NOT bounce to another screen unless they clearly asked to go there.
- settings = open settings. accessibility = open accessibility ONLY if they asked to open it.
- "set volume to zero/100", "set speed to 50": followup set_volume or set_speech_rate with value. dest none. Do NOT open accessibility only to talk.
- "turn to tagalog" / "change language to filipino": followup language_tagalog, dest none. Do NOT only open settings.
- "easy navigation": followup quick_nav_on (or off). dest none. Not help.
- "read current page" / "red current page": on history → followup read_page. Not a category.
- If they want faster/slower speech: dest none plus speech_faster or speech_slower.
- If they ASK the current speed ("gaano kabilis", "how fast is the voice now"): followup speech_status, dest none, kind explain. Do NOT use speech_faster.
- Fake / peke / counterfeit money: dest report plus report_counterfeit.
- "what can I do" / confused / nasaan ako: kind explain, dest none. Name only that screen's real actions. Do not invent features.
- Prefer dest none with a short explain when they only asked a question.
- Use dest to actually open a screen when they asked to go there or try it.
- Flexible Taglish is enough — do not require exact English keywords.
  "dalin mo ako sa settings", "buksan camera", "puntahan ang pitaka" → set dest.
- If they are already doing an in-screen action (save a scan, pick a category, say an amount, yes/no, flash, capture, fill a report, rename a slot), return dest none, empty say, and omit followup so the current screen handles it.
- Never copy or redo the previous assistant line. If unsure, dest none, empty say.
- Never invent features. Do not mention icons or colors unless the user asked to change those. Rename Categories only changes the five names.
- Help examples must NOT use a fixed percent (say "up to 100 percent", never "set speed to 75").
- Screen=home: scan, wallet, report, settings.
- Screen=camera: scan money, flash, save or spend after a scan.
- Screen=savings: balance, add, spend, history, undo last.
- Screen=settings: name, language, flash, accessibility, category names.
- Screen=rename_categories: questions stay dest none, kind explain. What can change = names only. How many = 5. Bills is 3rd by default (Food, Transportation, Bills, Health, General).
- Screen=report: dest none unless they clearly said home, back, camera, wallet, or settings. Send / ipadala / padala / submit is dest none and empty say so the form can send. Do not open settings for those words.
- Screen=history: read page, combined filters (today + food), next page.
- Screen=accessibility: voice on/off, TTS, speech speed, volume, dark mode, easy nav.
''';

  static Future<VoiceGuideHit?> resolve(
    String utterance, {
    required String screen,
  }) async {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    if (!VoiceCommandService.isUsableCommandText(heard)) return null;
    if (!GroqGateway.canCall) {
      debugPrint('[GROQ GUIDE] skipped: gateway not configured');
      return null;
    }
    if (!await _hasInternet()) {
      debugPrint('[GROQ GUIDE] skipped: no internet');
      return null;
    }

    _pruneHistory();
    final gen = _requestGen;
    try {
      for (final model in _models) {
        if (gen != _requestGen) return null;
        var response = await _post(
          heard: heard,
          screen: screen,
          model: model,
          jsonObject: true,
        );
        if (gen != _requestGen) return null;
        if (response.statusCode == 400 &&
            response.body.toLowerCase().contains('response_format')) {
          response = await _post(
            heard: heard,
            screen: screen,
            model: model,
            jsonObject: false,
          );
        }
        if (gen != _requestGen) return null;
        if (response.statusCode != 200) {
          debugPrint('[GROQ GUIDE] HTTP ${response.statusCode} ($model)');
          continue;
        }
        final hit = parseHitFromJson(response.body);
        GroqCommandTrace.record(
          modelName: model,
          heard: heard,
          raw: response.body.length > 400
              ? response.body.substring(0, 400)
              : response.body,
          parsed: hit == null
              ? 'unknown'
              : '${hit.kind}:${hit.dest}${hit.followup == null ? '' : '+${hit.followup}'}',
        );
        GroqCommandTrace.printBanner();
        if (hit == null || !hit.hasWork) return null;
        _remember(heard);
        return hit;
      }
      return null;
    } catch (e) {
      debugPrint('[GROQ GUIDE] failed: $e');
      return null;
    }
  }

  static VoiceGuideHit? parseHitFromJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return _parseHitFromContent(raw);
      final choices = decoded['choices'];
      if (choices is List && choices.isNotEmpty) {
        final first = choices.first;
        if (first is Map) {
          final message = first['message'];
          if (message is Map) {
            final content = _assistantText(message);
            if (content.isNotEmpty) {
              return _parseHitFromContent(content);
            }
          }
        }
      }
      return _parseHitFromContent(raw);
    } catch (_) {
      return _parseHitFromContent(raw);
    }
  }

  static String _assistantText(Map message) {
    final fromContent = _stringifyMessageContent(message['content']);
    if (fromContent.isNotEmpty) return fromContent;
    for (final key in const ['reasoning', 'reasoning_content']) {
      final fromReasoning = _stringifyMessageContent(message[key]);
      if (fromReasoning.isNotEmpty) return fromReasoning;
    }
    return '';
  }

  static String _stringifyMessageContent(Object? content) {
    if (content == null) return '';
    if (content is String) return content.trim();
    if (content is List) {
      final parts = <String>[];
      for (final part in content) {
        if (part is String) {
          parts.add(part);
        } else if (part is Map && part['text'] != null) {
          parts.add('${part['text']}');
        }
      }
      return parts.join().trim();
    }
    return '$content'.trim();
  }

  static VoiceGuideHit? _parseHitFromContent(String content) {
    var text = content
        .replaceAll('```json', '')
        .replaceAll('```', '')
        .trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start >= 0 && end > start) {
      text = text.substring(start, end + 1);
    }
    try {
      final parsed = jsonDecode(text);
      if (parsed is! Map) return null;
      var dest = '${parsed['dest'] ?? parsed['action'] ?? 'none'}'
          .trim()
          .toLowerCase();
      dest = _destAliases[dest] ?? dest;
      if (!_destinations.contains(dest)) dest = 'none';

      var followup = '${parsed['followup'] ?? ''}'.trim().toLowerCase();
      if (followup.isEmpty || followup == 'none') {
        followup = '';
      }
      final resolvedFollowup =
          _followups.contains(followup) ? followup : null;

      var kind = '${parsed['kind'] ?? 'do'}'.trim().toLowerCase();
      if (kind != 'explain' && kind != 'suggest') kind = 'do';
      if (kind == 'explain' || kind == 'suggest') dest = 'none';

      final valueRaw = '${parsed['value'] ?? ''}'.trim();
      final value = valueRaw.isEmpty || valueRaw == 'none' || valueRaw == 'null'
          ? null
          : valueRaw;

      final say = _clipSay('${parsed['say'] ?? ''}');
      if (say.isEmpty && dest == 'none' && resolvedFollowup == null) {
        return null;
      }
      return VoiceGuideHit(
        say: say,
        dest: dest,
        followup: resolvedFollowup,
        value: value,
        kind: kind,
      );
    } catch (_) {
      return null;
    }
  }

  static String _clipSay(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return '';
    final words = cleaned.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.length <= _maxSayWords) return cleaned;
    final clipped = words.take(_maxSayWords).join(' ');
    final sentenceEnd = RegExp(r'.*?[.!?…]').firstMatch(clipped);
    if (sentenceEnd != null &&
        sentenceEnd.group(0)!.trim().split(RegExp(r'\s+')).length >= 6) {
      return sentenceEnd.group(0)!.trim();
    }
    return '$clipped.';
  }

  static void _remember(String heard) {
    _history.add({'role': 'user', 'text': heard});
    while (_history.length > _historyTurns) {
      _history.removeAt(0);
    }
    _historyAt = DateTime.now();
  }

  static void _pruneHistory() {
    final last = _historyAt;
    if (last == null) return;
    if (DateTime.now().difference(last) > _historyTtl) {
      clearHistory();
    }
  }

  static Future<http.Response> _post({
    required String heard,
    required String screen,
    required String model,
    required bool jsonObject,
  }) {
    final language = AppStrings.activeLanguage == 'en' ? 'English' : 'Taglish';
    final recent = _history
        .map((turn) => '${turn['role']}: ${turn['text']}')
        .join('\n');
    final user = StringBuffer()
      ..writeln('Language: $language')
      ..writeln('Screen: $screen')
      ..writeln(_screenFacts(screen))
      ..writeln('Heard: $heard');
    if (recent.isNotEmpty) {
      user
        ..writeln('Recent:')
        ..writeln(recent);
    }
    final body = <String, dynamic>{
      'model': model,
      'temperature': 0,
      'max_completion_tokens': 320,
      'messages': [
        {'role': 'system', 'content': _systemPrompt},
        {'role': 'user', 'content': user.toString()},
      ],
    };
    if (jsonObject) {
      body['response_format'] = {'type': 'json_object'};
    }
    if (model.contains('gpt-oss')) {
      body['reasoning_effort'] = 'low';
    }
    return GroqGateway.chatCompletions(
      body,
      purpose: 'nav',
      timeout: _timeout,
    );
  }

  static String _screenFacts(String screen) {
    switch (screen) {
      case 'rename_categories':
        return 'Facts: This screen can ONLY change the five category NAMES. '
            'Not icons, not colors. Count is 5. Default order: 1 Food, '
            '2 Transportation, 3 Bills, 4 Health, 5 General. Questions use '
            'dest none and kind explain.';
      case 'report':
        return 'Facts: User is filling a report. dest none unless they clearly '
            'said home, back, camera, wallet, or settings. '
            'ipadala/padala/send/submit means dest none and empty say.';
      case 'home':
        return 'Facts: Home actions are scan, wallet, report, settings. '
            'Wallet Check AI chat: say wallet check, AI, or chatbot. '
            'Do not invent features.';
      case 'camera':
        return 'Facts: Camera can scan money, toggle flash, then save or spend. '
            'Do not invent features.';
      case 'savings':
        return 'Facts: Wallet can speak balance, add, spend, open history, '
            'or open Wallet Check (AI / chatbot) for questions.';
      case 'settings':
        return 'Facts: Settings can change name, language, flash, '
            'accessibility, and category names.';
      case 'history':
        return 'Facts: History can read, filter, or change page.';
      case 'accessibility':
        return 'Facts: Accessibility can toggle voice, TTS, speed, volume, '
            'and dark mode.';
      case 'wallet_check':
        return 'Facts: User is in Wallet Check chat. For wallet Q&A '
            '(balance, spending, categories) use dest none and a short say. '
            'If they ask to open/go to a screen (settings, camera, wallet, '
            'history, accessibility, report, home, back), set dest to that '
            'screen — do not require exact keywords; Taglish is fine.';
      default:
        return 'Facts: Only real app actions. Do not invent SMS, calling, '
            'or features this screen does not have.';
    }
  }

  static Future<bool> _hasInternet() async {
    final result = await Connectivity().checkConnectivity();
    return result.any((r) => r != ConnectivityResult.none);
  }
}
