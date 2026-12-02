import 'settings_intent_service.dart';
import 'settings_voice_parser.dart';

/// Where a settings intent came from (for debug logs).
enum SettingsVoiceRoute {
  localRegex,
  groq,
  unknown,
  stale,
}

class SettingsVoiceResolution {
  const SettingsVoiceResolution({
    required this.intent,
    required this.route,
  });

  final SettingsVoiceIntent intent;
  final SettingsVoiceRoute route;

  String get routeLabel {
    switch (route) {
      case SettingsVoiceRoute.localRegex:
        return 'LOCAL_REGEX';
      case SettingsVoiceRoute.groq:
        return 'GROQ';
      case SettingsVoiceRoute.unknown:
        return 'UNKNOWN';
      case SettingsVoiceRoute.stale:
        return 'STALE';
    }
  }

  String get actionLabel {
    final name = intent.action.name;
    final value = intent.value?.trim();
    if (value == null || value.isEmpty) return name;
    return '$name ($value)';
  }
}

/// Resolves settings voice commands: regex-first, Groq when online.
class SettingsVoiceResolver {
  const SettingsVoiceResolver._();

  static final SettingsIntentService _cloud = SettingsIntentService();

  static Future<SettingsVoiceIntent> resolve(
    String utterance, {
    SettingsVoiceSurface surface = SettingsVoiceSurface.main,
    Map<int, String> categoryLabels = const {},
    bool allowCloud = true,
  }) async {
    final detailed = await resolveDetailed(
      utterance,
      surface: surface,
      categoryLabels: categoryLabels,
      allowCloud: allowCloud,
    );
    return detailed.intent;
  }

  static Future<SettingsVoiceResolution> resolveDetailed(
    String utterance, {
    SettingsVoiceSurface surface = SettingsVoiceSurface.main,
    Map<int, String> categoryLabels = const {},
    bool allowCloud = true,
  }) async {
    final local = SettingsVoiceParser.parse(
      utterance,
      surface: surface,
      categoryLabels: categoryLabels,
    );
    if (local.isActionable) {
      GroqCommandTrace.clear();
      return SettingsVoiceResolution(
        intent: local,
        route: SettingsVoiceRoute.localRegex,
      );
    }
    if (!allowCloud) {
      return SettingsVoiceResolution(
        intent: local,
        route: SettingsVoiceRoute.unknown,
      );
    }

    final cloud = await _cloud.resolveOnline(
      utterance,
      surface: surface,
      categoryLabels: categoryLabels,
    );
    if (cloud != null && cloud.isActionable) {
      return SettingsVoiceResolution(
        intent: cloud,
        route: SettingsVoiceRoute.groq,
      );
    }
    if (SettingsIntentService.lastRequestCancelled) {
      return SettingsVoiceResolution(
        intent: local,
        route: SettingsVoiceRoute.stale,
      );
    }

    return SettingsVoiceResolution(
      intent: local,
      route: SettingsVoiceRoute.unknown,
    );
  }
}

/// Parses rename_category value "id:Label" → (id, label).
({int id, String label})? parseRenameCategoryValue(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parts = raw.split(':');
  if (parts.length < 2) return null;
  final id = int.tryParse(parts.first.trim());
  final label = parts.sublist(1).join(':').trim();
  if (id == null || id < 1 || id > 5 || label.isEmpty) return null;
  return (id: id, label: label);
}
