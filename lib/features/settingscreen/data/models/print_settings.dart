/// How the app talks to a network printer.
enum PrintProtocol {
  ipp,
  ipps;

  static PrintProtocol fromName(Object? raw, PrintProtocol fallback) {
    if (raw is! String) return fallback;
    return PrintProtocol.values.asNameMap()[raw] ?? fallback;
  }
}

/// Paper sizes offered for printed invoices.
enum PrintPaperSize {
  a4,
  a5,
  letter;

  static PrintPaperSize fromName(Object? raw, PrintPaperSize fallback) {
    if (raw is! String) return fallback;
    return PrintPaperSize.values.asNameMap()[raw] ?? fallback;
  }
}

/// Page orientation for printed invoices.
enum PrintOrientation {
  portrait,
  landscape;

  static PrintOrientation fromName(Object? raw, PrintOrientation fallback) {
    if (raw is! String) return fallback;
    return PrintOrientation.values.asNameMap()[raw] ?? fallback;
  }
}
