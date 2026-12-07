import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;

import 'package:arqamy/core/helpers/invoice_backup.dart';
import 'package:arqamy/core/helpers/invoice_export_columns.dart';
import 'package:arqamy/features/settingscreen/data/models/invoice_settings_snapshot.dart';
import 'package:arqamy/features/settingscreen/data/models/print_settings.dart';

class InvoiceSettingsProvider extends ChangeNotifier {
  static const String defaultLogoPath = 'assets/images/arqamy.png';
  static const int defaultPrinterPort = 631;
  static const String defaultPrinterPath = '/ipp/print';
  static const String _logoKey = 'logoPath';
  static const String _managerNameKey = 'managerName';
  static const String _managerPhoneKey = 'managerPhone';
  static const String _companyNameKey = 'companyName';
  static const String _companyDescriptionKey = 'companyDescription';
  static const String _qrDataKey = 'qrData';
  static const String _defaultPackageWeightKey = 'defaultPackageWeight';
  static const String _defaultPackageNumberKey = 'defaultPackageNumber';
  static const String _showPackageWeightKey = 'showPackageWeight';
  static const String _showPackageNumberKey = 'showPackageNumber';
  static const String _showManufactureInvoiceKey = 'showManufactureInvoice';
  static const String _pdfColumnVisibilityKey = 'pdfColumnVisibility';
  static const String _excelColumnVisibilityKey = 'excelColumnVisibility';
  static const String _printerHostKey = 'printerHost';
  static const String _printerPortKey = 'printerPort';
  static const String _printProtocolKey = 'printProtocol';
  static const String _printerPathKey = 'printerPath';
  static const String _printDirectKey = 'printDirect';
  static const String _printOnSendKey = 'printOnSend';
  static const String _printPaperSizeKey = 'printPaperSize';
  static const String _printOrientationKey = 'printOrientation';
  static const String _printCopiesKey = 'printCopies';

  String _logoPath = defaultLogoPath;
  String _managerName = '';
  String _managerPhone = '';
  String _companyName = '';
  String _companyDescription = '';
  String _qrData = '';
  double _defaultPackageWeight = 2;
  int _defaultPackageNumber = 0;
  bool _showPackageWeight = true;
  bool _showPackageNumber = true;
  bool _showManufactureInvoice = false;
  InvoiceColumnVisibility _pdfColumnVisibility =
      InvoiceColumnVisibility.allVisible;
  InvoiceColumnVisibility _excelColumnVisibility =
      InvoiceColumnVisibility.allVisible;
  String _printerHost = '';
  int _printerPort = defaultPrinterPort;
  PrintProtocol _printProtocol = PrintProtocol.ipp;
  String _printerPath = defaultPrinterPath;
  bool _printDirect = false;
  bool _printOnSend = false;
  PrintPaperSize _printPaperSize = PrintPaperSize.a4;
  PrintOrientation _printOrientation = PrintOrientation.portrait;
  int _printCopies = 1;

  String get logoPath => _logoPath;
  String get managerName => _managerName;
  String get managerPhone => _managerPhone;
  String get companyName => _companyName;
  String get companyDescription => _companyDescription;
  String get qrData => _qrData;
  double get defaultPackageWeight => _defaultPackageWeight;
  int get defaultPackageNumber => _defaultPackageNumber;
  bool get showPackageWeight => _showPackageWeight;
  bool get showPackageNumber => _showPackageNumber;
  bool get showManufactureInvoice => _showManufactureInvoice;
  InvoiceColumnVisibility get pdfColumns => _pdfColumnVisibility;
  InvoiceColumnVisibility get excelColumns => _excelColumnVisibility;
  String get printerHost => _printerHost;
  int get printerPort => _printerPort;
  PrintProtocol get printProtocol => _printProtocol;
  String get printerPath => _printerPath;
  bool get printDirect => _printDirect;
  bool get printOnSend => _printOnSend;
  PrintPaperSize get printPaperSize => _printPaperSize;
  PrintOrientation get printOrientation => _printOrientation;
  int get printCopies => _printCopies;
  bool get hasNetworkPrinter => _printerHost.trim().isNotEmpty;

  /// The IPP/ipps address built from the saved printer settings.
  ///
  /// A full address pasted into the host field (for example from printer
  /// discovery) is used unchanged.
  String get printerUrl {
    final host = _printerHost.trim();
    if (host.isEmpty) return '';
    if (host.contains('://') || host.startsWith(r'\\')) return host;
    final path = _printerPath.trim();
    final normalizedPath = path.isEmpty
        ? ''
        : (path.startsWith('/') ? path : '/$path');
    return '${_printProtocol.name}://$host:$_printerPort$normalizedPath';
  }

  InvoiceSettingsProvider() {
    loadSettings();
  }

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final defaults = InvoiceSettingsSnapshot.defaults();
    _logoPath = _readLogo(prefs.get(_logoKey));
    _managerName = prefs.getString(_managerNameKey) ?? '';
    _managerPhone = prefs.getString(_managerPhoneKey) ?? '';
    _companyName = prefs.getString(_companyNameKey) ?? '';
    _companyDescription = prefs.getString(_companyDescriptionKey) ?? '';
    _qrData = prefs.getString(_qrDataKey) ?? '';
    _defaultPackageWeight = _readDouble(
      prefs.get(_defaultPackageWeightKey),
      defaults.defaultPackageWeight,
    );
    _defaultPackageNumber = _readInt(
      prefs.get(_defaultPackageNumberKey),
      defaults.defaultPackageNumber,
    );
    _showPackageWeight = _readBool(
      prefs.get(_showPackageWeightKey),
      defaults.showPackageWeight,
    );
    _showPackageNumber = _readBool(
      prefs.get(_showPackageNumberKey),
      defaults.showPackageNumber,
    );
    _showManufactureInvoice = _readBool(
      prefs.get(_showManufactureInvoiceKey),
      defaults.showManufactureInvoice,
    );
    _pdfColumnVisibility = InvoiceColumnVisibility.fromJson(
      _readString(prefs.get(_pdfColumnVisibilityKey)),
    );
    _excelColumnVisibility = InvoiceColumnVisibility.fromJson(
      _readString(prefs.get(_excelColumnVisibilityKey)),
    );
    _printerHost = _readText(prefs.get(_printerHostKey));
    _printerPort = _readPort(prefs.get(_printerPortKey));
    _printProtocol = PrintProtocol.fromName(
      prefs.get(_printProtocolKey),
      PrintProtocol.ipp,
    );
    _printerPath = _readPath(prefs.get(_printerPathKey));
    _printDirect = _readBool(prefs.get(_printDirectKey), false);
    _printOnSend = _readBool(prefs.get(_printOnSendKey), false);
    _printPaperSize = PrintPaperSize.fromName(
      prefs.get(_printPaperSizeKey),
      PrintPaperSize.a4,
    );
    _printOrientation = PrintOrientation.fromName(
      prefs.get(_printOrientationKey),
      PrintOrientation.portrait,
    );
    _printCopies = _readCopies(prefs.get(_printCopiesKey));
    notifyListeners();
  }

  // --- NEW METHOD TO HANDLE PERMANENT FILE STORAGE ---
  Future<String> _saveImagePermanently(String temporaryPath) async {
    final appDir = await getApplicationDocumentsDirectory();
    final fileName = p.basename(temporaryPath);
    // Create a consistent file name for the logo
    final newPath = p.join(appDir.path, 'invoice_logo_$fileName');

    final temporaryFile = File(temporaryPath);

    // Copy the file to the permanent location and return the new path
    final permanentFile = await temporaryFile.copy(newPath);
    return permanentFile.path;
  }

  Future<void> updateSettings({
    String? logoPath,
    String? managerName,
    String? managerPhone,
    String? companyName,
    String? companyDescription,
    String? qrData,
    double? defaultPackageWeight,
    int? defaultPackageNumber,
    bool? showPackageWeight,
    bool? showPackageNumber,
    bool? showManufactureInvoice,
    InvoiceColumnVisibility? pdfColumnVisibility,
    InvoiceColumnVisibility? excelColumnVisibility,
    String? printerHost,
    int? printerPort,
    PrintProtocol? printProtocol,
    String? printerPath,
    bool? printDirect,
    bool? printOnSend,
    PrintPaperSize? printPaperSize,
    PrintOrientation? printOrientation,
    int? printCopies,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    var changed = false;

    if (logoPath != null) {
      String path;
      if (logoPath.startsWith('assets/')) {
        // If it's the default asset path, save it as is
        path = logoPath;
      } else {
        // If it's a new temporary path, save the file permanently first
        path = await _saveImagePermanently(logoPath);
      }
      _logoPath = path;
      await prefs.setString(_logoKey, path);
      changed = true;
    }
    if (managerName != null) {
      _managerName = managerName;
      await prefs.setString(_managerNameKey, managerName);
      changed = true;
    }
    if (managerPhone != null) {
      _managerPhone = managerPhone;
      await prefs.setString(_managerPhoneKey, managerPhone);
      changed = true;
    }
    if (companyName != null) {
      _companyName = companyName;
      await prefs.setString(_companyNameKey, companyName);
      changed = true;
    }
    if (companyDescription != null) {
      _companyDescription = companyDescription;
      await prefs.setString(_companyDescriptionKey, companyDescription);
      changed = true;
    }
    if (qrData != null) {
      _qrData = qrData;
      await prefs.setString(_qrDataKey, qrData);
      changed = true;
    }
    if (defaultPackageWeight != null) {
      if (!defaultPackageWeight.isFinite || defaultPackageWeight < 0) {
        throw ArgumentError.value(
          defaultPackageWeight,
          'defaultPackageWeight',
          'must be zero or more',
        );
      }
      _defaultPackageWeight = defaultPackageWeight;
      await prefs.setDouble(_defaultPackageWeightKey, defaultPackageWeight);
      changed = true;
    }
    if (defaultPackageNumber != null) {
      if (defaultPackageNumber < 0) {
        throw ArgumentError.value(
          defaultPackageNumber,
          'defaultPackageNumber',
          'must be zero or more',
        );
      }
      _defaultPackageNumber = defaultPackageNumber;
      await prefs.setInt(_defaultPackageNumberKey, defaultPackageNumber);
      changed = true;
    }
    if (showPackageWeight != null) {
      _showPackageWeight = showPackageWeight;
      await prefs.setBool(_showPackageWeightKey, showPackageWeight);
      changed = true;
    }
    if (showPackageNumber != null) {
      _showPackageNumber = showPackageNumber;
      await prefs.setBool(_showPackageNumberKey, showPackageNumber);
      changed = true;
    }
    if (showManufactureInvoice != null) {
      _showManufactureInvoice = showManufactureInvoice;
      await prefs.setBool(_showManufactureInvoiceKey, showManufactureInvoice);
      changed = true;
    }
    if (pdfColumnVisibility != null) {
      _pdfColumnVisibility = pdfColumnVisibility;
      await prefs.setString(
        _pdfColumnVisibilityKey,
        jsonEncode(pdfColumnVisibility.toJson()),
      );
      changed = true;
    }
    if (excelColumnVisibility != null) {
      _excelColumnVisibility = excelColumnVisibility;
      await prefs.setString(
        _excelColumnVisibilityKey,
        jsonEncode(excelColumnVisibility.toJson()),
      );
      changed = true;
    }
    if (printerHost != null) {
      _printerHost = printerHost.trim();
      await prefs.setString(_printerHostKey, _printerHost);
      changed = true;
    }
    if (printerPort != null) {
      if (printerPort < 1 || printerPort > 65535) {
        throw ArgumentError.value(
          printerPort,
          'printerPort',
          'must be between 1 and 65535',
        );
      }
      _printerPort = printerPort;
      await prefs.setInt(_printerPortKey, printerPort);
      changed = true;
    }
    if (printProtocol != null) {
      _printProtocol = printProtocol;
      await prefs.setString(_printProtocolKey, printProtocol.name);
      changed = true;
    }
    if (printerPath != null) {
      _printerPath = _readPath(printerPath);
      await prefs.setString(_printerPathKey, _printerPath);
      changed = true;
    }
    if (printDirect != null) {
      _printDirect = printDirect;
      await prefs.setBool(_printDirectKey, printDirect);
      changed = true;
    }
    if (printOnSend != null) {
      _printOnSend = printOnSend;
      await prefs.setBool(_printOnSendKey, printOnSend);
      changed = true;
    }
    if (printPaperSize != null) {
      _printPaperSize = printPaperSize;
      await prefs.setString(_printPaperSizeKey, printPaperSize.name);
      changed = true;
    }
    if (printOrientation != null) {
      _printOrientation = printOrientation;
      await prefs.setString(_printOrientationKey, printOrientation.name);
      changed = true;
    }
    if (printCopies != null) {
      if (printCopies < 1 || printCopies > 99) {
        throw ArgumentError.value(
          printCopies,
          'printCopies',
          'must be between 1 and 99',
        );
      }
      _printCopies = printCopies;
      await prefs.setInt(_printCopiesKey, printCopies);
      changed = true;
    }
    if (changed) {
      notifyListeners();
    }
  }

  InvoiceSettingsSnapshot snapshot() => InvoiceSettingsSnapshot(
    logoPath: _logoPath,
    managerName: _managerName,
    managerPhone: _managerPhone,
    companyName: _companyName,
    companyDescription: _companyDescription,
    qrData: _qrData,
    defaultPackageWeight: _defaultPackageWeight,
    defaultPackageNumber: _defaultPackageNumber,
    showPackageWeight: _showPackageWeight,
    showPackageNumber: _showPackageNumber,
    showManufactureInvoice: _showManufactureInvoice,
    pdfColumnVisibility: _pdfColumnVisibility,
    excelColumnVisibility: _excelColumnVisibility,
  );

  /// Applies a complete settings snapshot. Used by restore and reset.
  Future<void> applySnapshot(InvoiceSettingsSnapshot snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    final logo = _readLogo(snapshot.logoPath);
    await prefs.setString(_logoKey, logo);
    await prefs.setString(_managerNameKey, snapshot.managerName);
    await prefs.setString(_managerPhoneKey, snapshot.managerPhone);
    await prefs.setString(_companyNameKey, snapshot.companyName);
    await prefs.setString(_companyDescriptionKey, snapshot.companyDescription);
    await prefs.setString(_qrDataKey, snapshot.qrData);
    await prefs.setDouble(
      _defaultPackageWeightKey,
      snapshot.defaultPackageWeight,
    );
    await prefs.setInt(_defaultPackageNumberKey, snapshot.defaultPackageNumber);
    await prefs.setBool(_showPackageWeightKey, snapshot.showPackageWeight);
    await prefs.setBool(_showPackageNumberKey, snapshot.showPackageNumber);
    await prefs.setBool(
      _showManufactureInvoiceKey,
      snapshot.showManufactureInvoice,
    );
    await prefs.setString(
      _pdfColumnVisibilityKey,
      jsonEncode(snapshot.pdfColumnVisibility.toJson()),
    );
    await prefs.setString(
      _excelColumnVisibilityKey,
      jsonEncode(snapshot.excelColumnVisibility.toJson()),
    );

    _logoPath = logo;
    _managerName = snapshot.managerName;
    _managerPhone = snapshot.managerPhone;
    _companyName = snapshot.companyName;
    _companyDescription = snapshot.companyDescription;
    _qrData = snapshot.qrData;
    _defaultPackageWeight = snapshot.defaultPackageWeight;
    _defaultPackageNumber = snapshot.defaultPackageNumber;
    _showPackageWeight = snapshot.showPackageWeight;
    _showPackageNumber = snapshot.showPackageNumber;
    _showManufactureInvoice = snapshot.showManufactureInvoice;
    _pdfColumnVisibility = snapshot.pdfColumnVisibility;
    _excelColumnVisibility = snapshot.excelColumnVisibility;
    notifyListeners();
  }

  /// Restores settings from an invoice backup. Returns true when the backup
  /// carried settings.
  Future<bool> restoreFromBackup(String backupText) async {
    final restored = InvoiceBackup.decodeSettings(backupText);
    if (restored == null) return false;
    await applySnapshot(restored);
    return true;
  }

  Future<void> resetToDefaults() =>
      applySnapshot(InvoiceSettingsSnapshot.defaults());

  /// Restores the printer and paper options without touching invoice content.
  Future<void> resetPrintSettings() async {
    await updateSettings(
      printerHost: '',
      printerPort: defaultPrinterPort,
      printProtocol: PrintProtocol.ipp,
      printerPath: defaultPrinterPath,
      printDirect: false,
      printOnSend: false,
      printPaperSize: PrintPaperSize.a4,
      printOrientation: PrintOrientation.portrait,
      printCopies: 1,
    );
  }

  static String _readLogo(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return defaultLogoPath;
    if (raw.startsWith('assets/')) return raw;
    if (!File(raw).existsSync()) return defaultLogoPath;
    return raw;
  }

  static double _readDouble(Object? raw, double fallback) {
    if (raw is! num || !raw.isFinite || raw < 0) return fallback;
    return raw.toDouble();
  }

  static int _readInt(Object? raw, int fallback) {
    final value = _readDouble(raw, fallback.toDouble());
    if (value != value.truncateToDouble()) return fallback;
    return value.toInt();
  }

  static bool _readBool(Object? raw, bool fallback) {
    if (raw is! bool) return fallback;
    return raw;
  }

  static String _readText(Object? raw) {
    if (raw is! String) return '';
    return raw.trim();
  }

  static String _readPath(Object? raw) {
    if (raw is! String) return defaultPrinterPath;
    final path = raw.trim();
    if (path.isEmpty) return defaultPrinterPath;
    return path.startsWith('/') ? path : '/$path';
  }

  static int _readPort(Object? raw) {
    final port = _readInt(raw, defaultPrinterPort);
    if (port < 1 || port > 65535) return defaultPrinterPort;
    return port;
  }

  static int _readCopies(Object? raw) {
    final copies = _readInt(raw, 1);
    if (copies < 1 || copies > 99) return 1;
    return copies;
  }

  /// Decodes a JSON string saved by [updateSettings] into visibility data.
  static Object? _readString(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    try {
      return jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }
}
