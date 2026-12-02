import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../database/database_helper.dart';
import '../screens/accessibility_screen.dart';
import '../screens/camera_screen.dart';
import '../screens/rename_categories_screen.dart';
import '../screens/report_screen.dart';
import '../screens/savings_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/transactions_screen.dart';
import '../screens/wallet_chat_screen.dart';
import '../utils/app_strings.dart';
import 'accessible_announce.dart';
import 'nav_cloud_intent.dart';
import 'global_settings_voice.dart';
import 'settings_intent_service.dart';
import 'settings_voice_parser.dart';
import 'tts_message_helper.dart';
import 'tts_service.dart';
import 'voice_command_service.dart';
import 'voice_guide_service.dart';
import 'voice_interaction_helper.dart';
import 'voice_screen_guide.dart';

/// Central navigation dispatcher. Returns true when [utterance] was handled
/// as a global command so local NLU must not run.
///
/// Navigation is applied only for [isFinalResult] to ignore partial STT.
Future<bool> handleGlobalVoiceCommand(
  BuildContext context,
  String utterance, {
  bool isFinalResult = false,
  bool allowCloud = true,
}) async {
  if (!isFinalResult) return false;
  if (VoiceCommandService.isNavigating) return false;
  if (!context.mounted) return false;

  final pending = VoiceCommandService.resolveDestructiveConfirm(utterance);
  if (pending != null) {
    if (pending == 'waiting') {
      await speakAccessible(
        AppStrings.get('say_yes_no_confirm'),
        interrupt: true,
      );
      return true;
    }
    if (pending == 'cancelled') {
      await speakAccessible(
        AppStrings.get('action_cancelled'),
        interrupt: true,
      );
      return true;
    }
    if (pending.startsWith('confirmed:')) {
      final action = pending.substring('confirmed:'.length);
      if (action == 'exit') {
        return handleGlobalNavDestination(
          context,
          'exit',
          utterance: utterance,
          alreadyConfirmed: true,
        );
      }
    }
  }

  final languageCode = SettingsVoiceParser.parseLanguageCode(utterance);
  if (languageCode != null) {
    await TtsService.instance.setAppLanguage(languageCode);
    final reply = languageCode == 'en'
        ? AppStrings.get('language_set_english')
        : AppStrings.get('language_set_tagalog');
    await _speakOpening(reply);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'GLOBAL_NAV',
      action: languageCode == 'en' ? 'language_english' : 'language_tagalog',
      response: reply,
    );
    return true;
  }

  // Speed/volume/dark/easy-nav/auto-flash/scan work from any screen.
  if (await applyGlobalSettingsVoice(
    context,
    utterance,
    isFinalResult: isFinalResult,
  )) {
    return true;
  }

  if (_tryScrollCommand(context, utterance)) {
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'GLOBAL_NAV',
      action: 'scroll',
      response: 'scrolled',
    );
    return true;
  }

  if (VoiceScreenGuide.isOrientationAsk(utterance)) {
    final screen = voiceGuideScreenName(context);
    final reply = VoiceScreenGuide.help(screen);
    await speakAccessible(reply, context: context, interrupt: true);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'LOCAL_REGEX',
      action: 'screen_guide',
      response: reply,
    );
    return true;
  }

  if (VoiceCommandParser.isHelpCommand(utterance) &&
      VoiceCommandParser.parseGlobalNavIntent(utterance) == null) {
    final screen = voiceGuideScreenName(context);
    final reply = VoiceScreenGuide.help(screen);
    await speakAccessible(reply, context: context, interrupt: true);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'LOCAL_REGEX',
      action: 'screen_guide',
      response: reply,
    );
    return true;
  }

  if (VoiceScreenGuide.isImpossibleAsk(utterance) &&
      VoiceCommandParser.parseGlobalNavIntent(utterance) == null) {
    final screen = voiceGuideScreenName(context);
    final reply = VoiceScreenGuide.cantDoHere(screen);
    await speakAccessible(reply, context: context, interrupt: true);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'LOCAL_REGEX',
      action: 'cant_do',
      response: reply,
    );
    return true;
  }

  if (VoiceCommandParser.isHowToUseAppCommand(utterance)) {
    final screen = voiceGuideScreenName(context);
    final reply = VoiceScreenGuide.help(screen);
    await speakAccessible(reply, context: context, interrupt: true);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'GLOBAL_NAV',
      action: 'how_to_guide',
      response: reply,
    );
    return true;
  }

  final dest = VoiceCommandParser.parseGlobalNavIntent(utterance);
  if (dest != null) {
    return handleGlobalNavDestination(
      context,
      dest,
      utterance: utterance,
      followup: voiceFollowupFor(dest, utterance),
    );
  }

  if (!allowCloud) return false;
  return handleCloudNavFallback(context, utterance);
}

bool _looksLikeNavigationRequest(String utterance) {
  return VoiceCommandParser.parseGlobalNavIntent(utterance) != null ||
      VoiceCommandParser.parseStrictGlobalNavIntent(utterance) != null;
}

/// Groq maps Taglish the local regex missed. Regex stays first and instant.
///
/// Voice-primary users get [VoiceGuideService] (short replies + allowed
/// actions). TalkBack users keep dest-only navigation so extra TTS does not
/// fight the screen reader.
Future<bool> handleCloudNavFallback(
  BuildContext context,
  String utterance,
) async {
  if (!context.mounted) return false;
  if (VoiceGuideService.isEligible) {
    final guided = await _handleVoiceGuide(context, utterance);
    if (guided) return true;
    if (!context.mounted) return false;
  }
  final screen = voiceGuideScreenName(context);
  if (screen == 'report' ||
      screen == 'rename_categories' ||
      screen == 'camera') {
    return false;
  }
  return _handleDestOnlyCloudNav(context, utterance);
}

Future<bool> _handleVoiceGuide(
  BuildContext context,
  String utterance,
) async {
  if (VoiceScreenGuide.isOrientationAsk(utterance) ||
      (VoiceCommandParser.isHelpCommand(utterance) &&
          VoiceCommandParser.parseGlobalNavIntent(utterance) == null)) {
    final reply = VoiceScreenGuide.help(voiceGuideScreenName(context));
    await speakAccessible(reply, context: context, interrupt: true);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'LOCAL_REGEX',
      action: 'screen_guide',
      response: reply,
    );
    return true;
  }

  if (VoiceScreenGuide.isImpossibleAsk(utterance) &&
      VoiceCommandParser.parseGlobalNavIntent(utterance) == null) {
    final reply = VoiceScreenGuide.cantDoHere(voiceGuideScreenName(context));
    await speakAccessible(reply, context: context, interrupt: true);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'LOCAL_REGEX',
      action: 'cant_do',
      response: reply,
    );
    return true;
  }

  if (VoiceGuideService.isSpeechStatusAsk(utterance)) {
    final reply = await _speakSpeechRateStatus(context);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'GROQ_GUIDE',
      action: 'speech_status',
      response: reply,
    );
    return true;
  }

  final screenAtStart =
      context.mounted ? voiceGuideScreenName(context) : '';
  final hit = await VoiceGuideService.resolve(
    utterance,
    screen: screenAtStart,
  );
  if (!context.mounted) return false;
  if (hit == null) return false;
  final screenNow = voiceGuideScreenName(context);
  if (screenNow != screenAtStart) {
    VoiceGuideService.cancelInFlight();
    return false;
  }

  var followup = hit.followup;
  var dest = hit.dest;
  if (hit.kind == 'explain' || hit.kind == 'suggest') {
    dest = 'none';
  }
  if (dest != 'none' &&
      dest != 'back' &&
      dest != 'exit' &&
      dest != 'home' &&
      !_looksLikeNavigationRequest(utterance) &&
      (screenNow == 'report' ||
          screenNow == 'rename_categories' ||
          screenNow == 'camera')) {
    dest = 'none';
  }
  if (screenNow == 'report' &&
      !_looksLikeNavigationRequest(utterance) &&
      !RegExp(
        r'\b(ano|anong|paano|ilan|what|how|where|bakit|why|help|tulong)\b',
      ).hasMatch(VoiceCommandParser.normalize(utterance))) {
    return false;
  }
  // Absolute speech/volume/language/easy-nav run in place — do not bounce
  // the user into Accessibility just to talk about the change.
  if (followup == 'speech_status' ||
      followup == 'speech_faster' ||
      followup == 'speech_slower' ||
      followup == 'set_volume' ||
      followup == 'set_speech_rate' ||
      followup == 'language_tagalog' ||
      followup == 'language_english' ||
      followup == 'quick_nav_on' ||
      followup == 'quick_nav_off' ||
      followup == 'read_page' ||
      followup == 'read_screen') {
    dest = 'none';
  }

  var navUtterance = utterance;
  if (followup == 'report_counterfeit') {
    navUtterance = '$utterance pekeng pera';
  } else if (followup == 'report_app') {
    navUtterance = '$utterance problema sa app';
  }

  var say = hit.say.trim();
  if (hit.kind == 'suggest') {
    dest = 'none';
    // Prefer executing a real toggle over a lecture (easy nav, dark mode…).
    if (await applyGlobalSettingsVoice(
      context,
      utterance,
      isFinalResult: true,
    )) {
      return true;
    }
    // Gibberish / mishear → ask to try again, do not invent a home tour.
    if (!VoiceScreenGuide.isImpossibleAsk(utterance) &&
        !VoiceScreenGuide.isOrientationAsk(utterance) &&
        VoiceCommandParser.parseGlobalNavIntent(utterance) == null) {
      final retry = AppStrings.get('command_not_recognized');
      await speakAccessible(retry, context: context, interrupt: true);
      VoiceCommandLog.summary(
        input: utterance,
        routeType: 'GROQ_GUIDE',
        action: 'retry',
        response: retry,
      );
      return true;
    }
    say = VoiceScreenGuide.isImpossibleAsk(utterance)
        ? VoiceScreenGuide.cantDoHere(screenNow)
        : VoiceScreenGuide.help(screenNow);
    final hint = AppStrings.get('command_try_hello');
    if (!say.toLowerCase().contains('help')) {
      say = '$say $hint';
    }
  } else if (hit.kind == 'explain') {
    dest = 'none';
    if (await applyGlobalSettingsVoice(
      context,
      utterance,
      isFinalResult: true,
    )) {
      return true;
    }
  } else if (say.isNotEmpty && VoiceGuideService.isRepeatedSay(say)) {
    say = VoiceScreenGuide.help(screenNow);
    dest = 'none';
    followup = null;
  }

  final executed = await _executeGuideFollowup(
    context,
    followup,
    value: hit.value,
    utterance: utterance,
  );
  if (executed != null) {
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'GROQ_GUIDE',
      action: followup ?? 'followup',
      response: executed,
    );
    return true;
  }

  // read_page / read_screen: let the current screen run the local handler.
  if (followup == 'read_page' || followup == 'read_screen') {
    return false;
  }

  if (say.isNotEmpty) {
    if (!context.mounted) return false;
    if (voiceGuideScreenName(context) != screenAtStart) {
      return false;
    }
    await speakAccessible(
      say,
      context: context,
      interrupt: true,
      paced: false,
    );
    if (!context.mounted) return false;
    if (voiceGuideScreenName(context) != screenAtStart) {
      return true;
    }
  }

  if (dest == 'none') {
    // Groq returned no action — let the local screen handle the utterance.
    if (say.isEmpty && followup == null) return false;
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'GROQ_GUIDE',
      action: hit.kind,
      response: say,
    );
    // Empty say + followup we could not run → fall through to local.
    if (say.isEmpty) return false;
    return true;
  }

  if (_alreadyOnDestination(context, dest) && followup != 'read_balance') {
    // Already here — still try local for in-screen followups.
    if (followup == 'read_page' || followup == 'read_screen') {
      return false;
    }
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'GROQ_GUIDE',
      action: 'already_on_$dest',
      response: say,
    );
    return say.isNotEmpty;
  }

  return handleGlobalNavDestination(
    context,
    dest,
    utterance: navUtterance,
    fromGroq: true,
    followup: followup == 'read_balance' ? followup : null,
    suppressOpening: say.isNotEmpty,
  );
}

Future<bool> _handleDestOnlyCloudNav(
  BuildContext context,
  String utterance,
) async {
  final cloud = await NavCloudIntent.resolve(utterance);
  if (!context.mounted) return false;
  if (cloud == null) return false;
  if (cloud.dest == 'help') {
    final reply = AppStrings.get('home_help_tts');
    await speakAccessible(reply, context: context, interrupt: true);
    VoiceCommandLog.summary(
      input: utterance,
      routeType: 'GROQ_NAV',
      action: 'help',
      response: reply,
    );
    return true;
  }
  return handleGlobalNavDestination(
    context,
    cloud.dest,
    utterance: utterance,
    fromGroq: true,
    followup: cloud.followup ?? voiceFollowupFor(cloud.dest, utterance),
  );
}

Future<bool> handleGlobalNluIntent(
  BuildContext context,
  String intent,
) async {
  final dest = switch (intent) {
    'NAV_CAMERA' || 'CAPTURE_SCAN' => 'camera',
    'NAV_SAVINGS' => 'savings',
    'NAV_SETTINGS' => 'settings',
    'NAV_HOME' => 'home',
    'EXIT_APP' => 'exit',
    'OPEN_REPORT' => 'report',
    'OPEN_HISTORY' => 'history',
    _ => null,
  };
  if (dest == null) return false;
  return handleGlobalNavDestination(context, dest);
}

Future<bool> handleGlobalNavDestination(
  BuildContext context,
  String dest, {
  String? utterance,
  bool alreadyConfirmed = false,
  bool fromGroq = false,
  String? followup,
  bool suppressOpening = false,
}) async {
  if (!context.mounted) return false;
  if (VoiceCommandService.isNavigating) return false;
  var destination = resolveGlobalNavDestination(
    dest,
    isDirectHomeChild: isDirectHomeChildScreen(context),
  );
  if ((followup == 'speech_faster' || followup == 'speech_slower') &&
      (destination == 'settings' || destination == 'none')) {
    destination = 'accessibility';
  }
  final routeType = fromGroq ? 'GROQ_NAV' : 'GLOBAL_NAV';
  final resolvedFollowup =
      followup ?? voiceFollowupFor(destination, utterance ?? dest);
  if (resolvedFollowup == 'speech_faster' ||
      resolvedFollowup == 'speech_slower') {
    await _applySpeechNudge(resolvedFollowup);
  }
  if (_alreadyOnDestination(context, destination)) {
    if (destination == 'savings' && resolvedFollowup == 'read_balance') {
      SavingsScreen.requestFollowup('read_balance');
      VoiceCommandLog.summary(
        input: (utterance ?? dest).trim(),
        routeType: routeType,
        action: 'savings_read_balance',
        response: 'read_balance',
      );
      return true;
    }
    // Already on Report but asking for app feedback / fake money — let the
    // Report screen switch modes instead of saying "already on Report".
    if (destination == 'report' &&
        utterance != null &&
        utterance.trim().isNotEmpty) {
      final wantsFake =
          VoiceCommandParser.isFakeMoneyReportIntent(utterance);
      final wantsFeedback =
          VoiceCommandParser.reportScreenCategoryForUtterance(utterance) !=
              null &&
          !wantsFake;
      if (wantsFake || wantsFeedback || resolvedFollowup == 'report_app') {
        return false;
      }
    }
    if (suppressOpening ||
        resolvedFollowup == 'speech_faster' ||
        resolvedFollowup == 'speech_slower') {
      VoiceCommandLog.summary(
        input: (utterance ?? dest).trim(),
        routeType: routeType,
        action: 'already_on_$destination',
        response: resolvedFollowup ?? destination,
      );
      return true;
    }
    final screen = _spokenDestinationName(destination);
    final reply = AppStrings.get('already_on_screen', params: {'screen': screen});
    await speakAccessible(
      reply,
      context: context,
      interrupt: true,
      paced: false,
    );
    VoiceCommandLog.summary(
      input: (utterance ?? dest).trim(),
      routeType: routeType,
      action: 'already_on_$destination',
      response: reply,
    );
    return true;
  }
  if (!VoiceCommandService.beginGlobalNavigation()) return false;

  final navigator = Navigator.of(context);
  final input = (utterance ?? dest).trim();
  String opening(String reply) => suppressOpening ? '' : reply;

  switch (destination) {
    case 'exit':
      if (!alreadyConfirmed) {
        VoiceCommandService.releaseGlobalNavigationLock();
        VoiceCommandService.requestDestructiveConfirm('exit');
        final heard = utterance == null || utterance.trim().isEmpty
            ? 'exit'
            : VoiceCommandParser.normalize(utterance);
        final reply = AppStrings.get(
          'confirm_exit_app',
          params: {'heard': heard},
        );
        await _speakOpening(reply);
        VoiceCommandLog.summary(
          input: input,
          routeType: routeType,
          action: 'exit_confirm',
          response: reply,
        );
        return true;
      }
      final reply = AppStrings.get('exiting_app');
      await _speakOpening(reply);
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'exit',
        response: reply,
      );
      await SystemNavigator.pop();
      return true;
    case 'home':
      final reply = AppStrings.get('going_back_to', params: {'parent': AppStrings.get('dest_home')});
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'home',
        response: reply,
      );
      if (!context.mounted) return true;
      await _navigateThenAnnounce(
        beforeNavigate: TtsOpeningGuard.markSkipNextHomeWelcome,
        message: opening(reply),
        navigate: () async {
          navigator.popUntil((route) => route.isFirst);
        },
      );
      return true;
    case 'back':
      // Global back has no known destination, so it names the generic one
      // rather than falling back to a bare "Bumalik".
      final reply = AppStrings.get(
        'going_back_to',
        params: {'parent': AppStrings.get('dest_previous')},
      );
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'back',
        response: reply,
      );
      if (!context.mounted) return true;
      await _navigateThenAnnounce(
        message: opening(reply),
        navigate: () async {
          if (navigator.canPop()) {
            navigator.pop();
          } else {
            navigator.popUntil((route) => route.isFirst);
          }
        },
      );
      return true;
    case 'camera':
      final reply = VoiceScreenGuide.replyForDest('camera');
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'camera',
        response: reply,
      );
      if (!context.mounted) return true;
      // Camera speaks "Recognize currency." on entry.
      await _navigateThenAnnounce(
        message: '',
        navigate: () => navigator.push(
          MaterialPageRoute(builder: (_) => const SonarSightCameraScreen()),
        ),
      );
      return true;
    case 'savings':
      final reply = VoiceScreenGuide.replyForDest('savings');
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: resolvedFollowup == 'read_balance'
            ? 'savings_read_balance'
            : 'savings',
        response: reply,
      );
      if (!context.mounted) return true;
      // Savings speaks "Wallet." then balance on entry.
      await _navigateThenAnnounce(
        message: '',
        navigate: () => navigator.push(
          MaterialPageRoute(
            builder: (_) => SavingsScreen(
              pendingFollowup: resolvedFollowup,
              initialUtterance: utterance,
            ),
          ),
        ),
      );
      return true;
    case 'wallet_check':
      final reply = VoiceScreenGuide.replyForDest('wallet_check');
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'wallet_check',
        response: reply,
      );
      if (!context.mounted) return true;
      // Wallet Check / Savings speak their own open cues.
      await _navigateThenAnnounce(
        message: '',
        navigate: () async {
          if (_isOnScreenType<WalletChatScreen>(context)) return;
          if (_isOnScreenType<SavingsScreen>(context)) {
            await navigator.push(
              MaterialPageRoute(builder: (_) => const WalletChatScreen()),
            );
            return;
          }
          await navigator.push(
            MaterialPageRoute(
              builder: (_) => const SavingsScreen(
                pendingFollowup: 'open_wallet_chat',
              ),
            ),
          );
        },
      );
      return true;
    case 'history':
      final reply = VoiceScreenGuide.replyForDest('history');
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'history',
        response: reply,
      );
      if (!context.mounted) return true;
      await _navigateThenAnnounce(
        message: '',
        navigate: () => navigator.push(
          MaterialPageRoute(builder: (_) => const TransactionsScreen()),
        ),
      );
      return true;
    case 'settings':
      final reply = VoiceScreenGuide.replyForDest('settings');
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'settings',
        response: reply,
      );
      if (!context.mounted) return true;
      await _navigateThenAnnounce(
        message: '',
        navigate: () => navigator.push(
          MaterialPageRoute(builder: (_) => const SettingsScreen()),
        ),
      );
      return true;
    case 'accessibility':
      final reply = VoiceScreenGuide.replyForDest('accessibility');
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'accessibility',
        response: reply,
      );
      if (!context.mounted) return true;
      await _navigateThenAnnounce(
        message: '',
        navigate: () => navigator.push(
          MaterialPageRoute(builder: (_) => const AccessibilityScreen()),
        ),
      );
      return true;
    case 'report':
      final fakeMoney = utterance != null &&
          VoiceCommandParser.isFakeMoneyReportIntent(utterance);
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: fakeMoney ? 'counterfeit' : 'report',
        response: fakeMoney
            ? AppStrings.get('report_opening_fake_money')
            : AppStrings.get('opening_screen', params: {
                'screen': AppStrings.get('report_title'),
              }),
      );
      if (!context.mounted) return true;
      await _navigateThenAnnounce(
        message: '',
        navigate: () => ReportScreen.openFromVoice(
          context,
          sourceScreen: 'Voice',
          utterance: utterance,
          announceOnOpen: !suppressOpening,
        ),
      );
      return true;
    case 'rename_categories':
      final reply = VoiceScreenGuide.replyForDest('rename_categories');
      VoiceCommandLog.summary(
        input: input,
        routeType: routeType,
        action: 'rename_categories',
        response: reply,
      );
      if (!context.mounted) return true;
      await _navigateThenAnnounce(
        message: '',
        navigate: () => navigator.push(
          MaterialPageRoute(
            builder: (_) => const RenameCategoriesScreen(parentIsHome: true),
          ),
        ),
      );
      return true;
    default:
      VoiceCommandService.releaseGlobalNavigationLock();
      return false;
  }
}

/// "Bumalik" from Camera / Ipon / Settings is a return to Home Menu, not a
/// generic previous-screen hop. Nested screens (history, accessibility, …)
/// keep dest=`back`.
String resolveGlobalNavDestination(
  String dest, {
  required bool isDirectHomeChild,
}) {
  if (dest == 'back' && isDirectHomeChild) return 'home';
  return dest;
}

bool isDirectHomeChildScreen(BuildContext context) {
  return _isOnScreenType<SonarSightCameraScreen>(context) ||
      (_isOnScreenType<SavingsScreen>(context) &&
          !_isOnScreenType<TransactionsScreen>(context) &&
          !_isOnScreenType<WalletChatScreen>(context)) ||
      (_isOnScreenType<SettingsScreen>(context) &&
          !_isOnScreenType<AccessibilityScreen>(context) &&
          !_isOnScreenType<RenameCategoriesScreen>(context));
}

bool _isOnScreenType<T extends Widget>(BuildContext context) {
  // findAncestor* skips the current widget — check context.widget first so
  // "scan" while already on Camera does not push another Camera route.
  if (context.widget is T) return true;
  return context.findAncestorWidgetOfExactType<T>() != null;
}

String voiceGuideScreenName(BuildContext context) {
  if (_isOnScreenType<SonarSightCameraScreen>(context)) return 'camera';
  if (_isOnScreenType<WalletChatScreen>(context)) return 'wallet_check';
  if (_isOnScreenType<TransactionsScreen>(context)) return 'history';
  if (_isOnScreenType<SavingsScreen>(context)) return 'savings';
  if (_isOnScreenType<RenameCategoriesScreen>(context)) {
    return 'rename_categories';
  }
  if (_isOnScreenType<AccessibilityScreen>(context)) return 'accessibility';
  if (_isOnScreenType<SettingsScreen>(context)) return 'settings';
  if (_isOnScreenType<ReportScreen>(context)) return 'report';
  return 'home';
}

Future<String> _speakSpeechRateStatus(BuildContext context) async {
  final reply = await _speechRateStatusReply();
  if (context.mounted) {
    await speakAccessible(
      reply,
      context: context,
      interrupt: true,
      paced: false,
    );
  }
  return reply;
}

Future<String> _speechRateStatusReply() async {
  final rate = await DatabaseHelper.instance.getTtsRate();
  return AppStrings.get(
    'speech_rate_set',
    params: {'rate': (rate * 100).round().toString()},
  );
}

Future<String> _speechRateChangedReply() async {
  final status = await _speechRateStatusReply();
  return '$status ${AppStrings.get('speech_rate_sample')}';
}

Future<void> _applySpeechNudge(String? followup) async {
  if (followup != 'speech_faster' && followup != 'speech_slower') return;
  final delta = followup == 'speech_faster'
      ? TtsService.speechRateNudge
      : -TtsService.speechRateNudge;
  await TtsService.instance.nudgeSpeechRate(delta);
}

bool _tryScrollCommand(BuildContext context, String utterance) {
  final text = VoiceCommandParser.normalize(utterance);
  final down = RegExp(
    r'\b(scroll\s+down|page\s+down|ibaba|pababa|scroll\s+ibaba)\b',
  ).hasMatch(text);
  final up = RegExp(
    r'\b(scroll\s+up|page\s+up|itaas|pataas|scroll\s+itaas|back\s+to\s+top)\b',
  ).hasMatch(text);
  if (!down && !up) return false;
  final controller = PrimaryScrollController.maybeOf(context);
  if (controller == null || !controller.hasClients) return false;
  final position = controller.position;
  final delta = position.viewportDimension * 0.75;
  final target = up
      ? (position.pixels - delta).clamp(0.0, position.maxScrollExtent)
      : (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
  unawaited(
    controller.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    ),
  );
  return true;
}

/// Runs executable Groq followups in place. Returns the spoken reply, or null
/// when the followup should fall through to the local screen (or is unknown).
Future<String?> _executeGuideFollowup(
  BuildContext context,
  String? followup, {
  String? value,
  required String utterance,
}) async {
  if (followup == null || followup.isEmpty) return null;

  if (followup == 'speech_status') {
    return _speakSpeechRateStatus(context);
  }

  if (followup == 'speech_faster' || followup == 'speech_slower') {
    await _applySpeechNudge(followup);
    final reply = await _speechRateChangedReply();
    if (context.mounted) {
      await speakAccessible(
        reply,
        context: context,
        interrupt: true,
        paced: false,
      );
    }
    return reply;
  }

  if (followup == 'set_speech_rate') {
    final fromValue = int.tryParse((value ?? '').replaceAll(RegExp(r'[^0-9]'), ''));
    final intent = SettingsVoiceParser.parse(
      fromValue != null
          ? 'set speech speed to $fromValue'
          : utterance,
      surface: SettingsVoiceSurface.accessibility,
    );
    if (intent.action == SettingsVoiceAction.speechRate &&
        await applyGlobalSettingsVoice(
          context,
          fromValue != null
              ? 'set speech speed to $fromValue'
              : utterance,
          isFinalResult: true,
        )) {
      return intent.value ?? 'speech_rate';
    }
    return null;
  }

  if (followup == 'set_volume') {
    final fromValue = int.tryParse((value ?? '').replaceAll(RegExp(r'[^0-9]'), ''));
    final cooked = fromValue != null
        ? 'set volume to $fromValue'
        : (RegExp(r'\b(zero|mute|silent)\b', caseSensitive: false)
                .hasMatch(utterance)
            ? 'set volume to zero'
            : utterance);
    if (await applyGlobalSettingsVoice(
      context,
      cooked,
      isFinalResult: true,
    )) {
      return cooked;
    }
    return null;
  }

  if (followup == 'language_tagalog' || followup == 'language_english') {
    final code = followup == 'language_tagalog' ? 'tl' : 'en';
    await TtsService.instance.setAppLanguage(code);
    final reply = code == 'en'
        ? AppStrings.get('language_set_english')
        : AppStrings.get('language_set_tagalog');
    if (context.mounted) {
      await speakAccessible(reply, context: context, interrupt: true);
    }
    return reply;
  }

  if (followup == 'quick_nav_on' || followup == 'quick_nav_off') {
    final cooked =
        followup == 'quick_nav_on' ? 'easy navigation on' : 'easy navigation off';
    if (await applyGlobalSettingsVoice(
      context,
      cooked,
      isFinalResult: true,
    )) {
      return cooked;
    }
    return null;
  }

  // Local screen must run these (history read page, describe screen).
  if (followup == 'read_page' || followup == 'read_screen') {
    return null;
  }

  return null;
}

String? voiceFollowupFor(String dest, String utterance) {
  if (dest == 'savings' &&
      VoiceCommandParser.isCurrentBalanceAsk(utterance)) {
    return 'read_balance';
  }
  return null;
}

String _spokenDestinationName(String dest) {
  return switch (dest) {
    'camera' => AppStrings.get('dest_camera'),
    'savings' => AppStrings.get('dest_savings'),
    'wallet_check' => AppStrings.get('dest_wallet_check'),
    'history' => AppStrings.get('dest_history'),
    'settings' => AppStrings.get('dest_settings'),
    'accessibility' => AppStrings.get('dest_accessibility'),
    'report' => AppStrings.get('dest_report'),
    'rename_categories' => AppStrings.get('dest_rename'),
    'home' => AppStrings.get('dest_home'),
    _ => dest,
  };
}

bool _alreadyOnDestination(BuildContext context, String dest) {
  switch (dest) {
    case 'camera':
      return _isOnScreenType<SonarSightCameraScreen>(context);
    case 'savings':
      return _isOnScreenType<SavingsScreen>(context) &&
          !_isOnScreenType<TransactionsScreen>(context) &&
          !_isOnScreenType<WalletChatScreen>(context);
    case 'wallet_check':
      return _isOnScreenType<WalletChatScreen>(context);
    case 'history':
      return _isOnScreenType<TransactionsScreen>(context);
    case 'settings':
      return _isOnScreenType<SettingsScreen>(context);
    case 'accessibility':
      return _isOnScreenType<AccessibilityScreen>(context);
    case 'report':
      return _isOnScreenType<ReportScreen>(context);
    case 'rename_categories':
      return _isOnScreenType<RenameCategoriesScreen>(context);
    case 'home':
    case 'back':
      return false;
    default:
      return false;
  }
}

Future<void> _speakOpening(String message) async {
  try {
    TtsOpeningGuard.markNavigationSpoken();
    TtsOpeningGuard.protectSpeech();
    // Fire-and-forget so callers can navigate first, then confirm.
    speakActionConfirmation(message);
  } catch (_) {}
}

Future<void> _navigateThenAnnounce({
  required FutureOr<void> Function() navigate,
  required String message,
  VoidCallback? beforeNavigate,
}) async {
  TtsOpeningGuard.clearSpeechProtection();
  VoiceGuideService.cancelInFlight();
  SettingsIntentService.cancelInFlight();
  NavCloudIntent.cancelInFlight();
  await cancelAccessibleSpeech();
  beforeNavigate?.call();
  final shouldSpeak = message.trim().isNotEmpty;
  // Do not mark shouldSkipScreenEntry here. Destination screens own the short
  // open cue ("Wallet.", "Recognize currency.") so taps/voice never go silent
  // when a fire-and-forget navigator cue dies mid-push.
  if (shouldSpeak) {
    TtsOpeningGuard.markNavigationSpoken();
    TtsOpeningGuard.protectSpeech();
  }
  final nav = navigate();
  if (shouldSpeak) {
    unawaited(
      speakAccessible(
        message,
        interrupt: false,
        paced: false,
      ),
    );
  }
  // Push returns a Future that completes when the route pops. Awaiting that
  // keeps the previous screen's mic session in-flight, so taps on the new
  // screen never open SpeechRecognizer.
  if (nav is Future) {
    unawaited(() async {
      try {
        await nav;
      } catch (_) {}
    }());
  }
}
