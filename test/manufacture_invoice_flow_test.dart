import 'dart:convert';

import 'package:arqamy/config/routes/app_router.dart';
import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/core/providers/theme.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:arqamy/my_app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpApp(WidgetTester tester, InvoiceProvider provider) async {
  tester.view.physicalSize = const Size(1200, 2200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => Language()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider.value(value: provider),
        ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
      ],
      child: MyApp(appRouter: AppRouter()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('created manufacture invoice appears on the customers tab', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
      'master_product_prices': json.encode({
        'تمر سيوي': {'purchase': 12.5, 'sale': 15.0, 'storage': 2.0},
      }),
      'showManufactureInvoice': true,
    });
    final provider = InvoiceProvider();
    await _pumpApp(tester, provider);

    await tester.tap(find.text('تصنيع'));
    await tester.pumpAndSettle();
    expect(provider.invoiceAction, 'تصنيع');

    await tester.tap(find.text('اختر منتج'));
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .ancestor(
            of: find.text('تمر سيوي').last,
            matching: find.byType(ListTile),
          )
          .last,
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'الوزن أو العدد',
      ),
      '5',
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'السعر',
      ),
      '10',
    );
    await tester.tap(find.text('أضف منتج'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'اسم العميل',
      ),
      'عميل التصنيع',
    );
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('حفظ'));
    await tester.tap(find.widgetWithText(TextButton, 'حفظ'));
    await tester.pumpAndSettle();

    expect(provider.invoices, hasLength(1));
    expect(provider.invoices.single.invoiceAction, 'تصنيع');

    await tester.tap(find.byKey(const ValueKey('bottom-nav-customers')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(ValueKey('invoice-card-${provider.invoices.single.id}')),
      findsOneWidget,
    );
    expect(
      find.text('فاتورة #${provider.invoices.single.invoiceSerial}'),
      findsOneWidget,
    );
  });
}
