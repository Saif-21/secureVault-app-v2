/// Represents an expense, income, or borrowed transaction in the offline-first store.
class ExpenseItem {
  ExpenseItem({
    required this.id,
    required this.title,
    this.category = 'Other',
    required this.amount,
    required this.date,
    required this.type, // 'Expense', 'Income', 'Borrowed'
    this.payUsing = 'UPI',
    this.status = 'Completed', // 'Completed', 'Pending', 'Failed'
    this.lenderName,
    this.borrowedType = 'Self', // 'Self', 'Friend', 'Family', 'Others'
    this.notes,
    this.isSettled = false,
    this.totalBorrowedAmount,
    this.lastPaidAmount,
    this.isSynced = false,
  });

  final String id;
  final String title;
  final String category;
  final double amount;
  final DateTime date;
  final String type;
  final String payUsing;
  final String status;
  final String? lenderName;
  final String? borrowedType;
  final String? notes;
  final bool isSettled;
  final double? totalBorrowedAmount;
  final double? lastPaidAmount;
  final bool isSynced;

  bool get isExpense => type.toLowerCase() == 'expense';
  bool get isIncome => type.toLowerCase() == 'income';
  bool get isBorrowed => type.toLowerCase() == 'borrowed';

  ExpenseItem copyWith({
    String? id,
    String? title,
    String? category,
    double? amount,
    DateTime? date,
    String? type,
    String? payUsing,
    String? status,
    String? lenderName,
    String? borrowedType,
    String? notes,
    bool? isSettled,
    double? totalBorrowedAmount,
    double? lastPaidAmount,
    bool? isSynced,
  }) {
    return ExpenseItem(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      amount: amount ?? this.amount,
      date: date ?? this.date,
      type: type ?? this.type,
      payUsing: payUsing ?? this.payUsing,
      status: status ?? this.status,
      lenderName: lenderName ?? this.lenderName,
      borrowedType: borrowedType ?? this.borrowedType,
      notes: notes ?? this.notes,
      isSettled: isSettled ?? this.isSettled,
      totalBorrowedAmount: totalBorrowedAmount ?? this.totalBorrowedAmount,
      lastPaidAmount: lastPaidAmount ?? this.lastPaidAmount,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  factory ExpenseItem.fromJson(Map<String, dynamic> json) {
    double parsedAmount = 0.0;
    final rawAmount = json['amount'];
    if (rawAmount is num) {
      parsedAmount = rawAmount.abs().toDouble();
    } else if (rawAmount is String) {
      parsedAmount = (double.tryParse(rawAmount) ?? 0.0).abs();
    }

    DateTime parsedDate = DateTime.now();
    final rawDate = json['transactionDate'] ?? json['date'] ?? json['createdAt'];
    if (rawDate is String) {
      parsedDate = DateTime.tryParse(rawDate) ?? DateTime.now();
    }

    final rawType = (json['transactionType'] ?? json['type'] ?? 'Expense').toString();
    final normalizedType = rawType.isNotEmpty
        ? '${rawType[0].toUpperCase()}${rawType.substring(1).toLowerCase()}'
        : 'Expense';

    return ExpenseItem(
      id: (json['_id'] ?? json['id'] ?? 'exp_${DateTime.now().millisecondsSinceEpoch}').toString(),
      title: (json['description'] ?? json['title'] ?? 'Untitled Transaction').toString(),
      category: (json['category'] ?? 'Other').toString(),
      amount: parsedAmount,
      date: parsedDate,
      type: normalizedType,
      payUsing: (json['payUsing'] ?? 'UPI').toString(),
      status: (json['status'] ?? 'Completed').toString(),
      lenderName: json['lenderName']?.toString(),
      borrowedType: json['borrowedType']?.toString() ?? 'Self',
      notes: json['notes']?.toString(),
      isSettled: json['isSettled'] == true ||
          json['isSettled'] == 'true' ||
          (json['status'] ?? '').toString().toLowerCase() == 'settled',
      totalBorrowedAmount: json['totalBorrowedAmount'] != null
          ? (double.tryParse(json['totalBorrowedAmount'].toString()) ?? 0.0)
          : null,
      lastPaidAmount: json['lastPaidAmount'] != null
          ? (double.tryParse(json['lastPaidAmount'].toString()) ?? 0.0)
          : null,
      isSynced: json['isSynced'] == true || json['_id'] != null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      '_id': id,
      'description': title,
      'amount': isExpense ? -amount : amount,
      'transactionType': type,
      'category': category,
      'payUsing': payUsing,
      'status': status,
      'transactionDate': date.toIso8601String(),
      'notes': notes,
      'lenderName': lenderName,
      'borrowedType': borrowedType,
      'isSettled': isSettled,
      'totalBorrowedAmount': totalBorrowedAmount,
      'lastPaidAmount': lastPaidAmount,
      'isSynced': isSynced,
    };
  }
}

/// Aggregated stats returned by the backend GET /api/expense
class ExpenseStatsModel {
  ExpenseStatsModel({
    required this.netBalance,
    required this.totalIncome,
    required this.totalExpense,
    required this.totalBorrowed,
    this.incomePercentage = '0',
    this.expensePercentage = '0',
    this.borrowedPercentage = '0',
  });

  final String netBalance;
  final String totalIncome;
  final String totalExpense;
  final String totalBorrowed;
  final String incomePercentage;
  final String expensePercentage;
  final String borrowedPercentage;

  factory ExpenseStatsModel.fromJson(Map<String, dynamic> json) {
    return ExpenseStatsModel(
      netBalance: json['netBalance']?.toString() ?? '0.00',
      totalIncome: json['totalIncome']?.toString() ?? '0.00',
      totalExpense: json['totalExpense']?.toString() ?? '0.00',
      totalBorrowed: json['totalBorrowed']?.toString() ?? '0.00',
      incomePercentage: json['incomePercentage']?.toString() ?? '0',
      expensePercentage: json['expensePercentage']?.toString() ?? '0',
      borrowedPercentage: json['borrowedPercentage']?.toString() ?? '0',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'netBalance': netBalance,
      'totalIncome': totalIncome,
      'totalExpense': totalExpense,
      'totalBorrowed': totalBorrowed,
      'incomePercentage': incomePercentage,
      'expensePercentage': expensePercentage,
      'borrowedPercentage': borrowedPercentage,
    };
  }
}
