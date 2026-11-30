import 'package:arqamy/core/helpers/money.dart';
import 'package:arqamy/features/expensesscreen/data/models/expense.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';

/// Bottom sheet modal for recording a new expense entry.
class RecordExpenseSheet extends StatefulWidget {
  const RecordExpenseSheet({super.key, required this.serial});

  final String serial;

  static Future<Expense?> show(
    BuildContext context, {
    required String serial,
  }) {
    return showModalBottomSheet<Expense>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RecordExpenseSheet(serial: serial),
    );
  }

  @override
  State<RecordExpenseSheet> createState() => _RecordExpenseSheetState();
}

class _RecordExpenseSheetState extends State<RecordExpenseSheet> {
  static const _crimson = Color(0xFFD91E48);
  static const _emerald = Color(0xFF109868);

  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final _vendorController = TextEditingController();

  ExpenseCategory _category = ExpenseCategory.operational;
  ExpensePaymentMethod _paymentMethod = ExpensePaymentMethod.cash;
  bool _includesVat = true;

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _vendorController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final parsed = Money.tryParse(_amountController.text);
    if (parsed == null || parsed.minorUnits <= 0) return;

    final expense = Expense(
      id: Expense.generateId(),
      serial: widget.serial,
      title: _titleController.text.trim(),
      category: _category,
      amount: parsed.toDouble(),
      paymentMethod: _paymentMethod,
      vendor: _vendorController.text.trim(),
      includesVat: _includesVat,
      createdAt: DateTime.now(),
    );
    Navigator.of(context).pop(expense);
  }

  String _categoryLabel(ExpenseCategory category, S strings) {
    return switch (category) {
      ExpenseCategory.operational => strings.expense_category_operational,
      ExpenseCategory.utilities => strings.expense_category_utilities,
      ExpenseCategory.hospitality => strings.expense_category_hospitality,
    };
  }

  String _paymentLabel(ExpensePaymentMethod method, S strings) {
    return switch (method) {
      ExpensePaymentMethod.cash => strings.expense_payment_cash,
      ExpensePaymentMethod.card => strings.expense_payment_card,
      ExpensePaymentMethod.bankTransfer => strings.expense_payment_bank,
    };
  }

  InputDecoration _fieldDecoration(
    BuildContext context, {
    String? hintText,
  }) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InputDecoration(
      hintText: hintText,
      filled: true,
      fillColor: isDark
          ? colors.surfaceContainerHighest
          : const Color(0xFFF3F5F8),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      isDense: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: _crimson.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.add, color: _crimson),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.new_expense_entry,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            widget.serial,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: IconButton.styleFrom(
                        backgroundColor: colors.surfaceContainerHighest
                            .withValues(alpha: 0.6),
                      ),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  strings.expense_item_label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  key: const ValueKey('expense-title-field'),
                  controller: _titleController,
                  decoration: _fieldDecoration(
                    context,
                    hintText: strings.expense_item_hint,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return strings.expense_title_required;
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.expense_category_label,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<ExpenseCategory>(
                            initialValue: _category,
                            decoration: _fieldDecoration(context),
                            items: [
                              for (final cat in ExpenseCategory.values)
                                DropdownMenuItem(
                                  value: cat,
                                  child: Text(
                                    _categoryLabel(cat, strings),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _category = value);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.expense_amount_label,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            key: const ValueKey('expense-amount-field'),
                            controller: _amountController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            textAlign: TextAlign.center,
                            decoration: _fieldDecoration(
                              context,
                              hintText: '0.00',
                            ),
                            validator: (value) {
                              final parsed = Money.tryParse(value ?? '');
                              if (parsed == null || parsed.minorUnits <= 0) {
                                return strings.expense_amount_required;
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.expense_payment_label,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<ExpensePaymentMethod>(
                            initialValue: _paymentMethod,
                            decoration: _fieldDecoration(context),
                            items: [
                              for (final method in ExpensePaymentMethod.values)
                                DropdownMenuItem(
                                  value: method,
                                  child: Text(
                                    _paymentLabel(method, strings),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _paymentMethod = value);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.expense_vendor_label,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextFormField(
                            key: const ValueKey('expense-vendor-field'),
                            controller: _vendorController,
                            decoration: _fieldDecoration(
                              context,
                              hintText: strings.expense_vendor_hint,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _includesVat = !_includesVat),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colors.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: _includesVat,
                          activeColor: _emerald,
                          onChanged: (value) =>
                              setState(() => _includesVat = value ?? false),
                        ),
                        Expanded(
                          child: Text(
                            strings.expense_vat_checkbox,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: _emerald.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            strings.expense_tax_recovery_badge,
                            style: const TextStyle(
                              color: _emerald,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: FilledButton.icon(
                        key: const ValueKey('save-expense-button'),
                        onPressed: _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: _crimson,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.check, size: 18),
                        label: Text(
                          strings.save_expense_entry,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 1,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          backgroundColor: colors.surfaceContainerHighest
                              .withValues(alpha: 0.7),
                          foregroundColor: colors.onSurface,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(strings.cancel),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
