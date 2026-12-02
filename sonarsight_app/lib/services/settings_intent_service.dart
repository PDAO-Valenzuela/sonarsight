import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'groq_gateway.dart';
import 'settings_voice_parser.dart';
import 'voice_command_service.dart';

/// Last Groq command call, for terminal logs. Regex hits leave this empty.
class GroqCommandTrace {
  static String? model;
  static String? utterance;
  static String? rawReply;
  static String? parsedAction;

  static void clear() {
    model = null;
    utterance = null;
    rawReply = null;
    parsedAction = null;
  }

  static void record({
    required String modelName,
    required String heard,
    required String raw,
    required String parsed,
  }) {
    model = modelName;
    utterance = heard;
    rawReply = raw;
    parsedAction = parsed;
  }

  static void printBanner() {
    if (rawReply == null && parsedAction == null) return;
    debugPrint('');
    debugPrint('!!!!!!!!!!!!!!!!! [GROQ COMMAND] !!!!!!!!!!!!!!!!!');
    debugPrint('[GROQ USED]   : yes');
    debugPrint('[GROQ MODEL]  : ${model ?? '(unknown)'}');
    debugPrint('[UTTERANCE]   : ${utterance ?? ''}');
    debugPrint('[GROQ RAW]    : ${rawReply ?? '(empty)'}');
    debugPrint('[GROQ PARSED] : ${parsedAction ?? '(none)'}');
    debugPrint('!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!');
  }
}

/// Online Groq fallback when regex settings parsing returns [unknown].
class SettingsIntentService {
  static const List<String> _modelCandidates = [
    'openai/gpt-oss-20b',
    'qwen/qwen3.6-27b',
  ];

  static int _requestGen = 0;
  static bool lastRequestCancelled = false;

  /// Drops an in-flight command classify so a newer user action cannot hear
  /// a late Groq reply from the previous utterance.
  static void cancelInFlight() {
    _requestGen++;
    lastRequestCancelled = true;
  }

  static const String _systemPrompt = '''
You classify spoken commands for SonarSight, a blind-friendly wallet app.
Return ONLY compact JSON with keys "action" and optional "value".
The app CAN do these actions (use one of them — do not invent others):
help, describe_screen, list_categories, read_category_name,
count_categories, explain_rename_what, read_category_ordinal,
rename_category, save_categories, reset_categories,
back, back_to_settings, home, change_name, save_name, read_current_name,
language_tagalog, language_english, auto_flash_on, auto_flash_off,
open_accessibility, open_rename_categories, clear_history,
voice_on, voice_off, tts_on, tts_off, double_tap_on, double_tap_off,
speech_faster, speech_slower, speech_rate, reset_speech, volume_up, volume_down, volume,
quick_nav_on, quick_nav_off, dark_mode_on, dark_mode_off, unknown
The app CANNOT: browse the web, write files, answer trivia, or chat.
Rules:
- describe_screen = user asks what is on this screen ("ano ulit meron sa screen ko", "what's on my screen").
- list_categories = user wants the five category names read.
- count_categories = "ilan ang pwedeng baguhin" / how many can I change. Answer is five names. Not icons or colors.
- explain_rename_what = "ano bang pwedeng baguhin". ONLY category names. The app cannot change icons or colors.
- read_category_ordinal value "3:Bills" = "pang ilan yung bills". Default Bills is 3.
- read_category_name value "1"-"5" = one category (unang/pangalawa/pangatlo/huli).
- NEVER invent icons, colors, or features the app does not have.
- rename_category value "id:Label" e.g. "2:Sapatos". Works for category 1, 2, 3, 4, and 5.
- reset_categories = restore previous/default names. Whole command matters:
  "ibalik sa dati", "balik sa dati", "restore default" → reset_categories.
  NEVER map those to back or home.
- speech_rate value "50" = set TTS speed to that percent (20-100). Prefer absolute over volume_up/down.
  "set speed to 50", "set speed 250" (STT for fifty) → speech_rate value "50".
  Never invent a sample percent in help text.
- volume value "0"-"100" = absolute speech volume. "set volume to zero" → volume value "0".
  "set volume to 100" → volume value "100". Prefer absolute over volume_up/down when a number is named.
- quick_nav_on / quick_nav_off = easy navigation. Bare "easy navigation" → quick_nav_on.
- language_tagalog / language_english = switch language now ("turn to tagalog", "change to filipino").
- reset_speech = restore default speech rate (50) and volume. Accessibility only.
  "i-reset ang settings", "i-reset ang bilis".
- back = leave this screen. "bumalik", "bumalik sa nakaraang screen", "go back".
  Do not use back for ibalik/restore or for "nakaraang pahina" (pagination).
- tts_on = turn speech back on. "buksan ang text to speech", "buksan ang tts",
  "turn on tts".
- For change_name put ONLY the person's name in value.
- Taglish examples:
  "ano ulit meron sa screen ko" → describe_screen
  "gawin mong sapatos yung pangalawang kategorya" → rename_category value "2:Sapatos"
  "gawing pagkain ang unang category" → rename_category value "1:Pagkain"
  "gawin mong bills yung pangatlong kategorya" → rename_category value "3:Bills"
  "ang sabi ko yung pangatlong kategorya baguhin mo at gawing pera" → rename_category value "3:Pera"
  "pwede mo bang ibalik sa dati" → reset_categories
  "ibalik mo sa dati yung nakasulat na kategorya" → reset_categories
  NEVER map restore/ibalik-sa-dati to list_categories.
  "bumalik sa nakaraang page" → back
  "buksan ang text to speech" → tts_on
  "buksan ang tts" → tts_on
  "anong pangalan ng category ang nakasulat" → list_categories
  "set volume to zero" → volume value "0"
  "can you set the volume to 100" → volume value "100"
  "set speed 50" → speech_rate value "50"
  "easy navigation" → quick_nav_on
  "turn to tagalog" → language_tagalog
- "magkano pera ko" is NOT reset_categories and NOT a settings action. Use unknown on this surface.
- unknown ONLY if the request is not an app action. Screen questions are describe_screen.
- Output one complete JSON object. No markdown.
''';

  Future<SettingsVoiceIntent?> resolveOnline(
    String utterance, {
    SettingsVoiceSurface surface = SettingsVoiceSurface.main,
    Map<int, String> categoryLabels = const {},
  }) async {
    final local = SettingsVoiceParser.parse(
      utterance,
      surface: surface,
      categoryLabels: categoryLabels,
    );
    if (local.isActionable) {
      GroqCommandTrace.clear();
      return local;
    }

    GroqCommandTrace.clear();
    lastRequestCancelled = false;
    final gen = ++_requestGen;
    if (!await _hasInternet()) {
      debugPrint('[GROQ COMMAND] skipped: no internet');
      return null;
    }
        if (gen != _requestGen) {
          lastRequestCancelled = true;
          return null;
        }

    if (!GroqGateway.canCall) {
      debugPrint('[GROQ COMMAND] skipped: groq-proxy and GROQ_API_KEY missing');
      return null;
    }

    final categoryContext = categoryLabels.entries
        .map((e) => '${e.key}:${e.value}')
        .join(', ');

    final userContent = StringBuffer()
      ..write('Surface: ${surface.name}.')
      ..write(' Categories: ${categoryContext.isEmpty ? "1:Food,2:Transportation,3:Bills,4:Health,5:General" : categoryContext}.')
      ..write(' Utterance: ${VoiceCommandParser.normalize(utterance)}');

    Object? lastError;
    debugPrint(
      '[GROQ COMMAND] requesting intent for: '
      '${VoiceCommandParser.normalize(utterance)}',
    );
    for (final model in _modelCandidates) {
        if (gen != _requestGen) {
          lastRequestCancelled = true;
          return null;
        }
      try {
        final intent = await _requestModel(
          model: model,
          userContent: userContent.toString(),
        );
        if (gen != _requestGen) {
          lastRequestCancelled = true;
          return null;
        }
        if (intent != null) return intent;
      } catch (e) {
        lastError = e;
        debugPrint('SettingsIntent Groq model $model failed: $e');
      }
    }

    if (lastError != null) {
      debugPrint('SettingsIntent Groq all models failed: $lastError');
    }
    return null;
  }

  Future<SettingsVoiceIntent?> _requestModel({
    required String model,
    required String userContent,
  }) async {
    var response = await _postChat(
      model: model,
      userContent: userContent,
      jsonObject: true,
    );
    if (response.statusCode == 400 &&
        response.body.toLowerCase().contains('response_format')) {
      response = await _postChat(
        model: model,
        userContent: userContent,
        jsonObject: false,
      );
    }

    if (response.statusCode != 200) {
      debugPrint(
        'SettingsIntent Groq HTTP ${response.statusCode} ($model): '
        '${response.body.length > 200 ? response.body.substring(0, 200) : response.body}',
      );
      return null;
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return null;
    final first = choices.first;
    if (first is! Map) return null;
    final message = first['message'];
    if (message is! Map) return null;
    var content = _assistantText(message);
    if (content.isEmpty) {
      GroqCommandTrace.record(
        modelName: model,
        heard: userContent,
        raw: '(empty content)',
        parsed: 'unknown',
      );
      GroqCommandTrace.printBanner();
      return null;
    }

    content = content
        .replaceAll('```json', '')
        .replaceAll('```', '')
        .trim();
    final jsonText = _coerceJsonObject(content) ?? content;

    try {
      final parsed = jsonDecode(jsonText);
      if (parsed is! Map) {
        GroqCommandTrace.record(
          modelName: model,
          heard: userContent,
          raw: content,
          parsed: 'unreadable',
        );
        GroqCommandTrace.printBanner();
        return null;
      }
      final action = '${parsed['action'] ?? 'unknown'}';
      final value = parsed['value']?.toString();
      final intent = SettingsVoiceParser.fromCloudAction(action, value: value);
      GroqCommandTrace.record(
        modelName: model,
        heard: userContent,
        raw: jsonText,
        parsed: intent.isActionable
            ? '${intent.action.name}${value == null || value.isEmpty ? '' : ' ($value)'}'
            : 'unknown ($action)',
      );
      GroqCommandTrace.printBanner();
      return intent.isActionable ? intent : null;
    } catch (e) {
      GroqCommandTrace.record(
        modelName: model,
        heard: userContent,
        raw: content,
        parsed: 'json_error: $e',
      );
      GroqCommandTrace.printBanner();
      return null;
    }
  }

  Future<http.Response> _postChat({
    required String model,
    required String userContent,
    required bool jsonObject,
  }) {
    final body = <String, dynamic>{
      'model': model,
      'temperature': 0,
      'max_completion_tokens': 256,
      'messages': [
        {'role': 'system', 'content': _systemPrompt},
        {'role': 'user', 'content': userContent},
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
      purpose: 'settings',
      timeout: const Duration(seconds: 6),
    );
  }

  static String _assistantText(Map message) {
    final content = message['content'];
    final fromContent = _stringifyMessageContent(content);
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

  /// Recovers compact command JSON when a reasoning model truncates braces.
  static String? _coerceJsonObject(String raw) {
    final start = raw.indexOf('{');
    if (start < 0) return null;
    final chunk = raw.substring(start).trim();
    try {
      final decoded = jsonDecode(chunk);
      return decoded is Map ? chunk : null;
    } catch (_) {}

    var repaired = chunk;
    if (!repaired.contains('"')) return null;
    final quoteCount = '"'.allMatches(repaired.replaceAll(r'\"', '')).length;
    if (quoteCount.isOdd) repaired = '$repaired"';
    final opens = '{'.allMatches(repaired).length;
    final closes = '}'.allMatches(repaired).length;
    if (opens > closes) {
      repaired = repaired + ('}' * (opens - closes));
    }
    try {
      final decoded = jsonDecode(repaired);
      return decoded is Map ? repaired : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _hasInternet() async {
    final results = await Connectivity().checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }
}
