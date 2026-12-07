import 'dart:io';

import 'package:arqamy/app/widgets/arqamy_app_bar.dart';
import 'package:arqamy/core/widgets/app_snack_bar.dart';
import 'package:arqamy/features/settingscreen/data/models/print_settings.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

class PrintSettingsScreen extends StatefulWidget {
  const PrintSettingsScreen({super.key});

  @override
  State<PrintSettingsScreen> createState() => _PrintSettingsScreenState();
}

class _PrintSettingsScreenState extends State<PrintSettingsScreen> {
  final _formKey = GlobalKey<FormState>();

  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  final _pathController = TextEditingController();
  final _copiesController = TextEditingController();

  PrintProtocol _protocol = PrintProtocol.ipp;
  PrintPaperSize _paperSize = PrintPaperSize.a4;
  PrintOrientation _orientation = PrintOrientation.portrait;
  bool _directPrint = false;
  bool _printOnSend = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  void _loadSettings() {
    final settings = context.read<InvoiceSettingsProvider>();
    _hostController.text = settings.printerHost;
    _portController.text = settings.printerPort.toString();
    _pathController.text = settings.printerPath;
    _copiesController.text = settings.printCopies.toString();
    _protocol = settings.printProtocol;
    _paperSize = settings.printPaperSize;
    _orientation = settings.printOrientation;
    _directPrint = settings.printDirect;
    _printOnSend = settings.printOnSend;
    if (mounted) setState(() {});
  }

  Future<void> _saveSettings() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final settings = context.read<InvoiceSettingsProvider>();
    try {
      await settings.updateSettings(
        printerHost: _hostController.text,
        printerPort: int.parse(_portController.text.trim()),
        printProtocol: _protocol,
        printerPath: _pathController.text,
        printDirect: _directPrint,
        printOnSend: _printOnSend,
        printPaperSize: _paperSize,
        printOrientation: _orientation,
        printCopies: int.parse(_copiesController.text.trim()),
      );
      if (!mounted) return;
      showAppSnackBar(context, S.of(context).print_settings_saved);
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        '${S.of(context).could_not_save_settings}: $error',
        isError: true,
      );
    }
  }

  Future<void> _resetSettings() async {
    final strings = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.reset_print_settings),
        content: Text(strings.reset_defaults_confirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.reset_action),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await context.read<InvoiceSettingsProvider>().resetPrintSettings();
    if (!mounted) return;
    _loadSettings();
    showAppSnackBar(context, strings.print_settings_saved);
  }

  Uri? _currentPrinterUri() {
    final host = _hostController.text.trim();
    if (host.isEmpty) return null;
    if (host.contains('://')) return Uri.tryParse(host);
    final port = int.tryParse(_portController.text.trim());
    if (port == null) return null;
    final rawPath = _pathController.text.trim();
    final path = rawPath.isEmpty
        ? InvoiceSettingsProvider.defaultPrinterPath
        : (rawPath.startsWith('/') ? rawPath : '/$rawPath');
    return Uri(scheme: _protocol.name, host: host, port: port, path: path);
  }

  Future<void> _testConnection() async {
    final strings = S.of(context);
    final uri = _currentPrinterUri();
    if (uri == null || uri.host.isEmpty) {
      showAppSnackBar(context, strings.enter_printer_host, isError: true);
      return;
    }
    final port = uri.hasPort
        ? uri.port
        : InvoiceSettingsProvider.defaultPrinterPort;
    try {
      final socket = await Socket.connect(
        uri.host,
        port,
        timeout: const Duration(seconds: 5),
      );
      socket.destroy();
      if (!mounted) return;
      showAppSnackBar(context, strings.print_connection_ok);
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        '${strings.print_connection_failed}: $error',
        isError: true,
      );
    }
  }

  Future<void> _findPrinters() async {
    final strings = S.of(context);
    try {
      final printers = await Printing.listPrinters();
      if (!mounted) return;
      if (printers.isEmpty) {
        showAppSnackBar(context, strings.print_no_printers, isError: true);
        return;
      }
      final selected = await showDialog<Printer>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: Text(strings.print_choose_printer),
          children: [
            for (final printer in printers)
              ListTile(
                leading: const Icon(Icons.print),
                title: Text(printer.name),
                subtitle: Text(
                  printer.url,
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(dialogContext, printer),
              ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      _applyPrinter(selected);
    } catch (error) {
      if (!mounted) return;
      showAppSnackBar(
        context,
        '${strings.print_connection_failed}: $error',
        isError: true,
      );
    }
  }

  void _applyPrinter(Printer printer) {
    final uri = Uri.tryParse(printer.url);
    setState(() {
      _hostController.text = printer.url;
      if (uri != null && uri.hasPort) {
        _portController.text = uri.port.toString();
      }
      if (uri != null && uri.path.isNotEmpty) {
        _pathController.text = uri.path;
      }
      if (uri != null && uri.scheme.toLowerCase() == 'ipps') {
        _protocol = PrintProtocol.ipps;
      }
    });
  }

  String _paperSizeLabel(PrintPaperSize size) => switch (size) {
    PrintPaperSize.a4 => 'A4',
    PrintPaperSize.a5 => 'A5',
    PrintPaperSize.letter => 'Letter',
  };

  String _orientationLabel(S strings, PrintOrientation orientation) {
    return switch (orientation) {
      PrintOrientation.portrait => strings.portrait,
      PrintOrientation.landscape => strings.landscape,
    };
  }

  String _protocolLabel(PrintProtocol protocol) => switch (protocol) {
    PrintProtocol.ipp => 'IPP',
    PrintProtocol.ipps => 'IPPS',
  };

  Widget? _clearIcon(TextEditingController controller) {
    if (controller.text.isEmpty) return null;
    return IconButton(
      tooltip: S.of(context).clear_text,
      icon: const Icon(Icons.close, size: 18),
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      onPressed: () => setState(controller.clear),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    String? helper,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 2,
        suffixIcon: _clearIcon(controller),
      ),
      keyboardType: keyboardType,
      onChanged: (_) => setState(() {}),
      validator: validator,
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _pathController.dispose();
    _copiesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final colors = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final settings = context.watch<InvoiceSettingsProvider>();

    return Scaffold(
      appBar: ArqamyAppBar(
        title: strings.print_settings,
        showDrawerButton: false,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _sectionTitle(strings.network_printer),
            _field(
              _hostController,
              strings.printer_host,
              hint: '192.168.1.50',
              helper: strings.printer_host_help,
              validator: (value) {
                final host = value?.trim() ?? '';
                if (host.isEmpty) {
                  return _directPrint ? strings.enter_printer_host : null;
                }
                if (host.contains(RegExp(r'\s'))) {
                  return strings.invalid_printer_host;
                }
                if (host.contains('://')) {
                  final uri = Uri.tryParse(host);
                  if (uri == null || uri.host.isEmpty) {
                    return strings.invalid_printer_host;
                  }
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<PrintProtocol>(
                    initialValue: _protocol,
                    decoration: InputDecoration(
                      labelText: strings.printer_protocol,
                    ),
                    items: [
                      for (final protocol in PrintProtocol.values)
                        DropdownMenuItem(
                          value: protocol,
                          child: Text(_protocolLabel(protocol)),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() => _protocol = value);
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _field(
                    _portController,
                    strings.printer_port,
                    keyboardType: TextInputType.number,
                    validator: (value) {
                      final port = int.tryParse(value?.trim() ?? '');
                      if (port == null || port < 1 || port > 65535) {
                        return strings.invalid_printer_port;
                      }
                      return null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _field(
              _pathController,
              strings.printer_path,
              hint: InvoiceSettingsProvider.defaultPrinterPath,
              helper: strings.printer_path_help,
              validator: (value) {
                final path = value?.trim() ?? '';
                if (path.isEmpty) {
                  return strings.enter_printer_path;
                }
                if (!path.startsWith('/')) {
                  return strings.invalid_printer_path;
                }
                return null;
              },
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.printer_direct),
              subtitle: Text(strings.printer_direct_desc),
              value: _directPrint,
              onChanged: (value) => setState(() => _directPrint = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.printer_print_on_send),
              subtitle: Text(strings.printer_print_on_send_desc),
              value: _printOnSend,
              onChanged: (value) => setState(() => _printOnSend = value),
            ),
            if (settings.hasNetworkPrinter) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.printer_address,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      settings.printerUrl,
                      textDirection: TextDirection.ltr,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _testConnection,
                    icon: const Icon(Icons.network_check),
                    label: Text(strings.print_test_connection),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _findPrinters,
                    icon: const Icon(Icons.search),
                    label: Text(strings.print_find_printers),
                  ),
                ),
              ],
            ),
            if (!_directPrint) ...[
              const SizedBox(height: 8),
              Text(
                strings.system_print_dialog_note,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 24),
            _sectionTitle(strings.print_options),
            DropdownButtonFormField<PrintPaperSize>(
              initialValue: _paperSize,
              decoration: InputDecoration(labelText: strings.paper_size),
              items: [
                for (final size in PrintPaperSize.values)
                  DropdownMenuItem(
                    value: size,
                    child: Text(_paperSizeLabel(size)),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _paperSize = value);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PrintOrientation>(
              initialValue: _orientation,
              decoration: InputDecoration(labelText: strings.orientation),
              items: [
                for (final orientation in PrintOrientation.values)
                  DropdownMenuItem(
                    value: orientation,
                    child: Text(_orientationLabel(strings, orientation)),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _orientation = value);
              },
            ),
            const SizedBox(height: 12),
            _field(
              _copiesController,
              strings.copies,
              keyboardType: TextInputType.number,
              validator: (value) {
                final copies = int.tryParse(value?.trim() ?? '');
                if (copies == null || copies < 1 || copies > 99) {
                  return strings.invalid_print_copies;
                }
                return null;
              },
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: size.width,
              child: OutlinedButton(
                onPressed: _resetSettings,
                child: Text(strings.reset_print_settings),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: size.width,
              child: ElevatedButton(
                onPressed: _saveSettings,
                child: Text(strings.save),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
