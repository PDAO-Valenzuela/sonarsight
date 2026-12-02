import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/user_profile.dart';
import '../models/transaction_entry.dart';
import '../models/savings_goal.dart';
import '../models/wallet_snapshot.dart';
import '../services/goal_celebration_service.dart';
import '../utils/app_strings.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('sonarsight.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final fullPath = join(dbPath, filePath);

    return openDatabase(
      fullPath,
      version: 15,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
    );
  }

    Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE user_profile (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE savings_transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        amount REAL NOT NULL,
        type TEXT NOT NULL CHECK(type IN ('deposit', 'withdraw')),
        category_id INTEGER NOT NULL DEFAULT 5,
        note TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE category_labels (
        id INTEGER PRIMARY KEY,
        label TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE report_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_name TEXT NOT NULL,
        category TEXT NOT NULL,
        content TEXT NOT NULL,
        created_at TEXT NOT NULL,
        device TEXT,
        app_version TEXT,
        screen TEXT,
        user_context TEXT,
        network TEXT,
        vision_type TEXT,
        queue_kind TEXT,
        payload_json TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )
    ''');

    await db.execute('''
      CREATE TABLE savings_goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        target_amount REAL NOT NULL,
        saved_amount REAL NOT NULL DEFAULT 0,
        baseline_amount REAL NOT NULL DEFAULT 0,
        category_id INTEGER,
        is_repeating INTEGER NOT NULL DEFAULT 0,
        repeat_period TEXT NOT NULL DEFAULT 'once',
        created_at TEXT NOT NULL,
        cycle_started_at TEXT,
        completed_at TEXT,
        celebration_notified INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await _seedDefaultCategoryLabels(db);
    await _seedDefaultSettings(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE savings_transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          amount REAL NOT NULL,
          type TEXT NOT NULL CHECK(type IN ('deposit', 'withdraw')),
          note TEXT,
          created_at TEXT NOT NULL
        )
      ''');
    }

    if (oldVersion < 3) {
      await db.execute('''
        ALTER TABLE savings_transactions
        ADD COLUMN category_id INTEGER NOT NULL DEFAULT 5
      ''');
    }

    if (oldVersion < 4) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS category_labels (
          id INTEGER PRIMARY KEY,
          label TEXT NOT NULL
        )
      ''');
      await _seedDefaultCategoryLabels(db);
    }

    if (oldVersion < 5) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS app_settings (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
      await _seedDefaultSettings(db);
    }

    if (oldVersion < 6) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS report_queue (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          user_name TEXT NOT NULL,
          category TEXT NOT NULL,
          content TEXT NOT NULL,
          created_at TEXT NOT NULL,
          sync_status TEXT NOT NULL DEFAULT 'pending'
        )
      ''');
    }

    if (oldVersion < 7) {
      await db.execute(
        'ALTER TABLE report_queue ADD COLUMN device TEXT',
      );
      await db.execute(
        'ALTER TABLE report_queue ADD COLUMN app_version TEXT',
      );
      await db.execute(
        'ALTER TABLE report_queue ADD COLUMN screen TEXT',
      );
      await db.execute(
        'ALTER TABLE report_queue ADD COLUMN user_context TEXT',
      );
      await db.execute(
        'ALTER TABLE report_queue ADD COLUMN network TEXT',
      );
    }

    if (oldVersion < 8) {
      await db.insert(
        'app_settings',
        {'key': 'app_language', 'value': 'tl'},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    if (oldVersion < 9) {
      await db.execute(
        'ALTER TABLE report_queue ADD COLUMN vision_type TEXT',
      );
    }

    if (oldVersion < 10) {
      // Unify category 5 default name: Others → General (renamed labels stay).
      await db.update(
        'category_labels',
        {'label': 'General'},
        where: 'id = ? AND label = ?',
        whereArgs: [5, 'Others'],
      );
    }

    if (oldVersion < 11) {
      await db.execute('ALTER TABLE report_queue ADD COLUMN queue_kind TEXT');
      await db.execute('ALTER TABLE report_queue ADD COLUMN payload_json TEXT');
    }

    if (oldVersion < 12) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS savings_goals (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          target_amount REAL NOT NULL,
          saved_amount REAL NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          completed_at TEXT
        )
      ''');
      await _migrateLegacySavingsGoal(db);
    }

    if (oldVersion < 13) {
      try {
        await db.execute(
          'ALTER TABLE savings_goals ADD COLUMN category_id INTEGER',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE savings_goals ADD COLUMN celebration_notified '
          'INTEGER NOT NULL DEFAULT 0',
        );
      } catch (_) {}
    }

    if (oldVersion < 14) {
      try {
        await db.execute(
          'ALTER TABLE savings_goals ADD COLUMN baseline_amount '
          'REAL NOT NULL DEFAULT 0',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE savings_goals ADD COLUMN is_repeating '
          'INTEGER NOT NULL DEFAULT 0',
        );
      } catch (_) {}
    }

    if (oldVersion < 15) {
      try {
        await db.execute(
          "ALTER TABLE savings_goals ADD COLUMN repeat_period "
          "TEXT NOT NULL DEFAULT 'once'",
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE savings_goals ADD COLUMN cycle_started_at TEXT',
        );
      } catch (_) {}
      try {
        await db.execute(
          "UPDATE savings_goals SET repeat_period = 'daily' "
          "WHERE is_repeating = 1 AND (repeat_period IS NULL OR "
          "repeat_period = 'once')",
        );
      } catch (_) {}
    }
  }

  Future<void> _migrateLegacySavingsGoal(Database db) async {
    final rows = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_savingsGoalKey],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final parsed = double.tryParse((rows.first['value'] as String?) ?? '');
    if (parsed == null || parsed <= 0) return;
    final existing = await db.query('savings_goals', limit: 1);
    if (existing.isNotEmpty) return;
    final now = DateTime.now().toIso8601String();
    await db.insert('savings_goals', {
      'title': AppStrings.get('wallet_goal_default_title'),
      'target_amount': parsed,
      'saved_amount': 0,
      'created_at': now,
      'completed_at': null,
    });
  }

  Future<int> insertUser(UserProfile user) async {
    final db = await database;
    return db.insert('user_profile', user.toMap());
  }

  Future<UserProfile?> getFirstUser() async {
    final db = await database;
    final result = await db.query('user_profile', limit: 1);

    if (result.isNotEmpty) {
      return UserProfile.fromMap(result.first);
    }
    return null;
  }

  Future<String> getContactPhone() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['contact_phone'],
        limit: 1,
      );
      if (rows.isEmpty) return '';
      return (rows.first['value'] as String?)?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<int> updateUser(UserProfile user) async {
    final db = await database;
    return db.update(
      'user_profile',
      user.toMap(),
      where: 'id = ?',
      whereArgs: [user.id],
    );
  }

  static const Set<int> supportedCurrencyValues = {
    1,
    5,
    10,
    20,
    50,
    100,
    200,
    500,
    1000,
  };

  Future<int> insertTransaction(TransactionEntry tx) async {
    final db = await database;
    return db.insert('savings_transactions', tx.toMap());
  }

  /// Records a deposit (add) or withdraw (subtract). Returns `-1` when a
  /// withdraw would make the wallet balance negative.
  Future<int> recordWalletChange({
    required double amount,
    required String type,
    int categoryId = 5,
    String? note,
    DateTime? createdAt,
  }) async {
    final normalizedAmount = amount.abs();
    if (normalizedAmount <= 0) return -1;

    final action = type == 'withdraw' ? 'withdraw' : 'deposit';
    if (action == 'withdraw') {
      final current = await getCurrentBalance();
      if (current < normalizedAmount) return -1;
    }

    final id = await insertTransaction(
      TransactionEntry(
        amount: normalizedAmount,
        type: action,
        categoryId: categoryId,
        createdAt: createdAt ?? DateTime.now(),
        note: note,
      ),
    );
    // Deposits (and balance changes) can complete an auto-tracked goal.
    await evaluateAndNotifyGoalProgress();
    return id;
  }

  Future<List<TransactionEntry>> getTransactions() async {
    final db = await database;
    final rows = await db.query(
      'savings_transactions',
      orderBy: 'created_at DESC',
    );
    return rows.map(TransactionEntry.fromMap).toList();
  }

  Future<void> clearAllTransactions() async {
    final db = await database;
    await db.delete('savings_transactions');
  }

  static const String demoTransactionNote = 'demo';

  /// Inserts two weeks of sample wallet activity once per install.
  /// Rows are tagged [demoTransactionNote] so [removeDemoTransactions] can undo it.
  Future<void> seedDemoTransactionsOnce() async {
    final db = await database;
    final flag = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: ['demo_tx_seeded'],
      limit: 1,
    );
    if (flag.isNotEmpty && flag.first['value'] == '1') return;

    final now = DateTime.now();
    DateTime at(int daysAgo, int hour, int minute) =>
        DateTime(now.year, now.month, now.day - daysAgo, hour, minute);

    // (when, amount, type, categoryId) — 1 Food, 2 Transpo, 3 Bills,
    // 4 Health, 5 General. Ordered so the running balance never goes negative.
    final rows = <(DateTime, double, String, int)>[
      (at(14, 8, 0), 1000, 'deposit', 5),
      (at(14, 12, 0), 120, 'withdraw', 1),
      (at(13, 7, 30), 40, 'withdraw', 2),
      (at(12, 18, 0), 350, 'withdraw', 3),
      (at(11, 9, 0), 500, 'deposit', 5),
      (at(10, 12, 30), 95, 'withdraw', 1),
      (at(9, 15, 0), 180, 'withdraw', 4),
      (at(8, 7, 0), 50, 'withdraw', 2),
      (at(7, 8, 0), 1000, 'deposit', 5),
      (at(6, 12, 0), 150, 'withdraw', 1),
      (at(5, 19, 0), 500, 'withdraw', 3),
      (at(4, 7, 30), 30, 'withdraw', 2),
      (at(3, 10, 0), 250, 'withdraw', 4),
      (at(2, 12, 0), 85, 'withdraw', 1),
      (at(1, 7, 45), 60, 'withdraw', 2),
      (at(1, 12, 15), 130, 'withdraw', 1),
      (at(1, 18, 0), 200, 'deposit', 5),
      (now.subtract(const Duration(hours: 1)), 45, 'withdraw', 1),
    ];

    final batch = db.batch();
    for (final (createdAt, amount, type, categoryId) in rows) {
      batch.insert(
        'savings_transactions',
        TransactionEntry(
          amount: amount,
          type: type,
          categoryId: categoryId,
          createdAt: createdAt,
          note: demoTransactionNote,
        ).toMap(),
      );
    }
    batch.insert(
      'app_settings',
      {'key': 'demo_tx_seeded', 'value': '1'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await batch.commit(noResult: true);
  }

  Future<int> removeDemoTransactions() async {
    final db = await database;
    return db.delete(
      'savings_transactions',
      where: 'note = ?',
      whereArgs: [demoTransactionNote],
    );
  }

  Future<List<TransactionEntry>> getTransactionsByCategory(int? categoryId) async {
    final db = await database;
    final rows = await db.query(
      'savings_transactions',
      where: categoryId == null ? null : 'category_id = ?',
      whereArgs: categoryId == null ? null : [categoryId],
      orderBy: 'created_at DESC',
    );
    return rows.map(TransactionEntry.fromMap).toList();
  }

  Future<Map<int, double>> getCategoryTotals() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT
        category_id,
        COALESCE(
          SUM(
            CASE
              WHEN type = 'deposit' THEN amount
              WHEN type = 'withdraw' THEN -amount
              ELSE 0
            END
          ),
          0
        ) AS total
      FROM savings_transactions
      GROUP BY category_id
      ORDER BY category_id ASC
    ''');

    final totals = <int, double>{};
    for (final row in rows) {
      final id = (row['category_id'] as num?)?.toInt();
      if (id == null) continue;
      totals[id] = (row['total'] as num?)?.toDouble() ?? 0;
    }
    return totals;
  }

  Future<int> insertReportQueueItem({
    required String userName,
    required String category,
    required String content,
    required String createdAt,
    String? device,
    String? appVersion,
    String? screen,
    String? userContext,
    String? network,
    String? visionType,
    String queueKind = 'feedback',
    String? payloadJson,
    String syncStatus = 'pending',
  }) async {
    final db = await database;
    return db.insert('report_queue', {
      'user_name': userName.trim().isEmpty ? 'User' : userName.trim(),
      'category': category.trim().isEmpty ? 'General' : category.trim(),
      'content': content.trim(),
      'created_at': createdAt,
      'device': device,
      'app_version': appVersion,
      'screen': screen,
      'user_context': userContext,
      'network': network,
      'vision_type': visionType,
      'queue_kind': queueKind,
      'payload_json': payloadJson,
      'sync_status': syncStatus,
    });
  }

  Future<List<Map<String, dynamic>>> getPendingReportQueueItems() async {
    final db = await database;
    return db.query(
      'report_queue',
      where: 'sync_status = ?',
      whereArgs: ['pending'],
      orderBy: 'created_at ASC',
    );
  }

  Future<void> updateReportQueuePayload(int id, String payloadJson) async {
    final db = await database;
    await db.update(
      'report_queue',
      {'payload_json': payloadJson},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> markReportQueueItemSynced(int id) async {
    final db = await database;
    await db.update(
      'report_queue',
      {'sync_status': 'synced'},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  static const String _savingsGoalKey = 'savings_goal_amount';

  Future<void> _upsertSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<SavingsGoal>> getSavingsGoals({bool activeOnly = false}) async {
    final db = await database;
    final rows = await db.query(
      'savings_goals',
      orderBy: 'completed_at IS NOT NULL, created_at DESC',
    );
    final goals = rows.map(SavingsGoal.fromMap).toList(growable: false);
    if (!activeOnly) return goals;
    return goals.where((goal) => !goal.isComplete).toList(growable: false);
  }

  Future<SavingsGoal?> getSavingsGoalById(int id) async {
    final db = await database;
    final rows = await db.query(
      'savings_goals',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return SavingsGoal.fromMap(rows.first);
  }

  /// Active goal for the whole wallet, or the first active category goal.
  Future<SavingsGoal?> getPrimaryActiveGoal() async {
    final active = await getSavingsGoals(activeOnly: true);
    if (active.isEmpty) return null;
    for (final goal in active) {
      if (goal.isWalletWide) return goal;
    }
    return active.first;
  }

  Future<double> balanceForGoal(SavingsGoal goal) async {
    final raw = goal.categoryId == null
        ? await getCurrentBalance()
        : await getBalanceByCategory(goal.categoryId!);
    return raw;
  }

  /// Progress shown for a goal (gains since baseline); never negative.
  Future<double> progressBalanceForGoal(SavingsGoal goal) async {
    final raw = await balanceForGoal(goal);
    return goal.progressAmount(raw);
  }

  /// Incomplete goal, or the latest reached goal still waiting for action.
  Future<SavingsGoal?> getCurrentGoal() async {
    final active = await getPrimaryActiveGoal();
    if (active != null) return active;
    final all = await getSavingsGoals();
    for (final goal in all) {
      if (goal.isComplete) return goal;
    }
    return null;
  }

  /// Creates the single current goal. Fails if one is already running or
  /// reached and waiting — dismiss or finish it first.
  Future<SavingsGoal> setActiveGoal({
    required double targetAmount,
    int? categoryId,
    String? title,
    bool isRepeating = false,
    GoalRepeatPeriod? repeatPeriod,
  }) async {
    final target = targetAmount.roundToDouble();
    if (target <= 0 || !target.isFinite) {
      throw ArgumentError('targetAmount must be positive');
    }
    final current = await getCurrentGoal();
    if (current != null) {
      throw StateError('goal_locked');
    }
    final labels = await getCategoryLabels();
    final resolvedTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : (categoryId == null
              ? AppStrings.get('wallet_goal_default_title')
              : (labels[categoryId] ??
                  AppStrings.get('wallet_goal_default_title')));

    final baselineRaw = categoryId == null
        ? await getCurrentBalance()
        : await getBalanceByCategory(categoryId);
    final baseline = baselineRaw < 0 ? 0.0 : baselineRaw;
    final period = repeatPeriod ??
        (isRepeating ? GoalRepeatPeriod.daily : GoalRepeatPeriod.once);
    final now = DateTime.now().toIso8601String();

    final db = await database;
    final id = await db.insert('savings_goals', {
      'title': resolvedTitle,
      'target_amount': target,
      'saved_amount': 0,
      'baseline_amount': baseline,
      'category_id': categoryId,
      'is_repeating': period.isRepeating ? 1 : 0,
      'repeat_period': period.storageValue,
      'created_at': now,
      'cycle_started_at': now,
      'completed_at': null,
      'celebration_notified': 0,
    });
    await _upsertSetting(_savingsGoalKey, target.round().toString());
    return (await getSavingsGoalById(id))!;
  }

  /// Starts the same goal again from today's balance.
  Future<SavingsGoal> restartGoalCycle(SavingsGoal goal) async {
    if (goal.id == null) {
      throw StateError('goal_missing');
    }
    final raw = await balanceForGoal(goal);
    final baseline = raw < 0 ? 0.0 : raw;
    final now = DateTime.now().toIso8601String();
    final db = await database;
    await db.update(
      'savings_goals',
      {
        'baseline_amount': baseline,
        'saved_amount': 0,
        'completed_at': null,
        'celebration_notified': 0,
        'cycle_started_at': now,
      },
      where: 'id = ?',
      whereArgs: [goal.id],
    );
    await _upsertSetting(
      _savingsGoalKey,
      goal.targetAmount.round().toString(),
    );
    return (await getSavingsGoalById(goal.id!))!;
  }

  /// Removes the current goal (active or reached) so a new one can be set.
  Future<void> clearActiveGoals() async {
    final db = await database;
    await db.delete('savings_goals');
    await _upsertSetting(_savingsGoalKey, '');
  }

  Future<void> markGoalCelebrationShown(int id) async {
    final db = await database;
    await db.update(
      'savings_goals',
      {'celebration_notified': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Completes goals whose progress since baseline meets the target.
  /// Offers at most one celebration through [GoalCelebrationService].
  /// Repeating goals restart a new cycle after celebrating.
  Future<GoalCelebration?> evaluateAndNotifyGoalProgress() async {
    final active = await getSavingsGoals(activeOnly: true);
    GoalCelebration? firstCelebration;
    final db = await database;
    for (final goal in active) {
      if (goal.id == null) continue;
      final rawBalance = await balanceForGoal(goal);
      if (goal.isReachedBy(rawBalance)) {
        final progress = goal.progressAmount(rawBalance);
        await db.update(
          'savings_goals',
          {
            'completed_at': DateTime.now().toIso8601String(),
            'saved_amount': progress,
          },
          where: 'id = ?',
          whereArgs: [goal.id],
        );
        var completed = (await getSavingsGoalById(goal.id!))!;
        var restarted = false;
        if (!goal.celebrationNotified) {
          if (goal.isRepeating) {
            completed = await restartGoalCycle(completed);
            restarted = true;
          }
          final celebration = GoalCelebration(
            goal: completed,
            balance: progress,
            restarted: restarted,
          );
          firstCelebration ??= celebration;
          GoalCelebrationService.offer(celebration);
        }
        continue;
      }
      if (goal.isRepeating && goal.periodElapsed()) {
        await restartGoalCycle(goal);
      }
    }
    return firstCelebration;
  }

  Future<double?> getSavingsGoalAmount() async {
    final goal = await getPrimaryActiveGoal();
    return goal?.targetAmount;
  }

  Future<void> setSavingsGoalAmount(double? amount) async {
    if (amount == null || amount <= 0 || !amount.isFinite) {
      await clearActiveGoals();
      return;
    }
    await setActiveGoal(targetAmount: amount);
  }

  Future<WalletSnapshot> getWalletSnapshot() async {
    final transactions = await getTransactions();
    final goals = await getSavingsGoals();
    final primary = await getPrimaryActiveGoal();
    return WalletSnapshot.fromTransactions(
      transactions,
      goalAmount: primary?.targetAmount,
      goals: goals,
    );
  }

  Future<double> getCurrentBalance() async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT COALESCE(
        SUM(
          CASE
            WHEN type = 'deposit' THEN amount
            WHEN type = 'withdraw' THEN -amount
            ELSE 0
          END
        ),
        0
      ) AS balance
      FROM savings_transactions
    ''');

    return (result.first['balance'] as num).toDouble();
  }

  Future<void> _seedDefaultCategoryLabels(Database db) async {
    const defaults = <Map<String, dynamic>>[
      {'id': 1, 'label': 'Food'},
      {'id': 2, 'label': 'Transportation'},
      {'id': 3, 'label': 'Bills'},
      {'id': 4, 'label': 'Health'},
      {'id': 5, 'label': 'General'},
    ];

    for (final row in defaults) {
      await db.insert(
        'category_labels',
        row,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  Future<void> _seedDefaultSettings(Database db) async {
    await db.insert(
      'app_settings',
      {'key': 'onboarding_completed', 'value': '0'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'voice_commands_enabled', 'value': '1'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'tts_enabled', 'value': '1'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'tts_rate', 'value': '0.50'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'tts_volume', 'value': '0.50'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'auto_flash_enabled', 'value': '1'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'first_launch_welcome_played', 'value': '0'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'home_menu_intro_played', 'value': '0'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'permission_privacy_consent', 'value': '0'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'vision_type', 'value': ''},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'double_tap_hold_voice', 'value': '1'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'app_language', 'value': 'tl'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await db.insert(
      'app_settings',
      {'key': 'use_remote_ai', 'value': '1'},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<bool> getOnboardingCompleted() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['onboarding_completed'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'onboarding_completed', 'value': '0'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return false;
      }

      final value = (rows.first['value'] as String?)?.trim() ?? '0';
      return value == '1';
    } catch (_) {
      return false;
    }
  }

  Future<void> setOnboardingCompleted(bool completed) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'onboarding_completed', 'value': completed ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore write failures to avoid blocking core app flows.
    }
  }

  Future<bool> getFirstLaunchWelcomePlayed() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['first_launch_welcome_played'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'first_launch_welcome_played', 'value': '0'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return false;
      }

      final value = (rows.first['value'] as String?)?.trim() ?? '0';
      return value == '1';
    } catch (_) {
      return false;
    }
  }

  /// First tap-to-speak of this install: speak "Magsalita na" once, then ding.
  /// Later sessions are ding-only unless the silence fallback fires.
  Future<bool> consumeListeningVoiceCueIfFirst() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['listening_voice_cue_played'],
        limit: 1,
      );
      final alreadyPlayed =
          rows.isNotEmpty && ((rows.first['value'] as String?)?.trim() == '1');
      if (alreadyPlayed) return false;
      await db.insert(
        'app_settings',
        {'key': 'listening_voice_cue_played', 'value': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> setFirstLaunchWelcomePlayed(bool played) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'first_launch_welcome_played', 'value': played ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore write failures to avoid blocking onboarding flow.
    }
  }

  Future<bool> getHomeMenuIntroPlayed() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['home_menu_intro_played'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'home_menu_intro_played', 'value': '0'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return false;
      }

      final value = (rows.first['value'] as String?)?.trim() ?? '0';
      return value == '1';
    } catch (_) {
      return false;
    }
  }

  Future<void> setHomeMenuIntroPlayed(bool played) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'home_menu_intro_played', 'value': played ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore write failures to avoid blocking home greeting.
    }
  }

  Future<bool> getPermissionPrivacyConsentAccepted() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['permission_privacy_consent'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'permission_privacy_consent', 'value': '0'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return false;
      }

      final value = (rows.first['value'] as String?)?.trim() ?? '0';
      return value == '1';
    } catch (_) {
      return false;
    }
  }

  Future<void> setPermissionPrivacyConsentAccepted(bool accepted) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'permission_privacy_consent', 'value': accepted ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore write failures to avoid blocking core app flows.
    }
  }

  Future<String?> getVisionType() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['vision_type'],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final value = (rows.first['value'] as String?)?.trim() ?? '';
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  Future<void> setVisionType(String visionType) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'vision_type', 'value': visionType.trim()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  Future<bool> getDoubleTapHoldVoiceEnabled() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['double_tap_hold_voice'],
        limit: 1,
      );
      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'double_tap_hold_voice', 'value': '1'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return true;
      }
      final value = (rows.first['value'] as String?)?.trim() ?? '1';
      return value == '1';
    } catch (_) {
      return true;
    }
  }

  Future<void> setDoubleTapHoldVoiceEnabled(bool enabled) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'double_tap_hold_voice', 'value': enabled ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  /// Dark mode for partially blind / high-contrast use. Defaults off.
  Future<bool> getDarkModeEnabled() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['dark_mode'],
        limit: 1,
      );
      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'dark_mode', 'value': '0'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return false;
      }
      final value = (rows.first['value'] as String?)?.trim() ?? '0';
      return value == '1';
    } catch (_) {
      return false;
    }
  }

  Future<void> setDarkModeEnabled(bool enabled) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'dark_mode', 'value': enabled ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  /// Sighted shortcut bar at the bottom of the screen.
  ///
  /// Defaults off. Older builds seeded this on for everyone; [migrateQuickNavDefaultOff]
  /// clears that once for non–screen-reader installs.
  Future<bool> getQuickNavAlways() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['quick_nav_always'],
        limit: 1,
      );
      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'quick_nav_always', 'value': '0'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return false;
      }
      final value = (rows.first['value'] as String?)?.trim() ?? '0';
      return value == '1';
    } catch (_) {
      return false;
    }
  }

  /// One-time: previous releases defaulted Easy navigation on. Turn it off
  /// for installs that are not using a screen reader.
  Future<void> migrateQuickNavDefaultOff({required bool talkBackOn}) async {
    try {
      final db = await database;
      final flag = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['quick_nav_default_off_v2'],
        limit: 1,
      );
      if (flag.isNotEmpty) return;
      if (!talkBackOn) {
        await setQuickNavAlways(false);
      }
      await db.insert(
        'app_settings',
        {'key': 'quick_nav_default_off_v2', 'value': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  Future<void> setQuickNavAlways(bool enabled) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'quick_nav_always', 'value': enabled ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  /// Camera scans by itself when the phone is held still. Off by default.
  Future<bool> getAutoScanEnabled() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['auto_scan_enabled'],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final value = (rows.first['value'] as String?)?.trim() ?? '0';
      return value == '1';
    } catch (_) {
      return false;
    }
  }

  Future<void> setAutoScanEnabled(bool enabled) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'auto_scan_enabled', 'value': enabled ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  /// First-time camera scanning tips. Off means show the overlay again.
  Future<bool> getHideScanTips() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['hide_scan_tips'],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final value = (rows.first['value'] as String?)?.trim() ?? '0';
      return value == '1';
    } catch (_) {
      return false;
    }
  }

  Future<void> setHideScanTips(bool hide) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'hide_scan_tips', 'value': hide ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  Future<TransactionEntry?> getLatestTransaction() async {
    final db = await database;
    final rows = await db.query(
      'savings_transactions',
      orderBy: 'created_at DESC, id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return TransactionEntry.fromMap(rows.first);
  }

  Future<bool> deleteTransactionById(int id) async {
    final db = await database;
    final removed = await db.delete(
      'savings_transactions',
      where: 'id = ?',
      whereArgs: [id],
    );
    return removed > 0;
  }

  /// Removes the newest wallet row and returns speech for the new balance.
  Future<String?> undoLatestTransaction() async {
    final latest = await getLatestTransaction();
    final id = latest?.id;
    if (latest == null || id == null) return null;
    final removed = await deleteTransactionById(id);
    if (!removed) return null;
    final balance = await getCurrentBalance();
    final amount = latest.amount.round();
    final kind = latest.type == 'withdraw'
        ? AppStrings.get('withdraw_btn')
        : AppStrings.get('save_btn');
    return AppStrings.get(
      'tx_undo_success',
      params: {
        'amount': '$amount',
        'kind': kind,
        'balance': balance.toStringAsFixed(0),
      },
    );
  }

  /// Returns the app language preference (`'tl'` or `'en'`). Defaults to `'tl'`.
  Future<String> getAppLanguage() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['app_language'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'app_language', 'value': 'tl'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return 'tl';
      }

      final value = (rows.first['value'] as String?)?.trim().toLowerCase() ?? 'tl';
      return value == 'en' ? 'en' : 'tl';
    } catch (_) {
      return 'tl';
    }
  }

  /// Persists the app language preference. Only `'tl'` and `'en'` are accepted.
  Future<void> setAppLanguage(String language) async {
    try {
      final normalized = language.trim().toLowerCase() == 'en' ? 'en' : 'tl';
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'app_language', 'value': normalized},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore write failures to avoid blocking core app flows.
    }
  }

  /// Remote Groq / wallet AI is always enabled; the settings toggle was removed.
  Future<bool> getUseRemoteAI() async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'use_remote_ai', 'value': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
    return true;
  }

  Future<void> setUseRemoteAI(bool _) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'use_remote_ai', 'value': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore write failures to avoid blocking core app flows.
    }
  }

  Future<void> logPermissionStateTransition(
    String permissionName,
    String state,
  ) async {
    final normalizedName = permissionName.trim().toLowerCase();
    final normalizedState = state.trim().toLowerCase();
    if (normalizedName.isEmpty || normalizedState.isEmpty) return;

    final stateKey = 'permission_${normalizedName}_state';
    final atKey = 'permission_${normalizedName}_updated_at';
    final nowIso = DateTime.now().toIso8601String();

    try {
      final db = await database;
      final batch = db.batch();
      batch.insert(
        'app_settings',
        {'key': stateKey, 'value': normalizedState},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      batch.insert(
        'app_settings',
        {'key': atKey, 'value': nowIso},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await batch.commit(noResult: true);
    } catch (_) {
      // Ignore write failures to avoid blocking permission flows.
    }
  }

  Future<Map<int, String>> getCategoryLabels() async {
    final db = await database;
    final rows = await db.query('category_labels', orderBy: 'id ASC');

    final labels = <int, String>{};
    for (final row in rows) {
      labels[(row['id'] as num).toInt()] = row['label'] as String;
    }

    return labels;
  }

  Future<String> getCategoryLabelById(int id) async {
    final labels = await getCategoryLabels();
    return labels[id] ?? AppStrings.get('category_general');
  }

  Future<int> updateCategoryLabel(int id, String label) async {
    final db = await database;
    return db.update(
      'category_labels',
      {'label': label.trim()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> resetCategoryLabelsToDefault() async {
    final db = await database;

    const defaults = <Map<String, dynamic>>[
      {'id': 1, 'label': 'Food'},
      {'id': 2, 'label': 'Transportation'},
      {'id': 3, 'label': 'Bills'},
      {'id': 4, 'label': 'Health'},
      {'id': 5, 'label': 'General'},
    ];

    final batch = db.batch();
    for (final row in defaults) {
      batch.update(
        'category_labels',
        {'label': row['label']},
        where: 'id = ?',
        whereArgs: [row['id']],
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Live voice-command switch so every screen can hide Tap to Speak at once.
  static final ValueNotifier<bool> voiceCommandsEnabledNotifier =
      ValueNotifier<bool>(true);

  Future<bool> getVoiceCommandsEnabled() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['voice_commands_enabled'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'voice_commands_enabled', 'value': '1'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        voiceCommandsEnabledNotifier.value = true;
        return true;
      }

      final value = (rows.first['value'] as String?)?.trim() ?? '1';
      final enabled = value != '0';
      voiceCommandsEnabledNotifier.value = enabled;
      return enabled;
    } catch (_) {
      // Keep voice commands available in tests or temporary DB failures.
      return voiceCommandsEnabledNotifier.value;
    }
  }

  Future<void> setVoiceCommandsEnabled(bool enabled) async {
    voiceCommandsEnabledNotifier.value = enabled;
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'voice_commands_enabled', 'value': enabled ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore write failures to avoid blocking core app flows.
    }
  }

  Future<bool> getTtsEnabled() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['tts_enabled'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'tts_enabled', 'value': '1'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return true;
      }

      final value = (rows.first['value'] as String?)?.trim() ?? '1';
      return value != '0';
    } catch (_) {
      return true;
    }
  }

  Future<void> setTtsEnabled(bool enabled) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'tts_enabled', 'value': enabled ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Ignore write failures to avoid blocking core app flows.
    }
  }

  Future<double> getTtsRate() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['tts_rate'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'tts_rate', 'value': '0.50'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return 0.50;
      }

      final parsed = double.tryParse((rows.first['value'] as String?) ?? '0.50');
      if (parsed == null) return 0.50;
      return parsed.clamp(0.20, 1.0);
    } catch (_) {
      return 0.50;
    }
  }

  Future<void> setTtsRate(double rate) async {
    try {
      final db = await database;
      final safeRate = rate.clamp(0.20, 1.0);
      await db.insert(
        'app_settings',
        {'key': 'tts_rate', 'value': safeRate.toStringAsFixed(2)},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Keep app functional when settings write fails.
    }
  }

  Future<double> getTtsVolume() async {
    const fallback = 0.50;
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['tts_volume'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'tts_volume', 'value': fallback.toStringAsFixed(2)},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return fallback;
      }

      final parsed =
          double.tryParse((rows.first['value'] as String?) ?? '$fallback');
      if (parsed == null) return fallback;
      return parsed.clamp(0.0, 1.0);
    } catch (_) {
      return fallback;
    }
  }

  Future<void> setTtsVolume(double volume) async {
    try {
      final db = await database;
      final safeVolume = volume.clamp(0.0, 1.0);
      await db.insert(
        'app_settings',
        {'key': 'tts_volume', 'value': safeVolume.toStringAsFixed(2)},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Keep app functional when settings write fails.
    }
  }

  Future<bool> getAutoFlashEnabled() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['auto_flash_enabled'],
        limit: 1,
      );

      if (rows.isEmpty) {
        await db.insert(
          'app_settings',
          {'key': 'auto_flash_enabled', 'value': '1'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return true;
      }

      final value = (rows.first['value'] as String?)?.trim() ?? '1';
      return value != '0';
    } catch (_) {
      return true;
    }
  }

  Future<void> setAutoFlashEnabled(bool enabled) async {
    try {
      final db = await database;
      await db.insert(
        'app_settings',
        {'key': 'auto_flash_enabled', 'value': enabled ? '1' : '0'},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Keep app functional when settings write fails.
    }
  }

  Future<int> getTransactionReadoutLimit() async {
    try {
      final db = await database;
      final rows = await db.query(
        'app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['transaction_readout_limit'],
        limit: 1,
      );

      if (rows.isEmpty) return 5;

      final parsed = int.tryParse((rows.first['value'] as String?) ?? '5');
      return (parsed ?? 5).clamp(1, 20);
    } catch (_) {
      return 5;
    }
  }

  Future<double> getBalanceByCategory(int categoryId) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT COALESCE(
        SUM(
          CASE
            WHEN type = 'deposit' THEN amount
            WHEN type = 'withdraw' THEN -amount
            ELSE 0
          END
        ),
        0
      ) AS balance
      FROM savings_transactions
      WHERE category_id = ?
    ''', [categoryId]);

    return (result.first['balance'] as num).toDouble();
  }

  Future<List<TransactionEntry>> getTransactionsByTimePeriod(String period) async {
    final db = await database;
    final now = DateTime.now();
    late final DateTime start;

    switch (period) {
      case 'daily':
        start = DateTime(now.year, now.month, now.day);
      case 'weekly':
        final weekStart = now.subtract(Duration(days: now.weekday - 1));
        start = DateTime(weekStart.year, weekStart.month, weekStart.day);
      case 'monthly':
        start = DateTime(now.year, now.month);
      case 'yearly':
        start = DateTime(now.year);
      default:
        return getTransactions();
    }

    final rows = await db.query(
      'savings_transactions',
      where: 'created_at >= ?',
      whereArgs: [start.toIso8601String()],
      orderBy: 'created_at DESC',
    );
    return rows.map(TransactionEntry.fromMap).toList();
  }
}
