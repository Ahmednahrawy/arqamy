import 'package:arqamy/app/widgets/arqamy_app_bar.dart';
import 'package:arqamy/config/theme/colors.dart';
import 'package:arqamy/core/helpers/formatters.dart';
import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:arqamy/core/helpers/invoice_date_parser.dart';
import 'package:arqamy/core/helpers/money.dart';
import 'package:arqamy/features/drawer/ui/side_nav.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Financial and activity reports derived from saved invoices.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

enum _ReportPeriod { all, thisMonth, today }

class _ReportsScreenState extends State<ReportsScreen> {
  _ReportPeriod _period = _ReportPeriod.all;

  List<Invoice> _filterByPeriod(List<Invoice> invoices) {
    if (_period == _ReportPeriod.all) return invoices;
    final now = DateTime.now();
    return invoices.where((invoice) {
      final date = InvoiceDateParser.parseDate(invoice.formattedDate);
      if (date == null) return false;
      if (_period == _ReportPeriod.today) {
        return date.year == now.year &&
            date.month == now.month &&
            date.day == now.day;
      }
      return date.year == now.year && date.month == now.month;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = AppSemanticColors.of(context);

    return Scaffold(
      appBar: ArqamyAppBar(title: strings.reports),
      drawer: const SideNav(),
      body: SafeArea(
        child: Consumer<InvoiceProvider>(
          builder: (context, provider, _) {
            final invoices = _filterByPeriod(provider.invoices);

            var salesTotal = Money.zero;
            var purchasesTotal = Money.zero;
            var storageTotal = Money.zero;
            var paidTotal = Money.zero;
            var outstandingTotal = Money.zero;
            final customerTotals = <String, Money>{};
            final productWeights = <String, double>{};

            for (final invoice in invoices) {
              final total = Money.fromDouble(invoice.totalCost);
              final paid = Money.fromDouble(invoice.paid);
              final rest = Money.fromDouble(invoice.rest);

              switch (InvoiceAction.tryParse(invoice.invoiceAction)) {
                case InvoiceAction.sale:
                  salesTotal += total;
                case InvoiceAction.purchase:
                  purchasesTotal += total;
                case InvoiceAction.storage || InvoiceAction.manufacture:
                  storageTotal += total;
                case null:
                  break;
              }
              paidTotal += paid;
              outstandingTotal += rest;

              final name = invoice.customerName.trim();
              if (name.isNotEmpty) {
                customerTotals[name] =
                    (customerTotals[name] ?? Money.zero) + total;
              }

              for (final product in invoice.products) {
                productWeights[product.name] =
                    (productWeights[product.name] ?? 0) + product.netWeight;
              }
            }

            final topCustomers = customerTotals.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));
            final topProducts = productWeights.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(strings.reports_all_time),
                      selected: _period == _ReportPeriod.all,
                      onSelected: (_) =>
                          setState(() => _period = _ReportPeriod.all),
                    ),
                    ChoiceChip(
                      label: Text(strings.reports_this_month),
                      selected: _period == _ReportPeriod.thisMonth,
                      onSelected: (_) =>
                          setState(() => _period = _ReportPeriod.thisMonth),
                    ),
                    ChoiceChip(
                      label: Text(strings.reports_today),
                      selected: _period == _ReportPeriod.today,
                      onSelected: (_) =>
                          setState(() => _period = _ReportPeriod.today),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  strings.reports_overview,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                if (invoices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Column(
                      children: [
                        Icon(
                          Icons.bar_chart_outlined,
                          size: 48,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          strings.reports_no_data,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: _ReportMetricCard(
                          label: strings.reports_sales_total,
                          value: AppFormatters.currency(
                            salesTotal.toDouble(),
                            strings,
                          ),
                          color: colors.secondary,
                          icon: Icons.trending_up,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ReportMetricCard(
                          label: strings.reports_purchases_total,
                          value: AppFormatters.currency(
                            purchasesTotal.toDouble(),
                            strings,
                          ),
                          color: colors.primary,
                          icon: Icons.shopping_bag_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _ReportMetricCard(
                          label: strings.reports_collected,
                          value: AppFormatters.currency(
                            paidTotal.toDouble(),
                            strings,
                          ),
                          color: semanticColors.success,
                          icon: Icons.payments_outlined,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ReportMetricCard(
                          label: strings.reports_outstanding,
                          value: AppFormatters.currency(
                            outstandingTotal.toDouble(),
                            strings,
                          ),
                          color: semanticColors.warning,
                          icon: Icons.account_balance_wallet_outlined,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _ReportMetricCard(
                          label: strings.reports_storage_total,
                          value: AppFormatters.currency(
                            storageTotal.toDouble(),
                            strings,
                          ),
                          color: colors.tertiary,
                          icon: Icons.warehouse_outlined,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ReportMetricCard(
                          label: strings.reports_invoice_count,
                          value: '${invoices.length}',
                          color: colors.onSurface,
                          icon: Icons.receipt_long_outlined,
                        ),
                      ),
                    ],
                  ),
                  if (topCustomers.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text(
                      strings.reports_top_customers,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        children: [
                          for (final entry in topCustomers.take(5))
                            ListTile(
                              leading: CircleAvatar(
                                backgroundColor: colors.primaryContainer,
                                child: Icon(
                                  Icons.person_outline,
                                  color: colors.onPrimaryContainer,
                                ),
                              ),
                              title: Text(entry.key),
                              trailing: Text(
                                AppFormatters.currency(
                                  entry.value.toDouble(),
                                  strings,
                                ),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (topProducts.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text(
                      strings.reports_top_products,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        children: [
                          for (final entry in topProducts.take(5))
                            ListTile(
                              leading: CircleAvatar(
                                backgroundColor: colors.secondaryContainer,
                                child: Icon(
                                  Icons.inventory_2_outlined,
                                  color: colors.onSecondaryContainer,
                                ),
                              ),
                              title: Text(entry.key),
                              trailing: Text(
                                AppFormatters.weight(entry.value, strings),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ReportMetricCard extends StatelessWidget {
  const _ReportMetricCard({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 8),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
