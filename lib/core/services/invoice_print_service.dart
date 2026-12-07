import 'package:arqamy/core/helpers/utils.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/features/settingscreen/data/models/print_settings.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

/// Builds the invoice PDF and sends it to the configured printer.
class InvoicePrintService {
  const InvoicePrintService._();

  /// Returns true when the document was printed, false when the user
  /// cancelled the system print dialog.
  static Future<bool> printInvoice({
    required InvoiceProvider provider,
    required InvoiceSettingsProvider settings,
    required Invoice invoice,
    String locale = 'ar',
  }) async {
    final format = _pageFormat(settings.printPaperSize);
    final pdf = await generatePDF(
      format,
      provider,
      settings,
      invoice.customerName,
      invoice.totalCost,
      invoice.paid,
      invoice.rest,
      invoice.formattedDate,
      invoice.formattedTime,
      invoice.invoiceAction,
      invoice.invoiceSerial,
      subtotalCost: invoice.subtotalCost,
      discount: invoice.discount,
      locale: locale,
      copies: settings.printCopies,
      landscape: settings.printOrientation == PrintOrientation.landscape,
    );
    final documentName = _documentName(invoice);

    // Direct network printing is available on desktop platforms. Android and
    // iOS always use the system print dialog, which can also select a network
    // printer. Fall back to that dialog whenever direct printing is disabled.
    final canPrintDirectly = await _supportsDirectPrinting();
    if (settings.printDirect &&
        settings.hasNetworkPrinter &&
        canPrintDirectly) {
      return Printing.directPrintPdf(
        printer: Printer(url: settings.printerUrl),
        onLayout: (_) async => pdf,
        name: documentName,
        format: format,
        usePrinterSettings: true,
      );
    }

    return Printing.layoutPdf(
      onLayout: (_) async => pdf,
      name: documentName,
      format: format,
      usePrinterSettings: true,
    );
  }

  static Future<bool> _supportsDirectPrinting() async {
    try {
      return (await Printing.info()).directPrint;
    } catch (_) {
      return false;
    }
  }

  static PdfPageFormat _pageFormat(PrintPaperSize paperSize) {
    return switch (paperSize) {
      PrintPaperSize.a4 => PdfPageFormat.a4,
      PrintPaperSize.a5 => PdfPageFormat.a5,
      PrintPaperSize.letter => PdfPageFormat.letter,
    };
  }

  static String _documentName(Invoice invoice) {
    final customer = invoice.customerName.trim();
    if (customer.isEmpty) return 'invoice-${invoice.invoiceSerial}';
    return 'invoice-$customer-${invoice.invoiceSerial}';
  }
}
