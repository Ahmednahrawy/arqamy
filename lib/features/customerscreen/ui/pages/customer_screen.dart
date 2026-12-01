import 'package:arqamy/app/main_shell.dart';
import 'package:arqamy/app/widgets/arqamy_app_bar.dart';import 'package:arqamy/config/theme/colors.dart';
import 'package:arqamy/core/helpers/formatters.dart';
import 'package:arqamy/core/helpers/invoice_action.dart';
import 'package:arqamy/core/helpers/invoice_date_parser.dart';
import 'package:arqamy/core/helpers/money.dart';
import 'package:arqamy/core/services/invoice_service.dart';
import 'package:arqamy/core/services/invoice_excel_export_service.dart';
import 'package:arqamy/features/customerscreen/ui/widgets/edit_invoice_dialog.dart';
import 'package:arqamy/features/customerscreen/ui/widgets/invoice_detail_dialog.dart';
import 'package:arqamy/features/drawer/ui/side_nav.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/core/widgets/app_snack_bar.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:arqamy/features/orderscreen/ui/widgets/customer_name.dart';
import 'package:provider/provider.dart';

class CustomerScreen extends StatefulWidget {
  const CustomerScreen({super.key});

  @override
  State<CustomerScreen> createState() => _CustomerScreenState();
}

enum _InvoiceActionFilter { all, purchase, sale, storage, manufacture }

enum _PaymentStatusFilter { all, paid, partiallyPaid, unpaid }

enum _InvoicePaymentStatus { paid, partiallyPaid, unpaid }

class _CustomerScreenState extends State<CustomerScreen> {
  String? _customerName;
  List<Invoice> _allInvoices = [];
  List<Invoice> _customerInvoices = [];
  InvoiceProvider? _invoiceProvider;
  final TextEditingController _invoiceSearchController =
      TextEditingController();
  String _invoiceSearchQuery = '';
  _InvoiceActionFilter _actionFilter = _InvoiceActionFilter.all;
  _PaymentStatusFilter _paymentStatusFilter = _PaymentStatusFilter.all;
  DateTimeRange? _invoiceDateRange;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.read<InvoiceProvider>();
    if (identical(provider, _invoiceProvider)) return;

    _invoiceProvider?.removeListener(_handleInvoiceProviderChange);
    _invoiceProvider = provider..addListener(_handleInvoiceProviderChange);
    _allInvoices = provider.invoices;
    _customerInvoices = _getCustomerInvoices(provider);
  }

  @override
  void dispose() {
    _invoiceProvider?.removeListener(_handleInvoiceProviderChange);
    _invoiceSearchController.dispose();
    super.dispose();
  }

  List<Invoice> _getCustomerInvoices(InvoiceProvider provider) {
    final customerName = _customerName;
    return customerName != null && customerName.isNotEmpty
        ? provider.getInvoicesByCustomer(customerName)
        : <Invoice>[];
  }

  void _handleInvoiceProviderChange() {
    final provider = _invoiceProvider;
    if (!mounted || provider == null) return;

    final allInvoices = provider.invoices;
    final invoices = _getCustomerInvoices(provider);
    if (listEquals(_allInvoices, allInvoices) &&
        listEquals(_customerInvoices, invoices)) {
      return;
    }

    setState(() {
      _allInvoices = allInvoices;
      _customerInvoices = invoices;
    });
  }

  Future<void> _loadInvoices({required String errorMessage}) async {
    try {
      await context.read<InvoiceProvider>().loadInvoices();
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(context, '$errorMessage: $error', isError: true);
    }
  }

  void _handleCustomerSelection(String? customerName) {
    final provider = context.read<InvoiceProvider>();
    setState(() {
      _customerName = customerName;
      _invoiceSearchController.clear();
      _invoiceSearchQuery = '';
      _actionFilter = _InvoiceActionFilter.all;
      _paymentStatusFilter = _PaymentStatusFilter.all;
      _invoiceDateRange = null;
      _allInvoices = provider.invoices;
      _customerInvoices = _getCustomerInvoices(provider);
    });
  }

  List<Invoice> _filterInvoices(List<Invoice> invoices) {
    final query = _normalizeSearchText(_invoiceSearchQuery);
    return invoices.where((invoice) {
      if (query.isNotEmpty && !_matchesInvoiceSearch(invoice, query)) {
        return false;
      }
      if (!_matchesActionFilter(invoice)) return false;
      if (!_matchesPaymentStatusFilter(invoice)) return false;
      return _matchesDateRange(invoice);
    }).toList();
  }

  List<Invoice> _sortInvoices(List<Invoice> invoices) {
    final indexedInvoices = invoices.indexed
        .map(
          (entry) => (
            invoice: entry.$2,
            sourceIndex: entry.$1,
            dateTime: InvoiceDateParser.parseDateTime(
              entry.$2.formattedDate,
              entry.$2.formattedTime,
            ),
          ),
        )
        .toList();
    indexedInvoices.sort((first, second) {
      final firstDateTime = first.dateTime;
      final secondDateTime = second.dateTime;
      if (firstDateTime == null && secondDateTime == null) {
        return first.sourceIndex.compareTo(second.sourceIndex);
      }
      if (firstDateTime == null) return 1;
      if (secondDateTime == null) return -1;
      final dateOrder = secondDateTime.compareTo(firstDateTime);
      return dateOrder != 0
          ? dateOrder
          : first.sourceIndex.compareTo(second.sourceIndex);
    });
    return indexedInvoices.map((entry) => entry.invoice).toList();
  }

  bool _matchesDateRange(Invoice invoice) {
    final dateRange = _invoiceDateRange;
    if (dateRange == null) return true;

    final invoiceDate = InvoiceDateParser.parseDateTime(
      invoice.formattedDate,
      invoice.formattedTime,
    );
    if (invoiceDate == null) return false;

    final invoiceDay = DateUtils.dateOnly(invoiceDate.toLocal());
    final startDay = DateUtils.dateOnly(dateRange.start);
    final endDay = DateUtils.dateOnly(dateRange.end);
    return !invoiceDay.isBefore(startDay) && !invoiceDay.isAfter(endDay);
  }

  bool _matchesInvoiceSearch(Invoice invoice, String query) {
    if (_normalizeSearchText(invoice.invoiceSerial).contains(query)) {
      return true;
    }
    if (invoice.products.any(
      (product) => _normalizeSearchText(product.name).contains(query),
    )) {
      return true;
    }
    return (_customerName == null || _customerName!.isEmpty) &&
        _normalizeSearchText(invoice.customerName).contains(query);
  }

  bool _matchesActionFilter(Invoice invoice) {
    final action = InvoiceAction.tryParse(invoice.invoiceAction);
    return switch (_actionFilter) {
      _InvoiceActionFilter.all => true,
      _InvoiceActionFilter.purchase => action == InvoiceAction.purchase,
      _InvoiceActionFilter.sale => action == InvoiceAction.sale,
      // Manufacture shares the storage ledger: it never changes stock or the
      // customer balance, and it is already counted in the storage summary.
      _InvoiceActionFilter.storage =>
        action == InvoiceAction.storage || action == InvoiceAction.manufacture,
      _InvoiceActionFilter.manufacture => action == InvoiceAction.manufacture,
    };
  }

  bool _matchesPaymentStatusFilter(Invoice invoice) {
    final status = _invoicePaymentStatus(invoice);
    return switch (_paymentStatusFilter) {
      _PaymentStatusFilter.all => true,
      _PaymentStatusFilter.paid => status == _InvoicePaymentStatus.paid,
      _PaymentStatusFilter.partiallyPaid =>
        status == _InvoicePaymentStatus.partiallyPaid,
      _PaymentStatusFilter.unpaid => status == _InvoicePaymentStatus.unpaid,
    };
  }

  _InvoicePaymentStatus? _invoicePaymentStatus(Invoice invoice) {
    if (invoice.rest <= 0) return _InvoicePaymentStatus.paid;
    if (invoice.rest > 0 && invoice.paid > 0) {
      return _InvoicePaymentStatus.partiallyPaid;
    }
    if (invoice.rest > 0 && invoice.paid <= 0) {
      return _InvoicePaymentStatus.unpaid;
    }
    return null;
  }

  bool get _hasActiveFilters =>
      _actionFilter != _InvoiceActionFilter.all ||
      _paymentStatusFilter != _PaymentStatusFilter.all ||
      _invoiceDateRange != null;

  Widget _buildInvoiceFilters(
    S strings, {
    required _InvoiceActionFilter actionFilterValue,
    required _PaymentStatusFilter paymentStatusFilterValue,
    required DateTimeRange? invoiceDateRangeValue,
    required ValueChanged<_InvoiceActionFilter> onActionFilterChanged,
    required ValueChanged<_PaymentStatusFilter> onPaymentStatusFilterChanged,
    required ValueChanged<DateTimeRange?> onInvoiceDateRangeChanged,
  }) {
    final actionFilter = DropdownButtonFormField<_InvoiceActionFilter>(
      key: const ValueKey('invoice-action-filter'),
      initialValue: actionFilterValue,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: strings.invoiceActionFilter,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      selectedItemBuilder: (context) => _InvoiceActionFilter.values
          .map(
            (filter) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                _actionLabel(filter, strings),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      items: _InvoiceActionFilter.values
          .map(
            (filter) => DropdownMenuItem(
              value: filter,
              child: Text(_actionLabel(filter, strings)),
            ),
          )
          .toList(),
      onChanged: (filter) {
        if (filter == null) return;
        onActionFilterChanged(filter);
      },
    );
    final paymentFilter = DropdownButtonFormField<_PaymentStatusFilter>(
      key: const ValueKey('invoice-payment-status-filter'),
      initialValue: paymentStatusFilterValue,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: strings.paymentStatusFilter,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      selectedItemBuilder: (context) => _PaymentStatusFilter.values
          .map(
            (filter) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                _paymentStatusLabel(filter, strings),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      items: _PaymentStatusFilter.values
          .map(
            (filter) => DropdownMenuItem(
              value: filter,
              child: Text(_paymentStatusLabel(filter, strings)),
            ),
          )
          .toList(),
      onChanged: (filter) {
        if (filter == null) return;
        onPaymentStatusFilterChanged(filter);
      },
    );

    final dateRangeButton = OutlinedButton.icon(
      key: const ValueKey('invoice-date-range-filter'),
      onPressed: () async {
        final selectedRange = await showDateRangePicker(
          context: context,
          firstDate: DateTime(1900),
          lastDate: DateTime(2200),
          initialDateRange: invoiceDateRangeValue,
        );
        if (selectedRange == null) return;
        onInvoiceDateRangeChanged(
          DateTimeRange(
            start: DateUtils.dateOnly(selectedRange.start),
            end: DateUtils.dateOnly(selectedRange.end),
          ),
        );
      },
      icon: const Icon(Icons.date_range),
      label: Text(
        invoiceDateRangeValue == null
            ? strings.selectDateRange
            : '${MaterialLocalizations.of(context).formatMediumDate(invoiceDateRangeValue.start)}'
                  ' – '
                  '${MaterialLocalizations.of(context).formatMediumDate(invoiceDateRangeValue.end)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        actionFilter,
        const SizedBox(height: 8),
        paymentFilter,
        const SizedBox(height: 8),
        Text(strings.dateRangeFilter),
        const SizedBox(height: 4),
        dateRangeButton,
        if (invoiceDateRangeValue != null)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: const ValueKey('clear-invoice-date-range'),
              onPressed: () => onInvoiceDateRangeChanged(null),
              icon: const Icon(Icons.clear, size: 18),
              label: Text(strings.clearDateFilter),
            ),
          ),
      ],
    );
  }

  String _actionLabel(_InvoiceActionFilter filter, S strings) =>
      switch (filter) {
        _InvoiceActionFilter.all => strings.allInvoicesFilter,
        _InvoiceActionFilter.purchase => strings.purchase,
        _InvoiceActionFilter.sale => strings.sale,
        _InvoiceActionFilter.storage => strings.storage,
        _InvoiceActionFilter.manufacture => strings.manufacture,
      };

  String _paymentStatusLabel(_PaymentStatusFilter filter, S strings) =>
      switch (filter) {
        _PaymentStatusFilter.all => strings.allInvoicesFilter,
        _PaymentStatusFilter.paid => strings.paidStatus,
        _PaymentStatusFilter.partiallyPaid => strings.partiallyPaidStatus,
        _PaymentStatusFilter.unpaid => strings.unpaidStatus,
      };

  Future<void> _showInvoiceFilters(S strings) async {
    var actionFilter = _actionFilter;
    var paymentStatusFilter = _paymentStatusFilter;
    var invoiceDateRange = _invoiceDateRange;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(strings.invoiceFilters),
          content: SizedBox(
            width: 360,
            child: _buildInvoiceFilters(
              strings,
              actionFilterValue: actionFilter,
              paymentStatusFilterValue: paymentStatusFilter,
              invoiceDateRangeValue: invoiceDateRange,
              onActionFilterChanged: (filter) {
                setDialogState(() => actionFilter = filter);
              },
              onPaymentStatusFilterChanged: (filter) {
                setDialogState(() => paymentStatusFilter = filter);
              },
              onInvoiceDateRangeChanged: (dateRange) {
                setDialogState(() => invoiceDateRange = dateRange);
              },
            ),
          ),
          actions: [
            if (actionFilter != _InvoiceActionFilter.all ||
                paymentStatusFilter != _PaymentStatusFilter.all ||
                invoiceDateRange != null)
              TextButton(
                key: const ValueKey('reset-invoice-filters'),
                onPressed: () {
                  setDialogState(() {
                    actionFilter = _InvoiceActionFilter.all;
                    paymentStatusFilter = _PaymentStatusFilter.all;
                    invoiceDateRange = null;
                  });
                },
                child: Text(strings.resetInvoiceFilters),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(strings.cancel),
            ),
            FilledButton(
              key: const ValueKey('apply-invoice-filters'),
              onPressed: () {
                setState(() {
                  _actionFilter = actionFilter;
                  _paymentStatusFilter = paymentStatusFilter;
                  _invoiceDateRange = invoiceDateRange;
                });
                Navigator.pop(dialogContext);
              },
              child: Text(strings.applyFilters),
            ),
          ],
        ),
      ),
    );
  }

  String _normalizeSearchText(String value) =>
      value.trim().split(RegExp(r'\s+')).join(' ').toLowerCase();

  void _handleInvoiceSearchChanged(String query) {
    setState(() {
      _invoiceSearchQuery = query;
    });
  }

  void _clearInvoiceSearch() {
    _invoiceSearchController.clear();
    _handleInvoiceSearchChanged('');
  }

  void _loadCustomerInvoices(String customerName) {
    final provider = context.read<InvoiceProvider>();
    final invoices = provider.getInvoicesByCustomer(customerName);
    if (listEquals(_customerInvoices, invoices)) return;

    setState(() {
      _customerInvoices = invoices;
    });
  }

  void _showInvoiceDetails(Invoice invoice) {
    showDialog(
      context: context,
      builder: (context) => InvoiceDetailDialog(
        invoice: invoice,
        onEdit: () {
          Navigator.pop(context);
          _editInvoice(invoice);
        },
        onDelete: () {
          Navigator.pop(context);
          _deleteInvoice(invoice.id);
        },
      ),
    );
  }

  void _editInvoice(Invoice invoice) async {
    final strings = S.of(context);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => EditInvoiceDialog(invoice: invoice),
    );

    if (result == true && _customerName != null) {
      // Reload invoices after edit
      await _loadInvoices(errorMessage: strings.invoice_saved_reload_failed);
      if (!mounted) return;
      _loadCustomerInvoices(_customerName!);
    }
  }

  void _deleteInvoice(String invoiceId) {
    final provider = context.read<InvoiceProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final colors = Theme.of(context).colorScheme;
    final semanticColors = AppSemanticColors.of(context);
    final strings = S.of(context);
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        title: Row(
          children: [
            Icon(Icons.warning, color: semanticColors.warning),
            const SizedBox(width: 8),
            Text(strings.confirm_delete),
          ],
        ),
        content: Text(strings.confirm_delete_invoice),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(strings.cancel),
          ),
          ElevatedButton(
            onPressed: () async {
              try {
                await provider.deleteInvoice(invoiceId);
              } catch (error) {
                showAppSnackBarOn(
                  messenger,
                  '${strings.could_not_delete_invoice}: $error',
                  isError: true,
                );
                return;
              }

              if (!dialogContext.mounted || !mounted) return;
              if (_customerName != null) {
                _loadCustomerInvoices(_customerName!);
              }
              Navigator.pop(dialogContext);
            },
            child: Text(strings.delete, style: TextStyle(color: colors.error)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strings = S.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final hasSelectedCustomer =
        _customerName != null && _customerName!.isNotEmpty;
    final invoices = hasSelectedCustomer
        ? _customerInvoices
        : _allInvoices.reversed.toList();
    final visibleInvoices = _filterInvoices(_sortInvoices(invoices));
    final hasInvoiceSearchQuery = _normalizeSearchText(
      _invoiceSearchQuery,
    ).isNotEmpty;
    final hasActiveFilters = _hasActiveFilters;
    final balance = InvoiceProvider.calculateCustomerBalance(_customerInvoices);
    final purchaseBalance = Money.sum(
      _customerInvoices
          .where(
            (invoice) =>
                InvoiceAction.tryParse(invoice.invoiceAction) ==
                InvoiceAction.purchase,
          )
          .map((invoice) => Money.fromDouble(invoice.rest)),
    ).toDouble();
    final salesBalance = Money.sum(
      _customerInvoices
          .where(
            (invoice) =>
                InvoiceAction.tryParse(invoice.invoiceAction) ==
                InvoiceAction.sale,
          )
          .map((invoice) => Money.fromDouble(invoice.rest)),
    ).toDouble();
    final storageInvoices = _customerInvoices.where(
      (invoice) =>
          InvoiceAction.tryParse(invoice.invoiceAction) ==
              InvoiceAction.storage ||
          InvoiceAction.tryParse(invoice.invoiceAction) ==
              InvoiceAction.manufacture,
    );
    final storageValue = Money.sum(
      storageInvoices.map((invoice) => Money.fromDouble(invoice.totalCost)),
    ).toDouble();
    final storageNetWeight = storageInvoices.fold<double>(
      0,
      (sum, invoice) =>
          sum +
          invoice.products.fold<double>(
            0,
            (weight, product) => weight + product.netWeight,
          ),
    );
    final storageInvoiceCount = storageInvoices.length;

    return Directionality(
      textDirection: Directionality.of(context),
      child: Scaffold(
        appBar: ArqamyAppBar(title: strings.customers_and_suppliers),
        drawer: MainShell.isRoot(context) ? const SideNav() : null,
        body: SafeArea(
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 8),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(color: colors.outlineVariant),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: CustomerNameAutoComplete(
                          onCustomerSelected: _handleCustomerSelection,
                        ),
                      ),
                    ),
                    if (hasSelectedCustomer)
                      _buildCustomerSummary(
                        customerName: _customerName!,
                        invoiceCount: _customerInvoices.length,
                        balance: balance,
                        purchaseBalance: purchaseBalance,
                        salesBalance: salesBalance,
                        storageValue: storageValue,
                        storageNetWeight: storageNetWeight,
                        storageInvoiceCount: storageInvoiceCount,
                      ),
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        4,
                        18,
                        4,
                        8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              hasSelectedCustomer
                                  ? strings.invoice_history
                                  : strings.recentInvoices,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          Text(
                            AppFormatters.invoiceCount(
                              visibleInvoices.length,
                              strings,
                              locale,
                            ),
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('customer-invoice-search'),
                              controller: _invoiceSearchController,
                              onChanged: _handleInvoiceSearchChanged,
                              textInputAction: TextInputAction.search,
                              decoration: InputDecoration(
                                hintText: hasSelectedCustomer
                                    ? strings.customerInvoiceSearchHint
                                    : strings.allInvoicesSearchHint,
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: _invoiceSearchQuery.isEmpty
                                    ? null
                                    : IconButton(
                                        key: const ValueKey(
                                          'clear-invoice-search',
                                        ),
                                        tooltip: strings.clearInvoiceSearch,
                                        onPressed: _clearInvoiceSearch,
                                        icon: const Icon(Icons.clear),
                                      ),
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            key: const ValueKey('show-invoice-filters'),
                            tooltip: strings.invoiceFilters,
                            style: IconButton.styleFrom(
                              backgroundColor: hasActiveFilters
                                  ? colors.primaryContainer
                                  : null,
                              foregroundColor: hasActiveFilters
                                  ? colors.primary
                                  : null,
                            ),
                            onPressed: () => _showInvoiceFilters(strings),
                            icon: const Icon(Icons.filter_list),
                          ),
                        ],
                      ),
                    ),
                  ]),
                ),
              ),
              if (invoices.isEmpty &&
                  !hasInvoiceSearchQuery &&
                  !hasActiveFilters)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.receipt_long_outlined,
                            size: 42,
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          hasSelectedCustomer
                              ? strings.no_customer_invoices
                              : strings.noRecentInvoices,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                )
              else if (visibleInvoices.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      hasActiveFilters
                          ? strings.noInvoicesMatchFilters
                          : strings.noInvoicesMatchSearch,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) =>
                          _buildInvoiceCard(visibleInvoices[index]),
                      childCount: visibleInvoices.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomerSummary({
    required String customerName,
    required int invoiceCount,
    required double balance,
    required double purchaseBalance,
    required double salesBalance,
    required double storageValue,
    required double storageNetWeight,
    required int storageInvoiceCount,
  }) {
    final colors = Theme.of(context).colorScheme;
    final semanticColors = AppSemanticColors.of(context);
    final strings = S.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final balanceColor = balance > 0
        ? semanticColors.warning
        : balance < 0
        ? colors.primary
        : semanticColors.success;
    final balanceLabel = balance > 0
        ? strings.net_due_to_customer
        : balance < 0
        ? strings.net_due_to_you
        : strings.account_balanced;

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
                child: const Icon(Icons.person_outline),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  AppFormatters.invoiceCount(invoiceCount, strings, locale),
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(balanceLabel, style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(
            AppFormatters.currency(balance.abs(), strings),
            style: TextStyle(
              color: balanceColor,
              fontSize: 27,
              fontWeight: FontWeight.bold,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildBalanceBreakdown(
                  label: strings.purchases,
                  amount: purchaseBalance,
                  color: colors.primary,
                  icon: Icons.south_west,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildBalanceBreakdown(
                  label: strings.sales,
                  amount: salesBalance,
                  color: semanticColors.success,
                  icon: Icons.north_east,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildStorageSummary(
            value: storageValue,
            netWeight: storageNetWeight,
            invoiceCount: storageInvoiceCount,
          ),
        ],
      ),
    );
  }

  Widget _buildStorageSummary({
    required double value,
    required double netWeight,
    required int invoiceCount,
  }) {
    final colors = Theme.of(context).colorScheme;
    final strings = S.of(context);

    return Container(
      key: const ValueKey('customer-storage-summary'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.inventory_2_outlined, color: colors.primary, size: 18),
              const SizedBox(width: 8),
              Text(
                strings.storage,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildStorageMetric(
                  label: strings.storageInvoiceValue,
                  value: AppFormatters.currency(value, strings),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildStorageMetric(
                  label: strings.storedNetWeight,
                  value: AppFormatters.weight(netWeight, strings),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildStorageMetric(
                  label: strings.storageInvoiceCount,
                  value: invoiceCount.toString(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStorageMetric({required String label, required String value}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          key: ValueKey('storage-metric-label-$label'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          key: ValueKey('storage-metric-value-$label'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _buildBalanceBreakdown({
    required String label,
    required double amount,
    required Color color,
    required IconData icon,
  }) {
    final strings = S.of(context);
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  AppFormatters.currency(amount, strings),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvoiceCard(Invoice invoice) {
    final colors = Theme.of(context).colorScheme;
    final semanticColors = AppSemanticColors.of(context);
    final strings = S.of(context);
    final actionColor = _getActionColor(context, invoice.invoiceAction);
    final action = switch (InvoiceAction.tryParse(invoice.invoiceAction)) {
      InvoiceAction.purchase => strings.purchase,
      InvoiceAction.sale => strings.sale,
      InvoiceAction.storage => strings.storage,
      InvoiceAction.manufacture => strings.manufacture,
      null => invoice.invoiceAction ?? strings.unspecified,
    };
    final status = _invoicePaymentStatus(invoice);
    final statusColor = switch (status) {
      _InvoicePaymentStatus.paid => semanticColors.success,
      _InvoicePaymentStatus.partiallyPaid => semanticColors.warning,
      _InvoicePaymentStatus.unpaid => colors.error,
      null => colors.onSurfaceVariant,
    };
    final statusLabel = switch (status) {
      _InvoicePaymentStatus.paid => strings.paidStatus,
      _InvoicePaymentStatus.partiallyPaid => strings.partiallyPaidStatus,
      _InvoicePaymentStatus.unpaid => strings.unpaidStatus,
      null => strings.unspecified,
    };
    final statusIcon = switch (status) {
      _InvoicePaymentStatus.paid => Icons.check_circle_outline,
      _InvoicePaymentStatus.partiallyPaid => Icons.pending_outlined,
      _InvoicePaymentStatus.unpaid => Icons.error_outline,
      null => Icons.help_outline,
    };
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';

    return Card(
      key: ValueKey('invoice-card-${invoice.id}'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showInvoiceDetails(invoice),
        child: Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 6, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: actionColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        Icons.receipt_long,
                        color: actionColor,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Text(
                                '${strings.invoiceNumber}${invoice.invoiceSerial}',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              _buildInvoiceBadge(
                                label: action,
                                color: actionColor,
                              ),
                              _buildInvoiceBadge(
                                label: statusLabel,
                                color: statusColor,
                                icon: statusIcon,
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '${strings.date}: ${invoice.formattedDate}  •  '
                            '${strings.time}: ${invoice.formattedTime}',
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                          if (_customerName == null ||
                              _customerName!.isEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              '${strings.customerName}: ${invoice.customerName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: strings.invoice_options,
                      onSelected: (value) {
                        switch (value) {
                          case 'edit':
                            _editInvoice(invoice);
                            break;
                          case 'delete':
                            _deleteInvoice(invoice.id);
                            break;
                          case 'share':
                            _shareInvoice(invoice);
                            break;
                          case 'excel':
                            _exportInvoiceToExcel(invoice);
                            break;
                        }
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          value: 'edit',
                          child: ListTile(
                            leading: Icon(
                              Icons.edit_outlined,
                              color: semanticColors.warning,
                            ),
                            title: Text(strings.edit),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'share',
                          child: ListTile(
                            leading: Icon(
                              Icons.share_outlined,
                              color: colors.primary,
                            ),
                            title: Text(strings.share),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'excel',
                          child: ListTile(
                            leading: Icon(
                              Icons.table_chart_outlined,
                              color: colors.primary,
                            ),
                            title: Text(strings.exportToExcel),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: ListTile(
                            leading: Icon(
                              Icons.delete_outline,
                              color: colors.error,
                            ),
                            title: Text(strings.delete),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final itemWidth = (constraints.maxWidth - 10) / 2;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 7,
                        children: [
                          _buildInvoiceAmount(
                            label: strings.invoiceTotal,
                            amount: invoice.totalCost,
                            strings: strings,
                            width: itemWidth,
                            colors: colors,
                          ),
                          if (invoice.discount != null)
                            _buildInvoiceAmount(
                              label: strings.discount,
                              amount: invoice.discount!.amount,
                              strings: strings,
                              width: itemWidth,
                              colors: colors,
                            ),
                          _buildInvoiceAmount(
                            label: strings.paidAmount,
                            amount: invoice.paid,
                            strings: strings,
                            width: itemWidth,
                            colors: colors,
                          ),
                          _buildInvoiceAmount(
                            label: strings.outstandingBalance,
                            amount: invoice.rest,
                            strings: strings,
                            width: itemWidth,
                            colors: colors,
                            valueColor: statusColor,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInvoiceBadge({
    required String label,
    required Color color,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvoiceAmount({
    required String label,
    required double amount,
    required S strings,
    required double width,
    required ColorScheme colors,
    Color? valueColor,
  }) {
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 10),
          ),
          Text(
            AppFormatters.currency(amount, strings),
            style: TextStyle(
              color: valueColor ?? colors.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Color _getActionColor(BuildContext context, String? action) {
    final colors = Theme.of(context).colorScheme;
    return switch (InvoiceAction.tryParse(action)) {
      InvoiceAction.purchase => colors.primary,
      InvoiceAction.sale => colors.secondary,
      InvoiceAction.storage || InvoiceAction.manufacture => colors.tertiary,
      null => colors.onSurfaceVariant,
    };
  }

  Future<void> _shareInvoice(Invoice invoice) async {
    final settings = context.read<InvoiceSettingsProvider>();
    final locale = Localizations.localeOf(context).languageCode;
    final tempProvider = InvoiceProvider();

    for (var product in invoice.products) {
      tempProvider.addProduct(product);
    }
    // generateAndShareInvoice
    try {
      await InvoiceService.generateAndShareInvoice(
        provider: tempProvider,
        settings: settings,
        customerName: invoice.customerName,
        invoiceId: invoice.id,
        totalCost: invoice.totalCost,
        paid: invoice.paid,
        rest: invoice.rest,
        formattedDate: invoice.formattedDate,
        formattedTime: invoice.formattedTime,
        invoiceAction: invoice.invoiceAction,
        invoiceSerial: invoice.invoiceSerial,
        locale: locale,
      );
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        '${S.of(context).could_not_share_invoice}: $error',
        isError: true,
      );
    }
  }

  Future<void> _exportInvoiceToExcel(Invoice invoice) async {
    final locale = Localizations.localeOf(context).languageCode;
    try {
      await InvoiceExcelExportService.generateAndShareInvoice(
        invoice,
        locale: locale,
        excelColumns: context.read<InvoiceSettingsProvider>().excelColumns,
      );
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        '${S.of(context).invoice_excel_export_failed}: $error',
        isError: true,
      );
    }
  }
}
