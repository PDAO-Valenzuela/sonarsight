import 'dart:async';
import 'package:flutter/widgets.dart';

class GlobalOneFingerHoldDetector extends StatefulWidget {
  final Widget child;
  final VoidCallback onHoldStart;
  final VoidCallback onHoldEnd;
  final Duration holdDuration;
  final bool enabled;

  const GlobalOneFingerHoldDetector({
    super.key,
    required this.child,
    required this.onHoldStart,
    required this.onHoldEnd,
    this.holdDuration = const Duration(milliseconds: 600),
    this.enabled = true,
  });

  @override
  State<GlobalOneFingerHoldDetector> createState() => _GlobalOneFingerHoldDetectorState();
}

class _GlobalOneFingerHoldDetectorState extends State<GlobalOneFingerHoldDetector> {
  Timer? _holdTimer;
  bool _isHolding = false;
  int _activePointers = 0;

  void _onPointerDown(PointerDownEvent event) {
    _activePointers++;
    if (_activePointers == 1) {
      _startHoldTimer();
    } else {
      _cancelHold();
    }
  }

  void _onPointerUp(PointerEvent event) {
    _activePointers--;
    if (_activePointers < 0) _activePointers = 0;
    if (_activePointers == 0) {
      _endHold();
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _activePointers--;
    if (_activePointers < 0) _activePointers = 0;
    _cancelHold();
  }

  void _startHoldTimer() {
    _holdTimer?.cancel();
    _holdTimer = Timer(widget.holdDuration, () {
      if (_activePointers == 1 && mounted) {
        _isHolding = true;
        widget.onHoldStart();
      }
    });
  }

  void _endHold() {
    _holdTimer?.cancel();
    if (_isHolding) {
      _isHolding = false;
      widget.onHoldEnd();
    }
  }

  void _cancelHold() {
    _holdTimer?.cancel();
    if (_isHolding) {
      _isHolding = false;
      widget.onHoldEnd();
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    if (_isHolding) {
      widget.onHoldEnd();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isScreenReaderOn = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.accessibleNavigation;
    
    if (!widget.enabled || isScreenReaderOn) {
      return widget.child;
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
  }
}
