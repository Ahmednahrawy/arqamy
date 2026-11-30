import 'package:arqamy/config/theme/colors.dart';
import 'package:arqamy/core/helpers/formatters.dart';
import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:arqamy/core/helpers/invoice_action_l10n.dart';
import 'package:arqamy/core/helpers/invoice_date_parser.dart';
import 'package:arqamy/core/helpers/money.dart';
import 'package:arqamy/core/widgets/app_snack_bar.dart';
import 'package:arqamy/features/customerscreen/ui/widgets/edit_invoice_dialog.dart';
import 'package:arqamy/features/customerscreen/ui/widgets/invoice_detail_dialog.dart';
import 'package:arqamy/features/drawer/ui/side_nav.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Chronological log of all saved invoices across every customer.
class InvoiceHistoryScreen extends StatefulWidget {
  const InvoiceHistoryScreen({super.key});

  @override
  State<InvoiceHistoryScreen> createState() => _InvoiceHistoryScreenState();
}

enum _HistoryActionFilter { all, sale, purchase, storage, manufacture }

class _InvoiceHistoryScreenState extends State<InvoiceHistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  _HistoryActionFilter _actionFilter = _HistoryActionFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Invoice> _filteredInvoices(List<Invoice> source) {
    final query = _searchQuery.trim().toLowerCase();
    final filtered = source.where((invoice) {
      if (_actionFilter != _HistoryActionFilter.all) {
        final parsed = InvoiceAction.tryParse(invoice.invoiceAction);
        final matches = switch (_actionFilter) {
          _HistoryActionFilter.all => true,
          _HistoryActionFilter.sale => parsed == InvoiceAction.sale,
          _HistoryActionFilter.purchase => parsed == InvoiceAction.purchase,
          _HistoryActionFilter.storage => parsed == InvoiceAction.storage,
          _HistoryActionFilter.manufacture =>
            parsed == InvoiceAction.manufacture,
        };
        if (!matches) return false;
      }

      if (query.isEmpty) return true;
      return invoice.customerName.toLowerCase().contains(query) ||
          invoice.invoiceSerial.toLowerCase().contains(query);
    }).toList();

    // Show newest invoices first using parsed date when available.
    filtered.sort((a, b) {
      final dateA = InvoiceDateParser.parseDate(a.formattedDate);
      final dateB = InvoiceDateParser.parseDate(b.formattedDate);
      if (dateA != null && dateB != null) {
        final cmp = dateB.compareTo(dateA);
        if (cmp != 0) return cmp;
      } else if (dateB != null) {
        return 1;
      } else if (dateA != null) {
        return -1;
      }
      return b.invoiceSerial.compareTo(a.invoiceSerial);
    });
    return filtered;
  }

  Future<void> _openInvoice(Invoice invoice) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => InvoiceDetailDialog(
        invoice: invoice,
        onEdit: () async {
          Navigator.of(dialogContext).pop();
          await showDialog<void>(
            context: context,
            builder: (_) => EditInvoiceDialog(invoice: invoice),
          );
        },
        onDelete: () async {
          Navigator.of(dialogContext).pop();
          await _confirmDelete(invoice);
        },
      ),
    );
  }

  Future<void> _confirmDelete(Invoice invoice) async {
    final strings = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.confirm_delete),
        content: Text(strings.confirm_delete_invoice),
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

    try {
      await context.read<InvoiceProvider>().deleteInvoice(invoice.id);
      if (!mounted) return;
      showAppSnackBar(context, strings.delete_saved_invoice);
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        '${strings.could_not_delete_invoice}: $error',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticColors = AppSemanticColors.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(strings.history)),
      drawer: const SideNav(),
      body: SafeArea(
        child: Consumer<InvoiceProvider>(
          builder: (context, provider, _) {
            final invoices = _filteredInvoices(provider.invoices);

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _searchQuery = value),
                    decoration: InputDecoration(
                      hintText: strings.history_search_hint,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(Icons.close),
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      _FilterChipItem(
                        label: strings.allInvoicesFilter,
                        selected: _actionFilter == _HistoryActionFilter.all,
                        onSelected: () => setState(
                          () => _actionFilter = _HistoryActionFilter.all,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipItem(
                        label: strings.sale,
                        selected: _actionFilter == _HistoryActionFilter.sale,
                        onSelected: () => setState(
                          () => _actionFilter = _HistoryActionFilter.sale,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipItem(
                        label: strings.purchase,
                        selected:
                            _actionFilter == _HistoryActionFilter.purchase,
                        onSelected: () => setState(
                          () => _actionFilter = _HistoryActionFilter.purchase,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipItem(
                        label: strings.storage,
                        selected: _actionFilter == _HistoryActionFilter.storage,
                        onSelected: () => setState(
                          () => _actionFilter = _HistoryActionFilter.storage,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipItem(
                        label: strings.manufacture,
                        selected:
                            _actionFilter == _HistoryActionFilter.manufacture,
                        onSelected: () => setState(
                          () =>
                              _actionFilter = _HistoryActionFilter.manufacture,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: invoices.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.history_outlined,
                                  size: 48,
                                  color: colors.onSurfaceVariant,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  provider.invoices.isEmpty
                                      ? strings.history_empty
                                      : strings.no_results_found,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                          itemCount: invoices.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final invoice = invoices[index];
                            final action = InvoiceAction.tryParse(
                              invoice.invoiceAction,
                            );
                            final actionColor = switch (action) {
                              InvoiceAction.purchase => colors.primary,
                              InvoiceAction.sale => colors.secondary,
                              InvoiceAction.storage ||
                              InvoiceAction.manufacture => colors.tertiary,
                              null => colors.onSurfaceVariant,
                            };
                            final restMoney = Money.fromDouble(invoice.rest);
                            final statusColor = restMoney.isZero
                                ? semanticColors.success
                                : semanticColors.warning;

                            return Card(
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: colors.outlineVariant.withValues(
                                    alpha: 0.5,
                                  ),
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => _openInvoice(invoice),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              invoice.customerName,
                                              style: theme.textTheme.titleMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: actionColor.withValues(
                                                alpha: 0.12,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child: Text(
                                              InvoiceActionL10n.label(
                                                invoice.invoiceAction,
                                                strings,
                                              ),
                                              style: TextStyle(
                                                color: actionColor,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '${invoice.formattedDate} • ${invoice.formattedTime} • #${invoice.invoiceSerial}',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            '${strings.total}: ${AppFormatters.currency(invoice.totalCost, strings)}',
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          Text(
                                            '${strings.remaining}: ${AppFormatters.currency(invoice.rest, strings)}',
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  color: statusColor,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}
