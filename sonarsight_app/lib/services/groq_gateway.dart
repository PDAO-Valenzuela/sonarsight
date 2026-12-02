import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_env.dart';

/// Groq chat calls go through the Supabase `groq-proxy` function first.
/// Release APKs also bake `GROQ_API_KEY` from dart_defines.json so wallet AI
/// still works if the proxy is not deployed yet.
class GroqGateway {
  GroqGateway._();

  static const String _directEndpoint =
      'https://api.groq.com/openai/v1/chat/completions';

  static String get _supabaseUrl {
    final primary = envOrEmpty('SONARSIGHT_SUPABASE_URL');
    if (primary.isNotEmpty) return primary;
    return envOrEmpty('VITE_SUPABASE_URL');
  }

  static String get _supabaseAnonKey {
    final primary = envOrEmpty('SONARSIGHT_SUPABASE_ANON_KEY');
    if (primary.isNotEmpty) return primary;
    final viteDefault = envOrEmpty('VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY');
    if (viteDefault.isNotEmpty) return viteDefault;
    return envOrEmpty('VITE_SUPABASE_PUBLISHABLE_KEY');
  }

  static String get _directKey => envOrEmpty('GROQ_API_KEY');

  static bool get canCall =>
      (_supabaseUrl.isNotEmpty && _supabaseAnonKey.isNotEmpty) ||
      _directKey.isNotEmpty;

  /// QA marker. Present only while an offline/no-Groq run is in progress.
  /// Delete the file to restore live Groq. Never set in release builds.
  static const String qaBlockMarkerPath =
      '/sdcard/Android/data/com.sonarsight.app/files/qa_block_groq';

  static Future<http.Response> chatCompletions(
    Map<String, dynamic> body, {
    String purpose = 'wallet',
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (kDebugMode && await File(qaBlockMarkerPath).exists()) {
      throw StateError('Groq HTTP blocked by QA marker $qaBlockMarkerPath');
    }
    final proxy = await _tryProxy(body, purpose: purpose, timeout: timeout);
    if (proxy != null) return proxy;

    if (_directKey.isEmpty) {
      throw StateError(
        'groq-proxy unavailable and GROQ_API_KEY is not configured',
      );
    }
    return http
        .post(
          Uri.parse(_directEndpoint),
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Authorization': 'Bearer $_directKey',
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);
  }

  static Future<http.Response?> _tryProxy(
    Map<String, dynamic> body, {
    required String purpose,
    required Duration timeout,
  }) async {
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) return null;
    final uri = Uri.parse('$_supabaseUrl/functions/v1/groq-proxy');
    try {
      final headers = <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        'apikey': _supabaseAnonKey,
        'x-sonarsight-purpose': purpose,
      };
      if (!_supabaseAnonKey.startsWith('sb_publishable_')) {
        headers['Authorization'] = 'Bearer $_supabaseAnonKey';
      }
      final response = await http
          .post(
            uri,
            headers: headers,
            body: jsonEncode({
              'purpose': purpose,
              'body': body,
            }),
          )
          .timeout(timeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      debugPrint(
        '[GROQ] proxy HTTP ${response.statusCode}; falling back if a local key exists',
      );
    } catch (e) {
      debugPrint('[GROQ] proxy failed: $e');
    }
    return null;
  }
}
