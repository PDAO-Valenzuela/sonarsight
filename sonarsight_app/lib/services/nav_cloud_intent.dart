import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'groq_gateway.dart';
import 'settings_intent_service.dart';
import 'voice_command_service.dart';

class CloudNavHit {
  const CloudNavHit(this.dest, {this.followup});
  final String dest;
  final String? followup;
}

/// Fast Groq fallback when local regex does not recognize a navigation command.
///
/// Regex stays first (instant). This runs only on a miss, with a short timeout,
/// so testers who say Taglish like "buksan ang camera" still reach the screen.
class NavCloudIntent {
  NavCloudIntent._();

  static const Duration _timeout = Duration(seconds: 8);
  static const List<String> _models = [
    'openai/gpt-oss-20b',
    'qwen/qwen3.6-27b',
  ];
  static int _requestGen = 0;

  static void cancelInFlight() {
    _requestGen++;
  }

  static const Set<String> _destinations = {
    'camera',
    'savings',
    'wallet_check',
    'settings',
    'report',
    'history',
    'home',
    'back',
    'help',
    'accessibility',
    'rename_categories',
  };

  static const Set<String> _followups = {
    'read_balance',
  };

  static const String _systemPrompt = '''
You are the navigation assistant for SonarSight, a Philippine money-reader app for blind and low-vision users.
Return ONLY JSON: {"action":"<one>","followup":"<optional>"}
Allowed action values:
camera, savings, wallet_check, settings, report, history, home, back, help, accessibility, rename_categories, unknown
Optional followup (only when it is part of the request):
- read_balance = after opening the wallet, speak how much money they have. Use for "magkano ang pera ko", "how much do I have", "ano balanse ko".
Omit followup for a plain "open wallet" / "buksan ang pitaka".
Meanings:
- camera = scan / read / detect / kunan / i-scan money or open camera
- savings = wallet / pitaka / ipon / alkansya / expenses / gastusin / money tracker (the wallet screen, not the AI chat)
- wallet_check = Wallet Check chatbot / AI chat / Suriin ang Wallet. Use for "wallet check", "AI", "chatbot", "ask AI", "suriin ang wallet", "open the AI"
- settings = settings / setting / preferences / configuration
- accessibility = speech speed, volume, voice commands, TTS, flash, TalkBack-related settings
- rename_categories = rename or change category names
- report = report a problem, feedback, fake / counterfeit money
- history = transaction history / kasaysayan / past expenses
- home = go home / main menu
- back = go back one screen (not home)
- help = what can I say / list commands / paano gamitin
- unknown = clearly not an app command (trivia, weather, unrelated chat)
Prefer a real action over unknown whenever the user is trying to move around the app.
Do NOT classify in-screen actions as navigation. Use unknown for speech speed, volume, TTS on/off, voice commands on/off, flash, language toggle, rename-a-slot, save name, or yes/no. The current screen handles those.
Use settings, accessibility, or rename_categories only when they want to OPEN that screen.
Taglish and misheard STT are normal: "setting", "seting", "buksan camera", "punta sa pitaka", "i-scan ang pera".
Also map take-me / escort phrases: "dalin mo ako", "dalhin mo ako", "ihatid", "take me to", "bring me to", "puntahan".
How-to questions ("paano pumunta", "how do I open") without a clear go-now intent → unknown (Wallet Check chat answers those).
''';

  /// Returns a destination (and optional follow-up like read_balance), or null.
  static Future<CloudNavHit?> resolve(String utterance) async {
    final heard = VoiceCommandParser.normalize(utterance).trim();
    if (!VoiceCommandService.isUsableCommandText(heard)) return null;
    if (!GroqGateway.canCall) {
      debugPrint('[GROQ NAV] skipped: gateway not configured');
      return null;
    }
    if (!await _hasInternet()) {
      debugPrint('[GROQ NAV] skipped: no internet');
      return null;
    }

    final gen = _requestGen;
    try {
      for (final model in _models) {
        if (gen != _requestGen) return null;
        var response = await _post(heard, model: model, jsonObject: true);
        if (gen != _requestGen) return null;
        if (response.statusCode == 400 &&
            response.body.toLowerCase().contains('response_format')) {
          response = await _post(heard, model: model, jsonObject: false);
        }
        if (gen != _requestGen) return null;
        if (response.statusCode != 200) {
          debugPrint('[GROQ NAV] HTTP ${response.statusCode} ($model)');
          continue;
        }
        final hit = _parseHit(response.body);
        GroqCommandTrace.record(
          modelName: model,
          heard: heard,
          raw: response.body.length > 400
              ? response.body.substring(0, 400)
              : response.body,
          parsed: hit == null
              ? 'unknown'
              : (hit.followup == null
                    ? hit.dest
                    : '${hit.dest}+${hit.followup}'),
        );
        GroqCommandTrace.printBanner();
        if (hit == null || hit.dest == 'unknown') return null;
        if (hit.dest == 'help') return hit;
        if (_destinations.contains(hit.dest)) return hit;
        return null;
      }
      return null;
    } catch (e) {
      debugPrint('[GROQ NAV] failed: $e');
      return null;
    }
  }

  static String? parseActionFromJson(String raw) => _parseHit(raw)?.dest;

  static CloudNavHit? parseHitFromJson(String raw) => _parseHit(raw);

  static CloudNavHit? _parseHit(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return _parseHitFromContent(body);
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
      return _parseHitFromContent(body);
    } catch (_) {
      return _parseHitFromContent(body);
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

  static CloudNavHit? _parseHitFromContent(String content) {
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
      var action = '${parsed['action'] ?? ''}'.trim().toLowerCase();
      if (action.isEmpty) return null;
      action = _normalizeDest(action);
      final followup = _normalizeFollowup('${parsed['followup'] ?? ''}');
      return CloudNavHit(action, followup: followup);
    } catch (_) {
      return null;
    }
  }

  static String _normalizeDest(String action) {
    if (action == 'wallet' || action == 'pitaka' || action == 'ipon') {
      return 'savings';
    }
    if (action == 'scan' || action == 'detect') return 'camera';
    if (action == 'setting' || action == 'preferences') return 'settings';
    if (action == 'access' || action == 'accessibility_settings') {
      return 'accessibility';
    }
    if (action == 'rename' || action == 'rename_category') {
      return 'rename_categories';
    }
    return action;
  }

  static String? _normalizeFollowup(String raw) {
    final value = raw.trim().toLowerCase();
    if (value.isEmpty || value == 'none' || value == 'null') return null;
    if (value == 'balance' ||
        value == 'announce_balance' ||
        value == 'read_balance') {
      return 'read_balance';
    }
    if (_followups.contains(value)) return value;
    return null;
  }

  static Future<http.Response> _post(
    String heard, {
    required String model,
    required bool jsonObject,
  }) {
    final body = <String, dynamic>{
      'model': model,
      'temperature': 0,
      'max_completion_tokens': 256,
      'messages': [
        {'role': 'system', 'content': _systemPrompt},
        {'role': 'user', 'content': 'Utterance: $heard'},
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
      purpose: 'wallet',
      timeout: _timeout,
    );
  }

  static Future<bool> _hasInternet() async {
    final result = await Connectivity().checkConnectivity();
    return result.any((r) => r != ConnectivityResult.none);
  }
}
