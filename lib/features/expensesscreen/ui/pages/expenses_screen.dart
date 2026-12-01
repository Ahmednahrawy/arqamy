import 'package:arqamy/core/helpers/formatters.dart';
import 'package:arqamy/core/widgets/app_snack_bar.dart';
import 'package:arqamy/app/main_shell.dart';
import 'package:arqamy/features/drawer/ui/side_nav.dart';import 'package:arqamy/features/expensesscreen/data/models/expense.dart';
import 'package:arqamy/features/expensesscreen/providers/expenses_provider.dart';
import 'package:arqamy/features/expensesscreen/ui/widgets/record_expense_sheet.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Expenses & petty cash log screen with summary KPIs, category filters, and
/// modal expense recording.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

enum _ExpenseFilter { all, operational, utilities, hospitality }

class _ExpensesScreenState extends State<ExpensesScreen> {
  static const _navy = Color(0xFF0D2C4D);
  static const _crimson = Color(0xFFD91E48);
  static const _emerald = Color(0xFF159969);
  static const _amberText = Color(0xFFB45309);
  static const _amberBg = Color(0xFFFFFBEB);
  static const _amberBorder = Color(0xFFFDE68A);

  final TextEditingController _searchController = TextEditingController();
  ExpensesProvider? _fallbackProvider;
  String _searchQuery = '';
  _ExpenseFilter _filter = _ExpenseFilter.all;

  ExpensesProvider _resolveProvider(BuildContext context, {bool listen = false}) {
    final provided = listen
        ? context.watch<ExpensesProvider?>()
        : context.read<ExpensesProvider?>();
    if (provided != null) return provided;
    return _fallbackProvider ??= ExpensesProvider();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = _resolveProvider(context);
      if (!provider.isLoaded) {
        provider.loadExpenses();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _fallbackProvider?.dispose();
    super.dispose();
  }

  Future<void> _openRecordExpense() async {
    final provider = _resolveProvider(context);
    final strings = S.of(context);
    final expense = await RecordExpenseSheet.show(
      context,
      serial: provider.nextSerial(),
    );
    if (expense == null || !mounted) return;

    await provider.addExpense(expense);
    if (!mounted) return;
    showAppSnackBar(context, strings.expense_saved);
  }

  Future<void> _confirmDelete(Expense expense) async {
    final strings = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.confirm_delete),
        content: Text(strings.expense_delete_confirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _resolveProvider(context).deleteExpense(expense.id);
    if (!mounted) return;
    showAppSnackBar(context, strings.expense_deleted);
  }

  List<Expense> _filteredExpenses(List<Expense> all) {
    final query = _searchQuery.trim().toLowerCase();
    return all.where((expense) {
      final matchesCategory = switch (_filter) {
        _ExpenseFilter.all => true,
        _ExpenseFilter.operational =>
          expense.category == ExpenseCategory.operational,
        _ExpenseFilter.utilities =>
          expense.category == ExpenseCategory.utilities,
        _ExpenseFilter.hospitality =>
          expense.category == ExpenseCategory.hospitality,
      };
      if (!matchesCategory) return false;
      if (query.isEmpty) return true;
      return expense.title.toLowerCase().contains(query) ||
          expense.vendor.toLowerCase().contains(query) ||
          expense.serial.toLowerCase().contains(query);
    }).toList();
  }

  String _formatWhen(DateTime dateTime, S strings, String locale) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dateTime.year, dateTime.month, dateTime.day);
    final timeText = intl.DateFormat.jm(locale).format(dateTime);
    if (target == today) {
      return '${strings.today} • $timeText';
    }
    if (target == today.subtract(const Duration(days: 1))) {
      return '${strings.yesterday} • $timeText';
    }
    final dateText = intl.DateFormat.yMMMd(locale).format(dateTime);
    return '$dateText • $timeText';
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

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final locale = Localizations.localeOf(context).languageCode;
    final now = DateTime.now();

    return Scaffold(
      drawer: MainShell.isRoot(context) ? const SideNav() : null,
      body: Column(
        children: [
          Container(
            color: _navy,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Row(
                  children: [
                    Builder(
                      builder: (scaffoldContext) => IconButton(
                        onPressed: () =>
                            Scaffold.of(scaffoldContext).openDrawer(),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.menu, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.expenses_title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            strings.expenses_subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.78),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      key: const ValueKey('header-record-expense-button'),
                      onPressed: _openRecordExpense,
                      style: FilledButton.styleFrom(
                        backgroundColor: _emerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(
                        strings.record_expense,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: Builder(
              builder: (context) {
                final provider = _resolveProvider(context, listen: true);
                final allExpenses = provider.expenses;
                final filtered = _filteredExpenses(allExpenses);
                final todayTotal = provider.totalForDay(now);
                final todayCount = provider.countForDay(now);
                final monthTotal = provider.totalForMonth(now);
                final monthVat = provider.totalInputVatForMonth(now);

                final operationalCount = allExpenses
                    .where((e) => e.category == ExpenseCategory.operational)
                    .length;
                final utilitiesCount = allExpenses
                    .where((e) => e.category == ExpenseCategory.utilities)
                    .length;
                final hospitalityCount = allExpenses
                    .where((e) => e.category == ExpenseCategory.hospitality)
                    .length;

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _SummaryMetricTile(
                            label: strings.expenses_today,
                            value: AppFormatters.currency(
                              todayTotal.toDouble(),
                              strings,
                            ),
                            subtitle:
                                '$todayCount ${strings.expenses_recorded_ops}',
                            valueColor: _crimson,
                            backgroundColor: colors.surface,
                            borderColor: colors.outlineVariant.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SummaryMetricTile(
                            label: strings.expenses_month,
                            value: AppFormatters.currency(
                              monthTotal.toDouble(),
                              strings,
                            ),
                            subtitle: strings.reports_this_month,
                            valueColor: colors.onSurface,
                            backgroundColor: colors.surface,
                            borderColor: colors.outlineVariant.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SummaryMetricTile(
                            label: strings.expenses_input_vat,
                            value: AppFormatters.currency(
                              monthVat.toDouble(),
                              strings,
                            ),
                            subtitle: strings.expenses_vat_recoverable,
                            valueColor: isDark
                                ? const Color(0xFFFCD34D)
                                : _amberText,
                            subtitleColor: isDark
                                ? const Color(0xFFFCD34D)
                                : _amberText,
                            backgroundColor: isDark
                                ? colors.surfaceContainerHighest
                                : _amberBg,
                            borderColor: isDark
                                ? colors.outlineVariant
                                : _amberBorder,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: (value) =>
                                setState(() => _searchQuery = value),
                            decoration: InputDecoration(
                              hintText: strings.expenses_search_hint,
                              filled: true,
                              fillColor: colors.surface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: colors.outlineVariant.withValues(
                                    alpha: 0.5,
                                  ),
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide(
                                  color: colors.outlineVariant.withValues(
                                    alpha: 0.5,
                                  ),
                                ),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              isDense: true,
                              suffixIcon: _searchQuery.isEmpty
                                  ? null
                                  : IconButton(
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _searchQuery = '');
                                      },
                                      icon: const Icon(Icons.close, size: 18),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          key: const ValueKey('body-record-expense-button'),
                          onPressed: _openRecordExpense,
                          style: FilledButton.styleFrom(
                            backgroundColor: _crimson,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(
                            strings.record_expense,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 38,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _CategoryFilterChip(
                            label:
                                '${strings.allInvoicesFilter} (${allExpenses.length})',
                            selected: _filter == _ExpenseFilter.all,
                            onTap: () =>
                                setState(() => _filter = _ExpenseFilter.all),
                          ),
                          const SizedBox(width: 8),
                          _CategoryFilterChip(
                            label:
                                '${strings.expense_category_operational} ($operationalCount)',
                            selected: _filter == _ExpenseFilter.operational,
                            onTap: () => setState(
                              () => _filter = _ExpenseFilter.operational,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _CategoryFilterChip(
                            label:
                                '${strings.expense_category_utilities} ($utilitiesCount)',
                            selected: _filter == _ExpenseFilter.utilities,
                            onTap: () => setState(
                              () => _filter = _ExpenseFilter.utilities,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _CategoryFilterChip(
                            label:
                                '${strings.expense_category_hospitality} ($hospitalityCount)',
                            selected: _filter == _ExpenseFilter.hospitality,
                            onTap: () => setState(
                              () => _filter = _ExpenseFilter.hospitality,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (filtered.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Column(
                          children: [
                            Icon(
                              Icons.payments_outlined,
                              size: 48,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              allExpenses.isEmpty
                                  ? strings.expenses_empty
                                  : strings.no_results_found,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    else
                      for (final expense in filtered) ...[
                        _ExpenseCard(
                          expense: expense,
                          categoryLabel: _categoryLabel(
                            expense.category,
                            strings,
                          ),
                          paymentLabel: _paymentLabel(
                            expense.paymentMethod,
                            strings,
                          ),
                          whenLabel: _formatWhen(
                            expense.createdAt,
                            strings,
                            locale,
                          ),
                          onDelete: () => _confirmDelete(expense),
                        ),
                        const SizedBox(height: 10),
                      ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetricTile extends StatelessWidget {
  const _SummaryMetricTile({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.valueColor,
    required this.backgroundColor,
    required this.borderColor,
    this.subtitleColor,
  });

  final String label;
  final String value;
  final String subtitle;
  final Color valueColor;
  final Color? subtitleColor;
  final Color backgroundColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontSize: 11,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: theme.textTheme.titleSmall?.copyWith(
                color: valueColor,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: subtitleColor ?? colors.onSurfaceVariant,
              fontSize: 10,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _CategoryFilterChip extends StatelessWidget {
  const _CategoryFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const navy = Color(0xFF0D2C4D);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? navy : colors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? navy
                : colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : colors.onSurfaceVariant,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({
    required this.expense,
    required this.categoryLabel,
    required this.paymentLabel,
    required this.whenLabel,
    required this.onDelete,
  });

  final Expense expense;
  final String categoryLabel;
  final String paymentLabel;
  final String whenLabel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strings = S.of(context);

    const crimson = Color(0xFFD91E48);
    const emerald = Color(0xFF159969);

    final (IconData icon, Color iconColor) = switch (expense.category) {
      ExpenseCategory.operational => (Icons.inventory_2_outlined, crimson),
      ExpenseCategory.utilities => (Icons.bolt, const Color(0xFF0284C7)),
      ExpenseCategory.hospitality => (
        Icons.auto_awesome_outlined,
        const Color(0xFFD97706),
      ),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            expense.title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: iconColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            categoryLabel,
                            style: TextStyle(
                              color: iconColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      expense.vendor.isEmpty
                          ? '#${expense.serial}'
                          : '#${expense.serial} • ${expense.vendor}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    AppFormatters.currency(expense.amount, strings),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: crimson,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    paymentLabel,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                whenLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
              const Spacer(),
              if (expense.includesVat)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: emerald.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    strings.expense_vat_included_badge,
                    style: const TextStyle(
                      color: emerald,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else if (expense.category == ExpenseCategory.hospitality)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest.withValues(
                      alpha: 0.7,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    strings.expense_petty_cash_badge,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: onDelete,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
