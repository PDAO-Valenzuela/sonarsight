import 'voice_command_service.dart';
import '../utils/app_strings.dart';

/// Short, local “where am I / what can I say” lines for Hold-to-Speak users.
///
/// Groq is not used here. Replies only name actions the current screen can do.
class VoiceScreenGuide {
  VoiceScreenGuide._();

  static const Set<String> screens = {
    'home',
    'camera',
    'savings',
    'settings',
    'accessibility',
    'rename_categories',
    'report',
    'history',
    'wallet_check',
    'savings_goal',
  };

  /// Lost, confused, mumbling, or “what now” — not a command to run.
  static bool isOrientationAsk(String utterance) {
    final text = VoiceCommandParser.normalize(utterance).trim();
    if (text.isEmpty) return false;
    if (text.length > 90) return false;
    final nav = VoiceCommandParser.parseGlobalNavIntent(utterance);
    if (nav != null && !VoiceCommandParser.isHelpCommand(utterance)) {
      return false;
    }
    if (RegExp(
      r'^(ha+|h+u+h+|ano\??|ano ba|ano to|ano ito|anong ito|what|'
      r'uhm+|u+m+|ah+|e+h+|hmm+|m+m+|teka|wait|teka lang|wait lang|'
      r'sige teka|paano)$',
      caseSensitive: false,
    ).hasMatch(text)) {
      return true;
    }
    return RegExp(
      r'(anong pwedeng gawin|ano ang pwedeng gawin|anong pwede gawin|'
      r'ano ang pwede gawin|ano bang pwedeng gawin|anong pwede kong gawin|'
      r'ano ang gagawin|anong gagawin|anong susunod|ano ngayon|'
      r'what can i (?:say|do)|what (?:to|do i) do|what now|what next|'
      r'nasaan ako|where am i|anong screen|'
      r'paano (?:ba |to |ito |gamitin)|how (?:do i|to) use|'
      r'\bewan\b|\bewan ko\b|hindi ko alam|i don t know|i dont know|'
      r'confused|confuse|hindi ko gets|di ko gets)',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// User asked the app to do something it cannot do.
  static bool isImpossibleAsk(String utterance) {
    final text = VoiceCommandParser.normalize(utterance);
    if (text.isEmpty) return false;
    if (RegExp(
      r'\b(dark mode|light mode|i-?on ang dark|i-?off ang dark)\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      return false;
    }
    return RegExp(
      r'\b(icon|kulay|color|colours?|wallpaper|'
      r'sms|text message|tawag|tumawag|phone call|'
      r'weather|panahon|facebook|tiktok|youtube|google|'
      r'browse|internet search)\b',
      caseSensitive: false,
    ).hasMatch(text);
  }

  /// Short open cue for tap + voice. Name only — screen continues with
  /// the next useful line (balance, chooser, list, etc.).
  static String reply(String screen) {
    switch (screen) {
      case 'camera':
        return AppStrings.get('open_camera');
      case 'savings':
        return AppStrings.get('open_wallet');
      case 'settings':
        return AppStrings.get('open_settings');
      case 'accessibility':
        return AppStrings.get('guide_accessibility');
      case 'rename_categories':
        return AppStrings.get('open_rename');
      case 'report':
        return AppStrings.get('open_report');
      case 'history':
        return AppStrings.get('open_history');
      case 'wallet_check':
        return AppStrings.get('open_wallet_check');
      case 'savings_goal':
        return AppStrings.get('wallet_goal_open');
      case 'home':
      default:
        return AppStrings.get('open_home');
    }
  }

  /// Brief “what can I do here” for help / lost / how-to asks — not just a name.
  static String help(String screen) {
    switch (screen) {
      case 'camera':
        return AppStrings.get('camera_help_main');
      case 'savings':
        return AppStrings.get('savings_help_tts');
      case 'settings':
        return AppStrings.get('settings_help_tts');
      case 'accessibility':
        return AppStrings.get('access_help_tts');
      case 'rename_categories':
        return AppStrings.get('rename_help_tts');
      case 'report':
        return AppStrings.get('report_help_chooser');
      case 'history':
        return AppStrings.get('transactions_help_tts');
      case 'wallet_check':
        return AppStrings.get('wallet_check_help_tts');
      case 'savings_goal':
        return AppStrings.get('wallet_goal_help_tts');
      case 'home':
      default:
        return AppStrings.get('home_help_tts');
    }
  }

  static String replyForDest(String dest) {
    return reply(switch (dest) {
      'camera' => 'camera',
      'savings' => 'savings',
      'settings' => 'settings',
      'accessibility' => 'accessibility',
      'rename_categories' => 'rename_categories',
      'report' => 'report',
      'history' => 'history',
      'wallet_check' => 'wallet_check',
      _ => 'home',
    });
  }

  static String cantDoHere(String screen) {
    return AppStrings.get(
      'guide_cant_do',
      params: {'can': help(screen)},
    );
  }
}
