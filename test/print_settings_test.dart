import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:arqamy/features/settingscreen/ui/pages/print_settings.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('print settings save network printer and paper options', (
    WidgetTester tester,
  ) async {
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: const PrintSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder field(String label) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label,
    );

    await tester.enterText(field('Printer IP or host'), '10.0.0.25');
    await tester.enterText(field('Port'), '631');
    await tester.enterText(field('Copies'), '2');
    await tester.ensureVisible(find.text('Print directly with send button'));
    await tester.tap(find.text('Print directly with send button'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(settings.printerHost, '10.0.0.25');
    expect(settings.printerPort, 631);
    expect(settings.printCopies, 2);
    expect(settings.printOnSend, isTrue);
    expect(settings.printerUrl, 'ipp://10.0.0.25:631/ipp/print');
    expect(tester.takeException(), isNull);
  });
}
