import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';

Future<void> setPreferredTtsLanguage(
  FlutterTts tts, {
  Locale? localeOverride,
}) async {
  final locale = localeOverride ?? WidgetsBinding.instance.platformDispatcher.locale;
  final languageCode = locale.languageCode.toLowerCase();
  final countryCode = (locale.countryCode ?? '').toUpperCase();

  final candidates = <String>[];
  if (languageCode == 'fil' || languageCode == 'tl' || countryCode == 'PH') {
    candidates
      ..add('fil-PH')
      ..add('tl-PH');
  }
  candidates.add('en-US');

  for (final language in candidates.toSet()) {
    try {
      final result = await tts.setLanguage(language);
      if (_isSupportedLanguageResult(result)) {
        return;
      }
    } catch (_) {
      // Try next fallback language.
    }
  }
}

bool _isSupportedLanguageResult(dynamic result) {
  return result == null ||
      result == true ||
      result == 1 ||
      result == '1' ||
      result == 'true';
}