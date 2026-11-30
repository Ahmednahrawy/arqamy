import 'dart:convert';

import 'package:arqamy/core/helpers/money.dart';
import 'package:arqamy/features/expensesscreen/data/models/expense.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ExpensesProvider extends ChangeNotifier {
  static const String _storageKey = 'saved_expenses';

  ExpensesProvider({
    Future<String?> Function()? storageReader,
    Future<bool> Function(String json)? storageWriter,
  }) : _storageReader = storageReader,
       _storageWriter = storageWriter;

  final Future<String?> Function()? _storageReader;
  final Future<bool> Function(String json)? _storageWriter;

  final List<Expense> _expenses = [];
  bool _loaded = false;

  List<Expense> get expenses => List<Expense>.unmodifiable(_expenses);
  bool get isLoaded => _loaded;

  Future<void> loadExpenses() async {
    try {
      final raw = _storageReader != null
          ? await _storageReader()
          : (await SharedPreferences.getInstance()).getString(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _expenses
          ..clear()
          ..addAll(
            decoded.map(
              (item) => Expense.fromJson(Map<String, dynamic>.from(item as Map)),
            ),
          );
      }
      _loaded = true;
      notifyListeners();
    } catch (error) {
      debugPrint('Error loading expenses: $error');
      rethrow;
    }
  }

  Future<void> _persist(List<Expense> next) async {
    final encoded = jsonEncode(next.map((e) => e.toJson()).toList());
    final saved = _storageWriter != null
        ? await _storageWriter(encoded)
        : await (await SharedPreferences.getInstance()).setString(
            _storageKey,
            encoded,
          );
    if (!saved) {
      throw StateError('Failed to save expenses');
    }
  }

  Future<void> addExpense(Expense expense) async {
    final next = [expense, ..._expenses];
    await _persist(next);
    _expenses
      ..clear()
      ..addAll(next);
    _loaded = true;
    notifyListeners();
  }

  Future<void> deleteExpense(String id) async {
    final next = _expenses.where((e) => e.id != id).toList();
    await _persist(next);
    _expenses
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  String nextSerial({DateTime? now}) {
    final date = now ?? DateTime.now();
    final nextNumber = _expenses.length + 1;
    return 'EXP-${date.year}-${nextNumber.toString().padLeft(3, '0')}';
  }

  Money totalForDay(DateTime day) {
    return Money.sum(
      _expenses
          .where(
            (e) =>
                e.createdAt.year == day.year &&
                e.createdAt.month == day.month &&
                e.createdAt.day == day.day,
          )
          .map((e) => e.amountMoney),
    );
  }

  int countForDay(DateTime day) {
    return _expenses
        .where(
          (e) =>
              e.createdAt.year == day.year &&
              e.createdAt.month == day.month &&
              e.createdAt.day == day.day,
        )
        .length;
  }

  Money totalForMonth(DateTime month) {
    return Money.sum(
      _expenses
          .where(
            (e) =>
                e.createdAt.year == month.year &&
                e.createdAt.month == month.month,
          )
          .map((e) => e.amountMoney),
    );
  }

  Money totalInputVatForMonth(DateTime month) {
    return Money.sum(
      _expenses
          .where(
            (e) =>
                e.createdAt.year == month.year &&
                e.createdAt.month == month.month &&
                e.includesVat,
          )
          .map((e) => e.vatMoney),
    );
  }
}
