import '../config/ai_rules.dart';

class IntentService {
  /// Maps spoken text to a savings voice action via [AIRules.voiceIntents].
  /// Returns the first matching action, or `UNKNOWN_INTENT` if none match.
  String parseIntent(String spokenText) {
    final lower = spokenText.toLowerCase();
    for (final entry in AIRules.voiceIntents.entries) {
      if (lower.contains(entry.key)) {
        return entry.value;
      }
    }
    return 'UNKNOWN_INTENT';
  }
}
