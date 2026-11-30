import 'package:arqamy/core/helpers/money.dart';
import 'package:uuid/uuid.dart';

enum ExpenseCategory { operational, utilities, hospitality }

enum ExpensePaymentMethod { cash, card, bankTransfer }

class Expense {
  static const Uuid _uuid = Uuid();

  static String generateId() => _uuid.v4();

  final String id;
  final String serial;
  final String title;
  final ExpenseCategory category;
  final double amount;
  final ExpensePaymentMethod paymentMethod;
  final String vendor;
  final bool includesVat;
  final DateTime createdAt;

  const Expense({
    required this.id,
    required this.serial,
    required this.title,
    required this.category,
    required this.amount,
    required this.paymentMethod,
    required this.vendor,
    required this.includesVat,
    required this.createdAt,
  });

  /// Recoverable 15% VAT extracted from a VAT-inclusive total.
  Money get vatMoney => includesVat
      ? Money.fromDouble(amount * 15 / 115)
      : Money.zero;

  Money get amountMoney => Money.fromDouble(amount);

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'serial': serial,
      'title': title,
      'category': category.name,
      'amount': amount,
      'paymentMethod': paymentMethod.name,
      'vendor': vendor,
      'includesVat': includesVat,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory Expense.fromJson(Map<String, dynamic> json) {
    return Expense(
      id: json['id'] as String,
      serial: json['serial'] as String,
      title: json['title'] as String,
      category: ExpenseCategory.values.firstWhere(
        (c) => c.name == json['category'],
        orElse: () => ExpenseCategory.operational,
      ),
      amount: (json['amount'] as num).toDouble(),
      paymentMethod: ExpensePaymentMethod.values.firstWhere(
        (m) => m.name == json['paymentMethod'],
        orElse: () => ExpensePaymentMethod.cash,
      ),
      vendor: (json['vendor'] as String?) ?? '',
      includesVat: (json['includesVat'] as bool?) ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}
