import 'package:arqamy/core/helpers/invoice_backup.dart';
import 'package:arqamy/features/settingscreen/data/models/invoice_settings_snapshot.dart';
import 'package:arqamy/features/settingscreen/data/models/print_settings.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('new installations use sensible order defaults', () async {
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();

    expect(settings.defaultPackageWeight, 2.0);
    expect(settings.defaultPackageNumber, 0);
    expect(settings.showPackageWeight, isTrue);
    expect(settings.showPackageNumber, isTrue);
    expect(settings.showManufactureInvoice, isFalse);
  });

  test('print settings start with a system-dialog A4 setup', () async {
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();

    expect(settings.printerHost, isEmpty);
    expect(settings.printerPort, 631);
    expect(settings.printProtocol, PrintProtocol.ipp);
    expect(settings.printerPath, '/ipp/print');
    expect(settings.printDirect, isFalse);
    expect(settings.printOnSend, isFalse);
    expect(settings.printPaperSize, PrintPaperSize.a4);
    expect(settings.printOrientation, PrintOrientation.portrait);
    expect(settings.printCopies, 1);
    expect(settings.printerUrl, isEmpty);
  });

  test('network printer settings persist and reset independently', () async {
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();
    await settings.updateSettings(
      managerName: 'Ahmed',
      printerHost: '192.168.1.50',
      printerPort: 631,
      printProtocol: PrintProtocol.ipps,
      printerPath: '/ipp/print',
      printDirect: true,
      printOnSend: true,
      printPaperSize: PrintPaperSize.a5,
      printOrientation: PrintOrientation.landscape,
      printCopies: 3,
    );

    final reloaded = InvoiceSettingsProvider();
    await reloaded.loadSettings();

    expect(reloaded.managerName, 'Ahmed');
    expect(reloaded.printerHost, '192.168.1.50');
    expect(reloaded.printerUrl, 'ipps://192.168.1.50:631/ipp/print');
    expect(reloaded.printDirect, isTrue);
    expect(reloaded.printOnSend, isTrue);
    expect(reloaded.printPaperSize, PrintPaperSize.a5);
    expect(reloaded.printOrientation, PrintOrientation.landscape);
    expect(reloaded.printCopies, 3);

    await reloaded.resetPrintSettings();

    expect(reloaded.managerName, 'Ahmed');
    expect(reloaded.printerUrl, isEmpty);
    expect(reloaded.printDirect, isFalse);
    expect(reloaded.printOnSend, isFalse);
    expect(reloaded.printPaperSize, PrintPaperSize.a4);
    expect(reloaded.printCopies, 1);
  });

  test('a full printer URL is stored unchanged', () async {
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();
    await settings.updateSettings(
      printerHost: 'ipp://print.local:631/ipp/print',
    );

    expect(settings.printerUrl, 'ipp://print.local:631/ipp/print');
  });

  test('invalid print ports and copy counts are rejected', () async {
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();

    expect(() => settings.updateSettings(printerPort: 0), throwsArgumentError);
    expect(
      () => settings.updateSettings(printerPort: 70000),
      throwsArgumentError,
    );
    expect(() => settings.updateSettings(printCopies: 0), throwsArgumentError);
    expect(
      () => settings.updateSettings(printCopies: 100),
      throwsArgumentError,
    );
  });

  test('defaults and visibility preferences persist across reloads', () async {
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();
    await settings.updateSettings(
      managerName: 'Ahmed',
      defaultPackageWeight: 4.5,
      defaultPackageNumber: 3,
      showPackageWeight: false,
      showPackageNumber: true,
      showManufactureInvoice: true,
    );

    final reloaded = InvoiceSettingsProvider();
    await reloaded.loadSettings();

    expect(reloaded.managerName, 'Ahmed');
    expect(reloaded.defaultPackageWeight, 4.5);
    expect(reloaded.defaultPackageNumber, 3);
    expect(reloaded.showPackageWeight, isFalse);
    expect(reloaded.showPackageNumber, isTrue);
    expect(reloaded.showManufactureInvoice, isTrue);
  });

  test('negative defaults are rejected', () async {
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();

    expect(
      () => settings.updateSettings(defaultPackageWeight: -1),
      throwsArgumentError,
    );
    expect(
      () => settings.updateSettings(defaultPackageNumber: -2),
      throwsArgumentError,
    );
  });

  test('settings round trip through an invoice backup', () async {
    final source = InvoiceSettingsProvider();
    await source.loadSettings();
    await source.updateSettings(
      companyName: 'Arqamy',
      qrData: 'https://example.com',
      defaultPackageWeight: 2.75,
      defaultPackageNumber: 6,
      showPackageWeight: false,
      showPackageNumber: false,
      showManufactureInvoice: true,
    );
    final backup = InvoiceBackup.encode(
      const [],
      exportedAt: DateTime.utc(2026, 11, 26),
      settings: source.snapshot(),
    );

    final restored = InvoiceBackup.decodeSettings(backup);

    expect(InvoiceBackup.containsSettings(backup), isTrue);
    expect(restored, source.snapshot());
    expect(restored?.defaultPackageWeight, 2.75);
    expect(restored?.showPackageNumber, isFalse);
    expect(restored?.showManufactureInvoice, isTrue);
  });

  test('legacy backups without settings still decode', () {
    final backup = InvoiceBackup.encode(
      const [],
      exportedAt: DateTime.utc(2026, 11, 26),
    );

    expect(InvoiceBackup.containsSettings(backup), isFalse);
    expect(InvoiceBackup.decodeSettings(backup), isNull);
    expect(InvoiceBackup.decode(backup), isEmpty);
  });

  test('older settings snapshots keep manufacture disabled', () {
    final json = InvoiceSettingsSnapshot.defaults().toJson()
      ..remove('showManufactureInvoice');

    expect(
      InvoiceSettingsSnapshot.fromJson(json).showManufactureInvoice,
      isFalse,
    );
  });

  test('restore applies backup settings and reset restores defaults', () async {
    final source = InvoiceSettingsProvider();
    await source.loadSettings();
    await source.updateSettings(
      managerName: 'Source',
      defaultPackageWeight: 8,
      defaultPackageNumber: 9,
      showPackageWeight: false,
      showManufactureInvoice: true,
    );
    final backup = InvoiceBackup.encode(
      const [],
      exportedAt: DateTime.utc(2026, 11, 26),
      settings: source.snapshot(),
    );

    final target = InvoiceSettingsProvider();
    await target.loadSettings();
    expect(await target.restoreFromBackup(backup), isTrue);
    expect(target.snapshot(), source.snapshot());

    await target.resetToDefaults();
    expect(target.snapshot(), InvoiceSettingsSnapshot.defaults());
  });
}
