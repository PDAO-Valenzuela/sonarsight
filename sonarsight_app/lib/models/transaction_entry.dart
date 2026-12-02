class TransactionEntry {
  final int? id;
  final double amount;
  final String type; // 'deposit' or 'withdraw'
  final String? note;
  final DateTime createdAt;
  final int categoryId;

  TransactionEntry({
    this.id,
    required this.amount,
    required this.type,
    this.note,
    required this.createdAt,
    required this.categoryId
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'amount': amount,
      'type': type,
      'note': note,
      'created_at': createdAt.toIso8601String(),
      'category_id': categoryId
    };
  }

  factory TransactionEntry.fromMap(Map<String, dynamic> map) {
    return TransactionEntry(
      id: map['id'] as int?,
      amount: (map['amount'] as num).toDouble(),
      type: map['type'] as String,
      note: map['note'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      categoryId: (map['category_id'] as num?)?.toInt() ?? 5
    );
  }
}