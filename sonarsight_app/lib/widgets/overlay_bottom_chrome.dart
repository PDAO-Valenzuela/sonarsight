import 'dart:async';

import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../services/accessible_announce.dart';
import '../services/global_voice_router.dart';
import '../services/tts_service.dart';
import '../services/voice_command_service.dart';
import '../services/voice_interaction_helper.dart';
import '../utils/app_strings.dart';
import 'app_chrome.dart';
import 'hold_to_speak_button.dart';

/// Bottom chrome for filter/picker routes: respects shortcut-bar setting
/// and keeps Hold to Speak when voice commands are on.
class OverlayBottomChrome extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback onHome;
  final VoidCallback onBackToTop;

  const OverlayBottomChrome({
    super.key,
    required this.onBack,
    required this.onHome,
    required this.onBackToTop,
  });

  @override
  State<OverlayBottomChrome> createState() => _OverlayBottomChromeState();
}

class _OverlayBottomChromeState extends State<OverlayBottomChrome> {
  final VoiceCommandService _voice = VoiceCommandService();
  bool _voiceReady = false;
  bool _pushToTalkActive = false;
  bool _heardSpeech = false;

  @override
  void initState() {
    super.initState();
    unawaited(_prepareVoice());
  }

  @override
  void dispose() {
    unawaited(_voice.stop());
    super.dispose();
  }

  Future<void> _prepareVoice() async {
    final on = await DatabaseHelper.instance.getVoiceCommandsEnabled();
    if (!on || !mounted) return;
    final ok = await _voice.initialize(
      onPermissionExplain: (_) async {
        await speakAccessible(
          AppStrings.get('mic_required_msg'),
          interrupt: true,
        );
      },
    );
    if (mounted) setState(() => _voiceReady = ok);
  }

  Future<void> _startPushToTalk() async {
    _heardSpeech = false;
    final started = await VoiceInteractionHelper.runPushToTalkSession(
      voiceCommandsEnabled: DatabaseHelper.voiceCommandsEnabledNotifier.value,
      isPushToTalkActive: () => _pushToTalkActive,
      setPushToTalkActive: (active) {
        if (mounted) setState(() => _pushToTalkActive = active);
      },
      voice: _voice,
      stopTts: TtsService.instance.stop,
      ensureVoiceReady: () async {
        if (_voiceReady) return true;
        final ok = await _voice.initialize();
        if (mounted) setState(() => _voiceReady = ok);
        return ok;
      },
      listenOnce: _listen,
      isMounted: () => mounted,
    );
    if (!mounted) return;
    await _stopPushToTalk();
    if (!started) {
      await speakAccessible(
        AppStrings.get('mic_start_failed'),
        interrupt: true,
      );
    }
  }

  Future<void> _stopPushToTalk() async {
    final wasActive = _pushToTalkActive;
    await VoiceInteractionHelper.endPushToTalkSession(
      wasActive: wasActive,
      setPushToTalkActive: (active) {
        if (mounted) setState(() => _pushToTalkActive = active);
      },
      stopVoice: _voice.stop,
      voice: _voice,
      heardSpeechThisPress: _heardSpeech,
      speakNoSpeech: () => speakAccessible(
        AppStrings.get('no_speech_detected'),
        interrupt: true,
      ),
      onResetHeardSpeech: () => _heardSpeech = false,
    );
  }

  Future<bool> _listen() async {
    return _voice.listenOnce(
      listenFor: VoiceInteractionHelper.tapListenFor,
      pauseFor: const Duration(seconds: 5),
      onResult: (result) async {
        final heard = VoiceCommandParser.normalize(result.recognizedWords);
        if (heard.isNotEmpty) _heardSpeech = true;
        if (heard.isEmpty || _pushToTalkActive || !mounted) return;
        final handled = await handleGlobalVoiceCommand(
          context,
          heard,
          isFinalResult: true,
        );
        if (handled || !mounted) return;
        if (RegExp(
          r'^(back|go back|bumalik|close|cancel|kansela|sarado)(\s+na)?(\s+po)?$',
        ).hasMatch(heard)) {
          widget.onBack();
          return;
        }
        await speakAccessible(
          AppStrings.get('command_not_recognized'),
          interrupt: true,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppBottomChrome(
      onBack: widget.onBack,
      onHome: widget.onHome,
      onBackToTop: widget.onBackToTop,
      mic: HoldToSpeakButton(
        isActive: _pushToTalkActive,
        isEnabled: true,
        width: double.infinity,
        onLongPressStart: (_) => unawaited(_startPushToTalk()),
        onLongPressEnd: (_) => unawaited(_stopPushToTalk()),
        onLongPressCancel: () => unawaited(_stopPushToTalk()),
      ),
    );
  }
}
