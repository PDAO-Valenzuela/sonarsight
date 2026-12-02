import 'package:flutter/foundation.dart';

import '../models/savings_goal.dart';

/// Holds a one-shot “goal reached” event for any open screen to announce.
class GoalCelebrationService {
  GoalCelebrationService._();

  static final ValueNotifier<GoalCelebration?> pending =
      ValueNotifier<GoalCelebration?>(null);

  static void offer(GoalCelebration celebration) {
    pending.value = celebration;
  }

  static GoalCelebration? take() {
    final value = pending.value;
    pending.value = null;
    return value;
  }

  static void clear() {
    pending.value = null;
  }
}
