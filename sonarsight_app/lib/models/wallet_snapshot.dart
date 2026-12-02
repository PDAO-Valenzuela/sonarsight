import 'savings_goal.dart';
import 'transaction_entry.dart';

/// Income, spending, balance, and optional savings-goal progress.
///
/// Income is the sum of deposits. Spending is the sum of withdrawals.
/// Balance is income minus spending, the same number the wallet speaks.
class WalletSnapshot {
  final double income;
  final double expense;
  final double balance;
  final double? goalAmount;
  final List<SavingsGoal> goals;

  const WalletSnapshot({
    required this.income,
    required this.expense,
    required this.balance,
    this.goalAmount,
    this.goals = const [],
  });

  bool get hasGoal =>
      goals.any((goal) => !goal.isComplete) ||
      (goalAmount != null && goalAmount! > 0);

  List<SavingsGoal> get activeGoals =>
      goals.where((goal) => !goal.isComplete).toList(growable: false);

  SavingsGoal? get primaryGoal {
    final active = activeGoals;
    for (final goal in active) {
      if (goal.isWalletWide) return goal;
    }
    if (active.isNotEmpty) return active.first;
    return null;
  }

  /// 0.0–1.0 while a goal is set. A negative balance counts as no progress.
  double? get goalProgress {
    final goal = primaryGoal ??
        ((goalAmount != null && goalAmount! > 0)
            ? SavingsGoal(
                title: 'Savings',
                targetAmount: goalAmount!,
                createdAt: DateTime.fromMillisecondsSinceEpoch(0),
              )
            : null);
    if (goal == null) return null;
    return goal.progressFor(balance);
  }

  int? get goalPercent {
    final progress = goalProgress;
    if (progress == null) return null;
    return (progress * 100).round();
  }

  bool get goalReached {
    final goal = primaryGoal;
    if (goal != null) return goal.isReachedBy(balance);
    return goalAmount != null && goalAmount! > 0 && balance >= goalAmount!;
  }

  /// Pesos still needed. Zero once the balance meets the goal.
  double? get goalRemaining {
    final goal = primaryGoal;
    if (goal != null) return goal.remainingFor(balance);
    final target = goalAmount;
    if (target == null || target <= 0) return null;
    final left = target - balance;
    return left <= 0 ? 0 : left;
  }

  static WalletSnapshot fromTransactions(
    Iterable<TransactionEntry> transactions, {
    double? goalAmount,
    List<SavingsGoal> goals = const [],
  }) {
    var income = 0.0;
    var expense = 0.0;
    for (final tx in transactions) {
      if (tx.type == 'deposit') {
        income += tx.amount;
      } else if (tx.type == 'withdraw') {
        expense += tx.amount;
      }
    }
    final primary = goals.where((goal) => !goal.isComplete);
    final resolvedGoal = primary.isNotEmpty
        ? primary.first.targetAmount
        : ((goalAmount != null && goalAmount > 0) ? goalAmount : null);
    return WalletSnapshot(
      income: income,
      expense: expense,
      balance: income - expense,
      goalAmount: resolvedGoal,
      goals: List<SavingsGoal>.unmodifiable(goals),
    );
  }
}
