import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../database/database_helper.dart';
import '../theme/app_theme.dart';
import '../utils/app_strings.dart';
import '../services/tts_message_helper.dart';
import '../services/voice_command_service.dart';

/// Default Tap to Speak bar height for every screen.
/// Change this one value to resize the mic button app-wide.
const double kHoldToSpeakHeight = 130;

double holdToSpeakRecommendedHeight(BuildContext context) => kHoldToSpeakHeight;

double holdToSpeakSettingsHeight(BuildContext context) => kHoldToSpeakHeight;

/// Shared mic bar used on every voice-enabled screen.
///
/// - **Tap**: listening starts on finger-down; tap again to stop.
/// - **Hold** (>= 350ms): listening starts on finger-down; release to stop.
///
/// Listening starts on [PointerDownEvent] so an Android pointer-cancel
/// (common with scroll views / TalkBack) cannot swallow the press before
/// start. Cancel does not stop an active session.
///
/// TalkBack: first tap focuses, second tap activates (via [Semantics.onTap]).
class HoldToSpeakButton extends StatefulWidget {
  final bool isActive;
  final bool isEnabled;
  final double height;
  final double width;
  final String? label;
  final String? disabledLabel;
  final String? disabledHint;
  final String? semanticHint;
  final VoidCallback? onDisabledTap;
  final VoidCallback onLongPressCancel;
  final GestureLongPressStartCallback onLongPressStart;
  final GestureLongPressEndCallback onLongPressEnd;

  const HoldToSpeakButton({
    super.key,
    required this.isActive,
    this.isEnabled = true,
    this.height = kHoldToSpeakHeight,
    this.width = double.infinity,
    this.label,
    this.disabledLabel,
    this.disabledHint,
    this.semanticHint,
    this.onDisabledTap,
    required this.onLongPressCancel,
    required this.onLongPressStart,
    required this.onLongPressEnd,
  });

  /// Clears the static bounce-off guard. Widget tests must call this in
  /// [setUp] so one test cannot leak gesture state into the next.
  @visibleForTesting
  static void debugResetGestureGuards() {
    _HoldToSpeakButtonState.resetGestureGuards();
  }

  @override
  State<HoldToSpeakButton> createState() => _HoldToSpeakButtonState();
}

class _HoldToSpeakButtonState extends State<HoldToSpeakButton> {
  static const Duration _holdThreshold = Duration(milliseconds: 350);
  static const int _offBounceMs = 500;
  static const int _offAfterUpMs = 400;
  static const LongPressStartDetails _startDetails = LongPressStartDetails();
  static const LongPressEndDetails _endDetails = LongPressEndDetails();

  /// Survives widget rebuilds so a Listener recreate cannot toggle off.
  static int _ignoreOffUntilMs = 0;
  static int? _startPointer;

  Timer? _holdTimer;
  int? _pointer;
  bool _holdMode = false;
  bool _stopOnThisDown = false;
  int _lastActionMs = 0;
  bool _forceOff = false;
  bool _wantOn = false;

  static void resetGestureGuards() {
    _ignoreOffUntilMs = 0;
    _startPointer = null;
  }

  bool get _talkBackOn =>
      PlatformDispatcher.instance.accessibilityFeatures.accessibleNavigation;

  bool get _showListening =>
      _wantOn || (widget.isActive && !_forceOff);

  bool get _isClosing => VoiceCommandService.closingListen.value;

  String get _resolvedDisabledLabel =>
      widget.disabledLabel ?? AppStrings.get('voice_commands_off_label');

  String get _resolvedDisabledHint =>
      widget.disabledHint ?? AppStrings.get('voice_commands_off_hint');

  int get _nowMs => DateTime.now().millisecondsSinceEpoch;

  bool _shouldIgnoreOff() {
    if (_startPointer != null) return true;
    return _nowMs < _ignoreOffUntilMs;
  }

  void _markTurnedOn(int? pointer) {
    _startPointer = pointer;
    _ignoreOffUntilMs = _nowMs + _offBounceMs;
  }

  void _markStartPointerReleased() {
    _startPointer = null;
    final until = _nowMs + _offAfterUpMs;
    if (until > _ignoreOffUntilMs) _ignoreOffUntilMs = until;
  }

  void _clearOffGuard() {
    _startPointer = null;
    _ignoreOffUntilMs = 0;
  }

  void _startListening() {
    final now = _nowMs;
    if (now - _lastActionMs < 160) return;
    _lastActionMs = now;
    _forceOff = false;
    _wantOn = true;
    debugPrint('[VOICE][HoldToSpeakButton] start listening');
    HapticFeedback.lightImpact();
    widget.onLongPressStart(_startDetails);
  }

  void _stopListening() {
    _lastActionMs = 0;
    _clearOffGuard();
    _wantOn = false;
    _forceOff = true;
    if (mounted) setState(() {});
    debugPrint('[VOICE][HoldToSpeakButton] stop listening');
    widget.onLongPressEnd(_endDetails);
  }

  void _clearHoldTimer() {
    _holdTimer?.cancel();
    _holdTimer = null;
  }

  void _beginStartHoldTimer() {
    _clearHoldTimer();
    _holdTimer = Timer(_holdThreshold, () {
      if (!mounted) return;
      _holdMode = true;
    });
  }

  void _turnOnFromPointer(int? pointer, {bool holdTimer = true}) {
    _forceOff = false;
    _wantOn = true;
    _markTurnedOn(pointer);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    if (_isClosing) {
      VoiceCommandService.abortInFlightDrain();
    }
    _startListening();
    if (holdTimer) _beginStartHoldTimer();
  }

  void _onPointerDown(PointerDownEvent event) {
    debugPrint(
      '[VOICE][HoldToSpeakButton] pointer down enabled=${widget.isEnabled} '
      'active=${widget.isActive} closing=$_isClosing forceOff=$_forceOff '
      'wantOn=$_wantOn ignoreOff=${_shouldIgnoreOff()}',
    );
    if (!widget.isEnabled) {
      widget.onDisabledTap?.call();
      return;
    }

    // TalkBack owns activation via Semantics.onTap (focus then activate).
    if (_talkBackOn) return;

    // Same contact or a rebuild extra-down of that contact.
    if (_pointer != null) {
      debugPrint(
        '[VOICE][HoldToSpeakButton] ignoring extra pointer down '
        'pointer=$_pointer',
      );
      return;
    }

    if (_showListening && _shouldIgnoreOff()) {
      debugPrint(
        '[VOICE][HoldToSpeakButton] ignoring bounce-off '
        'startPointer=$_startPointer until=$_ignoreOffUntilMs',
      );
      return;
    }

    _pointer = event.pointer;
    _holdMode = false;
    _stopOnThisDown = false;
    _clearHoldTimer();

    // wantOn can stick true after a failed/aborted open while isActive is
    // false — that looked like "mic on" but a tap would only stop. Recover by
    // starting a real session instead.
    if (_wantOn && !widget.isActive && !_isClosing) {
      debugPrint(
        '[VOICE][HoldToSpeakButton] recovering stuck wantOn; restarting mic',
      );
      _forceOff = false;
      _turnOnFromPointer(event.pointer);
      return;
    }

    if (_showListening) {
      _stopOnThisDown = true;
      _stopListening();
      return;
    }

    // Already stopped: tap means start, even if the native mic is draining.
    _turnOnFromPointer(event.pointer);
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    _clearHoldTimer();
    if (_startPointer == event.pointer) {
      _markStartPointerReleased();
    }
    if (!widget.isEnabled || _talkBackOn) return;
    if (_stopOnThisDown) {
      _stopOnThisDown = false;
      _holdMode = false;
      return;
    }
    if (_holdMode) {
      _holdMode = false;
      _stopListening();
    }
    // Tap: keep listening until the next tap.
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    _clearHoldTimer();
    if (_startPointer == event.pointer) {
      _markStartPointerReleased();
    }
    debugPrint(
      '[VOICE][HoldToSpeakButton] pointer cancel ignored; session stays up',
    );
  }

  void _onTalkBackTap() {
    if (!widget.isEnabled) {
      widget.onDisabledTap?.call();
      return;
    }
    if (_showListening && _shouldIgnoreOff()) {
      debugPrint('[VOICE][HoldToSpeakButton] ignoring TalkBack bounce-off');
      return;
    }
    if ((widget.isActive && !_forceOff) || _showListening) {
      _stopListening();
    } else {
      // No start-pointer: TalkBack is tap-activated, not press-and-hold.
      _turnOnFromPointer(null, holdTimer: false);
    }
  }

  @override
  void dispose() {
    _clearHoldTimer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: DatabaseHelper.voiceCommandsEnabledNotifier,
      builder: (context, voiceOn, _) {
        if (!voiceOn) return const SizedBox.shrink();
        return _buildButton(context);
      },
    );
  }

  Widget _buildButton(BuildContext context) {
    final readyLabel = widget.label ?? AppStrings.get('tap_to_speak_hint');
    final listening = _showListening;
    final buttonLabel = widget.isEnabled
        ? (listening
              ? AppStrings.get('listening_tap_to_stop')
              : readyLabel)
        : _resolvedDisabledLabel;

    final semanticLabel = !widget.isEnabled
        ? _resolvedDisabledLabel
        : listening
            ? AppStrings.get(
                _talkBackOn
                    ? 'talkback_mic_listening'
                    : 'listening_tap_to_stop',
              )
            : AppStrings.get(
                _talkBackOn ? 'talkback_mic_ready' : 'tap_to_speak_hint',
              );

    // TalkBack already says "double tap to activate". Do not also say
    // "pindutin nang matagal" — that makes users try a hold and land on
    // a different control. Listening needs a short stop hint because
    // "activate" is unclear while the mic is open.
    final semanticHint = !widget.isEnabled
        ? _resolvedDisabledHint
        : (_talkBackOn && listening
            ? AppStrings.get('talkback_mic_stop_hint')
            : null);

    return Semantics(
      button: true,
      enabled: widget.isEnabled,
      label: talkBackText(semanticLabel, hint: semanticHint),
      onTap: _talkBackOn ? _onTalkBackTap : null,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: AppColors.micDecoration(enabled: widget.isEnabled),
        child: ClipRRect(
          borderRadius: AppColors.micBorderRadius,
          child: SizedBox(
            width: widget.width,
            height: widget.height,
            child: Listener(
              key: const ValueKey<String>('mic-ptt-listener'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onPointerDown,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
              child: Container(
                alignment: Alignment.center,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                color: Colors.transparent,
                // Scrollable rather than scale-to-fit, so raising the system font
                // size actually enlarges this label (WCAG 1.4.4). IgnorePointer
                // keeps the scroll view from firing a second pointer-down.
                child: IgnorePointer(
                  child: SingleChildScrollView(
                    child: Text(
                      buttonLabel,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
