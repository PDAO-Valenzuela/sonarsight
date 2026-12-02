import '../utils/app_strings.dart';

/// How often a savings goal starts a new cycle.
enum GoalRepeatPeriod {
  once,
  daily,
  weekly,
  monthly;

  static GoalRepeatPeriod fromStorage(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'daily':
        return GoalRepeatPeriod.daily;
      case 'weekly':
        return GoalRepeatPeriod.weekly;
      case 'monthly':
        return GoalRepeatPeriod.monthly;
      default:
        return GoalRepeatPeriod.once;
    }
  }

  String get storageValue {
    switch (this) {
      case GoalRepeatPeriod.once:
        return 'once';
      case GoalRepeatPeriod.daily:
        return 'daily';
      case GoalRepeatPeriod.weekly:
        return 'weekly';
      case GoalRepeatPeriod.monthly:
        return 'monthly';
    }
  }

  bool get isRepeating => this != GoalRepeatPeriod.once;

  String get labelKey {
    switch (this) {
      case GoalRepeatPeriod.once:
        return 'wallet_goal_mode_once';
      case GoalRepeatPeriod.daily:
        return 'wallet_goal_period_daily';
      case GoalRepeatPeriod.weekly:
        return 'wallet_goal_period_weekly';
      case GoalRepeatPeriod.monthly:
        return 'wallet_goal_period_monthly';
    }
  }
}

/// One savings goal. Progress is money gained since the cycle baseline
/// (wallet or category), not a manual "add to goal" tap.
class SavingsGoal {
  final int? id;
  final String title;
  final double targetAmount;
  final double baselineAmount;
  final int? categoryId;
  final GoalRepeatPeriod repeatPeriod;
  final DateTime createdAt;
  final DateTime cycleStartedAt;
  final DateTime? completedAt;
  final bool celebrationNotified;

  const SavingsGoal({
    this.id,
    required this.title,
    required this.targetAmount,
    this.baselineAmount = 0,
    this.categoryId,
    this.repeatPeriod = GoalRepeatPeriod.once,
    required this.createdAt,
    DateTime? cycleStartedAt,
    this.completedAt,
    this.celebrationNotified = false,
  }) : cycleStartedAt = cycleStartedAt ?? createdAt;

  bool get isWalletWide => categoryId == null;

  bool get isRepeating => repeatPeriod.isRepeating;

  bool get isComplete => completedAt != null;

  /// Localized label for system-default titles; keeps custom user names.
  String get displayTitle {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      return AppStrings.get('wallet_goal_default_title');
    }
    final lower = trimmed.toLowerCase();
    if (lower == 'ipon' || lower == 'goal' || lower == 'savings') {
      return AppStrings.get('wallet_goal_default_title');
    }
    return trimmed;
  }

  /// Progress amount for this cycle; never negative.
  double progressAmount(double balance) {
    final raw = balance - baselineAmount;
    return raw < 0 ? 0 : raw;
  }

  double progressFor(double balance) {
    if (targetAmount <= 0) return 0;
    final current = progressAmount(balance);
    if (current <= 0) return 0;
    final ratio = current / targetAmount;
    return ratio >= 1 ? 1 : ratio;
  }

  int percentFor(double balance) => (progressFor(balance) * 100).round();

  double remainingFor(double balance) {
    final left = targetAmount - progressAmount(balance);
    return left <= 0 ? 0 : left;
  }

  bool isReachedBy(double balance) =>
      targetAmount > 0 && progressAmount(balance) >= targetAmount;

  /// True when a repeating cycle should start over even if the target
  /// was not reached (new day / week / month).
  bool periodElapsed([DateTime? now]) {
    if (!isRepeating) return false;
    final at = now ?? DateTime.now();
    final start = DateTime(
      cycleStartedAt.year,
      cycleStartedAt.month,
      cycleStartedAt.day,
    );
    final today = DateTime(at.year, at.month, at.day);
    switch (repeatPeriod) {
      case GoalRepeatPeriod.once:
        return false;
      case GoalRepeatPeriod.daily:
        return today.isAfter(start);
      case GoalRepeatPeriod.weekly:
        return today.difference(start).inDays >= 7;
      case GoalRepeatPeriod.monthly:
        final next = DateTime(start.year, start.month + 1, start.day);
        return !today.isBefore(DateTime(next.year, next.month, next.day));
    }
  }

  static int? crossedMilestone({
    required double beforeBalance,
    required double afterBalance,
    required double target,
  }) {
    if (target <= 0) return null;
    int band(double value) {
      final p = ((value / target) * 100).floor();
      if (p >= 100) return 100;
      if (p >= 75) return 75;
      if (p >= 50) return 50;
      if (p >= 25) return 25;
      return 0;
    }

    final from = band(beforeBalance);
    final to = band(afterBalance);
    if (to > from && to >= 25) return to;
    return null;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'target_amount': targetAmount,
      'saved_amount': 0,
      'baseline_amount': baselineAmount,
      'category_id': categoryId,
      'is_repeating': isRepeating ? 1 : 0,
      'repeat_period': repeatPeriod.storageValue,
      'created_at': createdAt.toIso8601String(),
      'cycle_started_at': cycleStartedAt.toIso8601String(),
      'completed_at': completedAt?.toIso8601String(),
      'celebration_notified': celebrationNotified ? 1 : 0,
    };
  }

  factory SavingsGoal.fromMap(Map<String, dynamic> map) {
    final completedRaw = map['completed_at'] as String?;
    final categoryRaw = map['category_id'];
    final created =
        DateTime.tryParse(map['created_at'] as String? ?? '') ?? DateTime.now();
    final cycleRaw = map['cycle_started_at'] as String?;
    var period = GoalRepeatPeriod.fromStorage(map['repeat_period'] as String?);
    if (period == GoalRepeatPeriod.once &&
        ((map['is_repeating'] as num?)?.toInt() ?? 0) == 1) {
      period = GoalRepeatPeriod.daily;
    }
    return SavingsGoal(
      id: map['id'] as int?,
      title: (map['title'] as String?)?.trim().isNotEmpty == true
          ? (map['title'] as String).trim()
          : 'Goal',
      targetAmount: (map['target_amount'] as num?)?.toDouble() ?? 0,
      baselineAmount: (map['baseline_amount'] as num?)?.toDouble() ?? 0,
      categoryId: categoryRaw == null ? null : (categoryRaw as num).toInt(),
      repeatPeriod: period,
      createdAt: created,
      cycleStartedAt: DateTime.tryParse(cycleRaw ?? '') ?? created,
      completedAt: completedRaw == null || completedRaw.isEmpty
          ? null
          : DateTime.tryParse(completedRaw),
      celebrationNotified:
          ((map['celebration_notified'] as num?)?.toInt() ?? 0) == 1,
    );
  }
}

/// Fired when a goal is newly completed and the user should hear about it.
class GoalCelebration {
  final SavingsGoal goal;
  final double balance;
  final bool restarted;

  const GoalCelebration({
    required this.goal,
    required this.balance,
    this.restarted = false,
  });
}
