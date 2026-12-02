import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Safe read of a dotenv key. Returns '' when env was never loaded (e.g. some
/// integration-test entrypoints) so screens do not throw [NotInitializedError].
String envOrEmpty(String key) {
  if (!dotenv.isInitialized) return '';
  return (dotenv.env[key] ?? '').trim();
}

/// Loads environment for the app **without** bundling a private `.env` in the APK.
///
/// Sources (first non-empty value wins per key):
/// 1. `--dart-define` / `--dart-define-from-file` (use this for release builds)
/// 2. Local filesystem `.env` in **debug** only (never packaged into the APK)
///
/// Example release build:
/// `flutter build apk --release --dart-define-from-file=dart_defines.json`
Future<void> loadAppEnvironment() async {
  final values = <String, String>{};

  void put(String key, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    values.putIfAbsent(key, () => trimmed);
  }

  put('VITE_SUPABASE_URL', const String.fromEnvironment('VITE_SUPABASE_URL'));
  put(
    'VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY',
    const String.fromEnvironment('VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY'),
  );
  put(
    'VITE_SUPABASE_PUBLISHABLE_KEY',
    const String.fromEnvironment('VITE_SUPABASE_PUBLISHABLE_KEY'),
  );
  put(
    'SONARSIGHT_SUPABASE_URL',
    const String.fromEnvironment('SONARSIGHT_SUPABASE_URL'),
  );
  put(
    'SONARSIGHT_SUPABASE_ANON_KEY',
    const String.fromEnvironment('SONARSIGHT_SUPABASE_ANON_KEY'),
  );
  put('GROQ_API_KEY', const String.fromEnvironment('GROQ_API_KEY'));
  put('REPORT_URL', const String.fromEnvironment('REPORT_URL'));
  put(
    'SONARSIGHT_REPORT_URL',
    const String.fromEnvironment('SONARSIGHT_REPORT_URL'),
  );

  if (kDebugMode && !kIsWeb) {
    for (final path in <String>['.env', 'sonarsight_app/.env']) {
      final file = File(path);
      if (!file.existsSync()) continue;
      try {
        final parsed = _parseEnvFile(file.readAsStringSync());
        for (final entry in parsed.entries) {
          values.putIfAbsent(entry.key, () => entry.value);
        }
        break;
      } catch (error) {
        debugPrint('[ENV] Could not read $path: $error');
      }
    }
  }

  final buffer = StringBuffer();
  for (final entry in values.entries) {
    buffer.writeln('${entry.key}=${entry.value}');
  }
  dotenv.loadFromString(
    envString: buffer.toString(),
    isOptional: true,
  );
  final hasSupabaseUrl = (values['VITE_SUPABASE_URL'] ??
          values['SONARSIGHT_SUPABASE_URL'] ??
          '')
      .isNotEmpty;
  final hasSupabaseKey = (values['VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY'] ??
          values['VITE_SUPABASE_PUBLISHABLE_KEY'] ??
          values['SONARSIGHT_SUPABASE_ANON_KEY'] ??
          '')
      .isNotEmpty;
  final hasGroqKey = (values['GROQ_API_KEY'] ?? '').isNotEmpty;
  debugPrint(
    '[ENV] keys=${values.length} supabaseUrl=$hasSupabaseUrl '
    'supabaseKey=$hasSupabaseKey groqKey=$hasGroqKey debug=$kDebugMode',
  );
  if (!hasSupabaseUrl || !hasSupabaseKey) {
    debugPrint(
      '[ENV] Report send needs --dart-define-from-file=dart_defines.json. '
      'A device cannot read the PC .env file.',
    );
  }
  if (!hasGroqKey) {
    debugPrint(
      '[ENV] GROQ_API_KEY omitted. Wallet AI uses the groq-proxy Edge Function '
      'when Supabase URL + anon key are set. Direct Groq key is a debug fallback only.',
    );
  }
}

Map<String, String> _parseEnvFile(String contents) {
  final out = <String, String>{};
  for (final rawLine in contents.split('\n')) {
    var line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('export ')) {
      line = line.substring(7).trim();
    }
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim();
    var value = line.substring(eq + 1).trim();
    if ((value.startsWith('"') && value.endsWith('"')) ||
        (value.startsWith("'") && value.endsWith("'"))) {
      value = value.substring(1, value.length - 1);
    }
    if (key.isEmpty) continue;
    out[key] = value;
  }
  return out;
}
