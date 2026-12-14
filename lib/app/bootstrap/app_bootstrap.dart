import 'package:arqamy/config/theme/dark_theme.dart';
import 'package:arqamy/config/theme/light_theme.dart';
import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/core/providers/theme.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Loads business data before exposing the application screens.
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({
    super.key,
    required this.invoiceProvider,
    required this.child,
  });

  final InvoiceProvider invoiceProvider;
  final Widget child;

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  late Future<void> _loading;

  @override
  void initState() {
    super.initState();
    _loading = widget.invoiceProvider.loadInvoices();
  }

  @override
  void didUpdateWidget(covariant AppBootstrap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.invoiceProvider, widget.invoiceProvider)) {
      _loading = widget.invoiceProvider.loadInvoices();
    }
  }

  void _retry() {
    setState(() {
      _loading = widget.invoiceProvider.loadInvoices();
    });
  }

  @override
  Widget build(BuildContext context) {
    // Nullable watches keep this widget usable on its own (and in tests).
    // In the app the providers always exist, so the error state follows the
    // selected language and theme instead of showing a bare English screen.
    final language = context.watch<Language?>();
    final themeProvider = context.watch<ThemeProvider?>();

    final hasMaterialApp =
        Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        ) !=
        null;

    return FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError) {
          return widget.child;
        }

        final statusScreen = snapshot.hasError
            ? _BootstrapError(onRetry: _retry)
            : const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );

        if (hasMaterialApp) {
          return statusScreen;
        }

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          themeMode: themeProvider?.themeMode ?? ThemeMode.system,
          theme: lightTheme,
          darkTheme: darkTheme,
          locale: language?.currentLocale,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          builder: (context, child) {
            final content = child ?? const SizedBox.shrink();
            if (language == null) return content;
            return Directionality(
              textDirection: language.isArabic
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: content,
            );
          },
          home: statusScreen,
        );
      },
    );
  }
}

/// Localized, theme-aware error state shown when invoice storage is unreadable.
class _BootstrapError extends StatelessWidget {
  const _BootstrapError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 40,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                strings.could_not_load_invoices,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: onRetry, child: Text(strings.retry)),
            ],
          ),
        ),
      ),
    );
  }
}
