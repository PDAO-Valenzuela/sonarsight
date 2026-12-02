import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../utils/app_ui_prefs.dart';
import 'accessible_announce.dart';
import 'settings_voice_parser.dart';
import 'tts_service.dart';
import 'voice_interaction_helper.dart';

/// Applies accessibility/settings toggles from any screen (rate, volume,
/// dark mode, easy nav, auto flash/scan) so users are not forced into Settings.
Future<bool> applyGlobalSettingsVoice(
  BuildContext context,
  String utterance, {
  bool isFinalResult = false,
}) async {
  if (!isFinalResult) return false;
  if (!context.mounted) return false;

  final intent = SettingsVoiceParser.parse(
    utterance,
    surface: SettingsVoiceSurface.accessibility,
  );
  if (!intent.isActionable) return false;
  if (!_isGloballyApplicable(intent.action)) return false;

  final reply = await _apply(intent);
  if (reply == null) return false;
  if (!context.mounted) return true;
  await speakAccessible(reply, context: context, interrupt: true, paced: false);
  VoiceCommandLog.summary(
    input: utterance,
    routeType: 'GLOBAL_SETTINGS',
    action: intent.action.name,
    response: reply,
  );
  return true;
}

bool _isGloballyApplicable(SettingsVoiceAction action) {
  switch (action) {
    case SettingsVoiceAction.speechFaster:
    case SettingsVoiceAction.speechSlower:
    case SettingsVoiceAction.speechRate:
    case SettingsVoiceAction.resetSpeech:
    case SettingsVoiceAction.volumeUp:
    case SettingsVoiceAction.volumeDown:
    case SettingsVoiceAction.volume:
    case SettingsVoiceAction.darkModeOn:
    case SettingsVoiceAction.darkModeOff:
    case SettingsVoiceAction.quickNavOn:
    case SettingsVoiceAction.quickNavOff:
    case SettingsVoiceAction.autoFlashOn:
    case SettingsVoiceAction.autoFlashOff:
    case SettingsVoiceAction.autoScanOn:
    case SettingsVoiceAction.autoScanOff:
      return true;
    default:
      return false;
  }
}

Future<String?> _apply(SettingsVoiceIntent intent) async {
  switch (intent.action) {
    case SettingsVoiceAction.speechFaster:
      final next = await TtsService.instance.nudgeSpeechRate(
        TtsService.speechRateNudge,
      );
      await DatabaseHelper.instance.setTtsRate(next);
      return AppStrings.get(
        'speech_rate_set',
        params: {'rate': '${(next * 100).round()}'},
      );
    case SettingsVoiceAction.speechSlower:
      final next = await TtsService.instance.nudgeSpeechRate(
        -TtsService.speechRateNudge,
      );
      await DatabaseHelper.instance.setTtsRate(next);
      return AppStrings.get(
        'speech_rate_set',
        params: {'rate': '${(next * 100).round()}'},
      );
    case SettingsVoiceAction.speechRate:
      final n = int.tryParse((intent.value ?? '').trim());
      if (n == null) return AppStrings.get('command_not_recognized');
      final next = TtsService.clampSpeechRate(n / 100.0);
      await DatabaseHelper.instance.setTtsRate(next);
      await TtsService.instance.setSpeechRate(next);
      return AppStrings.get(
        'speech_rate_set',
        params: {'rate': '${(next * 100).round()}'},
      );
    case SettingsVoiceAction.volumeUp:
      return _nudgeVolume(0.1);
    case SettingsVoiceAction.volumeDown:
      return _nudgeVolume(-0.1);
    case SettingsVoiceAction.volume:
      final n = int.tryParse((intent.value ?? '').trim());
      if (n == null) return AppStrings.get('command_not_recognized');
      final next = (n / 100.0).clamp(0.0, 1.0);
      await DatabaseHelper.instance.setTtsVolume(next);
      await TtsService.instance.setVolume(next);
      return AppStrings.get(
        'speech_volume_set',
        params: {'rate': '${(next * 100).round()}'},
      );
    case SettingsVoiceAction.resetSpeech:
      await DatabaseHelper.instance.setTtsRate(TtsService.defaultSpeechRate);
      await DatabaseHelper.instance.setTtsVolume(TtsService.defaultVolume);
      await TtsService.instance.setSpeechRate(TtsService.defaultSpeechRate);
      await TtsService.instance.setVolume(TtsService.defaultVolume);
      return AppStrings.get('speech_reset_ok');
    case SettingsVoiceAction.darkModeOn:
      AppColors.setDarkMode(true);
      await DatabaseHelper.instance.setDarkModeEnabled(true);
      return AppStrings.get('dark_mode_on');
    case SettingsVoiceAction.darkModeOff:
      AppColors.setDarkMode(false);
      await DatabaseHelper.instance.setDarkModeEnabled(false);
      return AppStrings.get('dark_mode_off');
    case SettingsVoiceAction.quickNavOn:
      AppUiPrefs.setQuickNavAlways(true);
      await DatabaseHelper.instance.setQuickNavAlways(true);
      return AppStrings.get('quick_nav_on');
    case SettingsVoiceAction.quickNavOff:
      AppUiPrefs.setQuickNavAlways(false);
      await DatabaseHelper.instance.setQuickNavAlways(false);
      return AppStrings.get('quick_nav_off');
    case SettingsVoiceAction.autoFlashOn:
      await DatabaseHelper.instance.setAutoFlashEnabled(true);
      return AppStrings.get('auto_flash_on');
    case SettingsVoiceAction.autoFlashOff:
      await DatabaseHelper.instance.setAutoFlashEnabled(false);
      return AppStrings.get('auto_flash_off');
    case SettingsVoiceAction.autoScanOn:
      AppUiPrefs.setAutoScan(true);
      await DatabaseHelper.instance.setAutoScanEnabled(true);
      return AppStrings.get('auto_scan_on');
    case SettingsVoiceAction.autoScanOff:
      AppUiPrefs.setAutoScan(false);
      await DatabaseHelper.instance.setAutoScanEnabled(false);
      return AppStrings.get('auto_scan_off');
    default:
      return null;
  }
}

Future<String> _nudgeVolume(double delta) async {
  final current = await DatabaseHelper.instance.getTtsVolume();
  final next = (current + delta).clamp(0.0, 1.0);
  await DatabaseHelper.instance.setTtsVolume(next);
  await TtsService.instance.setVolume(next);
  return AppStrings.get(
    'speech_volume_set',
    params: {'rate': '${(next * 100).round()}'},
  );
}
