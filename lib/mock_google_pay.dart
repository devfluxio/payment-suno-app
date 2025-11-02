import 'dart:async';

class Transaction {
  final String id;
  final double amount;
  final DateTime timestamp;

  Transaction({required this.id, required this.amount, required this.timestamp});

  Map<String, dynamic> toJson() => {
        'id': id,
        'amount': amount,
        'timestamp': timestamp.toIso8601String(),
      };

  factory Transaction.fromJson(Map<String, dynamic> j) => Transaction(
        id: j['id'] as String,
        amount: (j['amount'] as num).toDouble(),
        timestamp: DateTime.parse(j['timestamp'] as String),
      );
}

class MockGooglePayService {
  bool _hasPermission = false;

  Future<bool> requestPermission() async {
    // simulate a permission dialog delay
    await Future.delayed(const Duration(milliseconds: 500));
    _hasPermission = true;
    return _hasPermission;
  }

  Stream<List<Transaction>> transactionsStream() async* {
    if (!_hasPermission) {
      throw StateError('Permission not granted');
    }

    while (true) {
      // emit a list of transactions; some with current timestamp sometimes
      final now = DateTime.now();
      final List<Transaction> batch = [];

      // add some past transactions
      batch.add(Transaction(id: 't-${now.millisecondsSinceEpoch - 5000}', amount: 12.50, timestamp: now.subtract(const Duration(minutes: 2))));
      batch.add(Transaction(id: 't-${now.millisecondsSinceEpoch - 3000}', amount: 5.00, timestamp: now.subtract(const Duration(minutes: 1))));

      // sometimes include a current-time transaction
      if (now.second % 2 == 0) {
        batch.add(Transaction(id: 't-${now.millisecondsSinceEpoch}', amount: 99.99, timestamp: now));
      }

      yield batch;

      // wait before next batch
      await Future.delayed(const Duration(seconds: 5));
    }
  }
}
