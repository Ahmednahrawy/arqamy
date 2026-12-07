// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'dart:convert';

import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/core/providers/theme.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/orderscreen/ui/pages/order_screen.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:arqamy/features/settingscreen/ui/pages/invoice_setting.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as fl;
import 'package:cupertino_ui/cupertino_ui.dart' as cupertino;
import 'package:arqamy/config/routes/app_router.dart';
import 'package:arqamy/my_app.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('selecting a product allows adding it to the invoice', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
    });
    final invoiceProvider = InvoiceProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: invoiceProvider),
          ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Orderscreen), findsOneWidget);

    await tester.tap(find.text('شراء'));
    await tester.pumpAndSettle();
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

    expect(invoiceProvider.products, hasLength(1));
    expect(invoiceProvider.products.single.name, 'تمر سيوي');

    await tester.tap(find.byTooltip('تغيير نوع الفاتورة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بيع'));
    await tester.pumpAndSettle();
    expect(invoiceProvider.invoiceAction, 'بيع');
    expect(invoiceProvider.products, hasLength(1));
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.data?.trim() == 'فاتورة: بيع',
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('تغيير نوع الفاتورة'), findsOneWidget);

    await tester.tap(find.text('جديد'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'جديد'));
    await tester.pumpAndSettle();

    expect(invoiceProvider.products, isEmpty);
  });

  testWidgets(
    'adding an incomplete product focuses and advances input fields',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'master_products': json.encode(['تمر سيوي']),
      });
      final invoiceProvider = InvoiceProvider();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => Language()),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider.value(value: invoiceProvider),
            ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
          ],
          child: MyApp(appRouter: AppRouter()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('شراء'));
      await tester.pumpAndSettle();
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
      await tester.tap(find.text('أضف منتج'));
      await tester.pump();
      Finder fieldWithLabel(String label) => find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == label,
      );
      bool isFocused(String label) =>
          (tester
              .widget<TextField>(fieldWithLabel(label))
              .focusNode
              ?.hasFocus ??
          false);
      expect(isFocused('الوزن أو العدد'), isTrue);
      await tester.enterText(fieldWithLabel('الوزن أو العدد'), '5');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(isFocused('السعر'), isTrue);
      await tester.enterText(fieldWithLabel('السعر'), '10');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(isFocused('وزن العبوة'), isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(isFocused('عدد العبوات'), isTrue);
      await tester.enterText(fieldWithLabel('عدد العبوات'), '0');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(invoiceProvider.products, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('order defaults and field visibility come from settings', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
      'defaultPackageWeight': 4.5,
      'defaultPackageNumber': 3,
      'showPackageWeight': false,
      'showPackageNumber': true,
    });
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();
    final invoiceProvider = InvoiceProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: invoiceProvider),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();

    Finder fieldWithLabel(String label) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label,
    );

    expect(fieldWithLabel('وزن العبوة'), findsNothing);
    expect(
      tester.widget<TextField>(fieldWithLabel('عدد العبوات')).controller!.text,
      '3',
    );

    await tester.tap(find.text('شراء'));
    await tester.pumpAndSettle();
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
    await tester.enterText(fieldWithLabel('الوزن أو العدد'), '5');
    await tester.enterText(fieldWithLabel('السعر'), '10');
    await tester.tap(find.text('أضف منتج'));
    await tester.pumpAndSettle();

    expect(invoiceProvider.products, hasLength(1));
    expect(invoiceProvider.products.single.packageWeight, 4.5);
    expect(invoiceProvider.products.single.numberPackage, 3);
  });

  testWidgets('invoice settings has grouped defaults, clear icons and reset', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'managerName': 'Old manager',
      'defaultPackageWeight': 7,
      'defaultPackageNumber': 4,
      'showPackageWeight': false,
    });
    final settings = InvoiceSettingsProvider();
    await settings.loadSettings();
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => InvoiceProvider()),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: const [
            S.delegate,
            mui.GlobalMaterialLocalizations.delegate,
            fl.GlobalWidgetsLocalizations.delegate,
            cupertino.GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: const InvoiceSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('إعدادات الطلب'), findsOneWidget);
    expect(find.text('الوزن الافتراضي للعبوة'), findsOneWidget);
    expect(find.text('عدد العبوات الافتراضي'), findsOneWidget);
    expect(find.text('إظهار حقل وزن العبوة'), findsOneWidget);
    expect(find.text('إظهار حقل عدد العبوات'), findsOneWidget);
    expect(find.text('تفعيل فواتير التصنيع'), findsOneWidget);

    Finder fieldWithLabel(String label) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label,
    );
    final managerField = fieldWithLabel('اسم المدير');
    expect(
      tester.widget<TextField>(managerField).controller!.text,
      'Old manager',
    );
    final clearIcon = find.descendant(
      of: managerField,
      matching: find.byTooltip('مسح'),
    );
    expect(clearIcon, findsOneWidget);
    await tester.tap(clearIcon);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(managerField).controller!.text, isEmpty);

    await tester.scrollUntilVisible(
      find.widgetWithText(OutlinedButton, 'إعادة تعيين إلى الافتراضي'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(
      find.widgetWithText(OutlinedButton, 'إعادة تعيين إلى الافتراضي'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إعادة تعيين'));
    await tester.pumpAndSettle();

    expect(settings.managerName, isEmpty);
    expect(settings.defaultPackageWeight, 2.0);
    expect(settings.defaultPackageNumber, 0);
    expect(settings.showPackageWeight, isTrue);
    expect(settings.showPackageNumber, isTrue);
    expect(settings.showManufactureInvoice, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('price and package weight clear icons need a double tap', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => InvoiceProvider()),
          ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();

    Finder fieldWithLabel(String label) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label,
    );
    Future<void> doubleTapClearIcon(String label) async {
      final icon = find.descendant(
        of: fieldWithLabel(label),
        matching: find.byTooltip('انقر مرتين للمسح'),
      );
      expect(icon, findsOneWidget);
      final center = tester.getCenter(icon);
      await tester.tapAt(center);
      await tester.tapAt(center);
      await tester.pumpAndSettle();
    }

    await tester.enterText(fieldWithLabel('السعر'), '12.5');
    await tester.pumpAndSettle();
    await doubleTapClearIcon('السعر');
    expect(
      tester.widget<TextField>(fieldWithLabel('السعر')).controller!.text,
      isEmpty,
    );

    await doubleTapClearIcon('وزن العبوة');
    expect(
      tester.widget<TextField>(fieldWithLabel('وزن العبوة')).controller!.text,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('saving an invoice from the page does not share a PDF', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
    });
    final invoiceProvider = InvoiceProvider()
      ..setCustomerName('Test customer')
      ..setInvoiceAction('شراء')
      ..addProduct(
        Product(
          name: 'Rice',
          weight: 5,
          packageWeight: 0,
          numberPackage: 0,
          price: 10,
        ),
      );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: invoiceProvider),
          ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('حفظ'));
    await tester.tap(find.widgetWithText(TextButton, 'حفظ'));
    await tester.pumpAndSettle();

    expect(invoiceProvider.invoices, hasLength(1));
    expect(invoiceProvider.invoices.single.customerName, 'Test customer');
    expect(
      (await SharedPreferences.getInstance()).getString('saved_invoices'),
      isNotNull,
    );
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('saved invoice delete action sits beside the share buttons', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
    });
    final invoiceProvider = InvoiceProvider()
      ..setCustomerName('Test customer')
      ..setInvoiceAction('شراء')
      ..addProduct(
        Product(
          name: 'Rice',
          weight: 5,
          packageWeight: 0,
          numberPackage: 0,
          price: 10,
        ),
      );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: invoiceProvider),
          ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();

    final deleteButton = find.byKey(const ValueKey('delete-saved-invoice'));
    final excelButton = find.byKey(
      const ValueKey('export-current-invoice-excel'),
    );
    final printButton = find.byKey(const ValueKey('print-current-invoice'));
    expect(deleteButton, findsOneWidget);
    expect(excelButton, findsOneWidget);
    expect(printButton, findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.byTooltip('حذف')),
      findsNothing,
    );
    expect(tester.widget<OutlinedButton>(deleteButton).onPressed, isNull);

    await tester.ensureVisible(find.text('حفظ'));
    await tester.tap(find.widgetWithText(TextButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(invoiceProvider.invoices, hasLength(1));
    expect(tester.widget<OutlinedButton>(deleteButton).onPressed, isNotNull);

    await tester.ensureVisible(deleteButton);
    final excelRect = tester.getRect(excelButton);
    final printRect = tester.getRect(printButton);
    final deleteRect = tester.getRect(deleteButton);
    expect((excelRect.center.dy - printRect.center.dy).abs(), lessThan(1));
    expect(excelRect.overlaps(printRect), isFalse);
    expect(deleteRect.top, greaterThan(excelRect.bottom));

    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    expect(find.text('حذف الفاتورة المحفوظة'), findsOneWidget);

    await tester.tap(find.widgetWithText(ElevatedButton, 'حذف'));
    await tester.pumpAndSettle();
    expect(invoiceProvider.invoices, isEmpty);
    // The draft is cleared after deleting, so the action area is gone too.
    expect(deleteButton, findsNothing);
  });

  testWidgets(
    'labeled discount control opens a switchable field and updates the invoice',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'master_products': json.encode(['تمر سيوي']),
      });
      final invoiceProvider = InvoiceProvider()
        ..setCustomerName('Test customer')
        ..setInvoiceAction('شراء')
        ..addProduct(
          Product(
            name: 'Rice',
            weight: 5,
            packageWeight: 0,
            numberPackage: 0,
            price: 10,
          ),
        );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => Language()),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider.value(value: invoiceProvider),
            ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
          ],
          child: MyApp(appRouter: AppRouter()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('إضافة خصم'), findsOneWidget);
      expect(find.byKey(const ValueKey('discount-value')), findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('discount-toggle')));
      await tester.tap(find.byKey(const ValueKey('discount-toggle')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('discount-value')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('discount-mode-switch')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('التبديل إلى نسبة'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'نسبة الخصم',
        ),
        '10',
      );
      await tester.pumpAndSettle();

      expect(find.text('45.00 ج.م'), findsWidgets);
      await tester.ensureVisible(find.text('حفظ'));
      await tester.tap(find.widgetWithText(TextButton, 'حفظ'));
      await tester.pumpAndSettle();

      expect(invoiceProvider.invoices, hasLength(1));
      final stored = invoiceProvider.invoices.single;
      expect(stored.subtotalCost, 50);
      expect(stored.totalCost, 45);
      expect(stored.rest, 45);
      expect(stored.discount!.type.name, 'percent');
      expect(stored.discount!.value, 10);
      expect(stored.discount!.amount, 5);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('payment controls are outside the invoice preview', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewPadding);
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
    });
    final invoiceProvider = InvoiceProvider()..setInvoiceAction('شراء');
    for (var index = 0; index < 8; index++) {
      invoiceProvider.addProduct(
        Product(
          name: 'Product $index',
          weight: 5,
          packageWeight: 0,
          numberPackage: 0,
          price: 10,
        ),
      );
    }
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: invoiceProvider),
          ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('معاينة'), findsOneWidget);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final preview = find.byType(BottomSheet);
    expect(
      find.descendant(of: preview, matching: find.text('تحصيل')),
      findsNothing,
    );
    expect(
      find.descendant(of: preview, matching: find.text('حفظ')),
      findsNothing,
    );
    expect(
      find.descendant(of: preview, matching: find.text('مشاركة')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: preview,
        matching: find.byTooltip('إرسال PDF وإكسل عبر واتساب'),
      ),
      findsNothing,
    );
    final sheetRect = tester.getRect(preview);
    await tester.flingFrom(
      Offset(sheetRect.center.dx, sheetRect.top + 24),
      const Offset(0, 500),
      1200,
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('حفظ')).bottom, lessThanOrEqualTo(776));
    expect(
      tester.getRect(find.byTooltip('إرسال PDF وإكسل عبر واتساب')).bottom,
      lessThanOrEqualTo(776),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('invoice preview shows the current payment amount and actions', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
    });
    final invoiceProvider = InvoiceProvider()
      ..setInvoiceAction('شراء')
      ..addProduct(
        Product(
          name: 'Rice',
          weight: 5,
          packageWeight: 0,
          numberPackage: 0,
          price: 10,
        ),
      );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: invoiceProvider),
          ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();

    final previewButton = find.byType(FloatingActionButton);
    expect(tester.getRect(previewButton).center.dx, greaterThan(180));
    await tester.ensureVisible(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'تحصيل',
      ),
    );
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'تحصيل',
      ),
      '25',
    );
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(previewButton);
    await tester.pumpAndSettle();

    expect(find.text('إجمالي المبلغ: 50.00 ج.م'), findsOneWidget);
    expect(find.text('تحصيل: 25.00 ج.م'), findsOneWidget);
    expect(find.text('الباقي: 25.00 ج.م'), findsOneWidget);

    final saveButton = find.ancestor(
      of: find.text('حفظ'),
      matching: find.byType(TextButton),
    );
    final sendButton = find.ancestor(
      of: find.text('إرسال'),
      matching: find.byType(TextButton),
    );
    final paymentRow = find
        .ancestor(of: saveButton, matching: find.byType(Row))
        .first;
    final paymentRowRect = tester.getRect(paymentRow);
    final saveRect = tester.getRect(saveButton);
    final sendRect = tester.getRect(sendButton);
    expect(saveRect.left, greaterThanOrEqualTo(paymentRowRect.left));
    expect(saveRect.right, lessThanOrEqualTo(paymentRowRect.right));
    expect(sendRect.left, greaterThanOrEqualTo(paymentRowRect.left));
    expect(sendRect.right, lessThanOrEqualTo(paymentRowRect.right));
    expect(saveRect.width, closeTo(sendRect.width, 1));
    expect(find.byTooltip('إرسال PDF وإكسل عبر واتساب'), findsOneWidget);
    expect(saveRect.left, greaterThanOrEqualTo(0));
    expect(sendRect.right, lessThanOrEqualTo(360));
    expect(tester.takeException(), isNull);
  });

  testWidgets('invoice summary can be dismissed by dragging its handle down', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
    });
    final invoiceProvider = InvoiceProvider()
      ..setInvoiceAction('شراء')
      ..addProduct(
        Product(
          name: 'Rice',
          weight: 5,
          packageWeight: 0,
          numberPackage: 0,
          price: 10,
        ),
      );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider.value(value: invoiceProvider),
          ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    final sheetRect = tester.getRect(find.byType(BottomSheet));
    await tester.flingFrom(
      Offset(sheetRect.center.dx, sheetRect.top + 24),
      const Offset(0, 500),
      1200,
    );
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('order entry fits tablet screens without clipping', (
    WidgetTester tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({
      'master_products': json.encode(['تمر سيوي']),
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Language()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => InvoiceProvider()),
          ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
        ],
        child: MyApp(appRouter: AppRouter()),
      ),
    );
    await tester.pumpAndSettle();

    final addButtonText = tester.getRect(find.text('أضف منتج'));
    final addButton = find.ancestor(
      of: find.text('أضف منتج'),
      matching: find.byType(TextButton),
    );
    final addButtonSize = tester.getSize(addButton);
    expect(addButtonText.left, greaterThanOrEqualTo(0));
    expect(addButtonText.right, lessThanOrEqualTo(1280));
    expect(addButtonSize.width, lessThanOrEqualTo(420));
    expect(addButtonSize.height, 52);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'order entry keeps the table and button text readable on mobile',
    (WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({
        'master_products': json.encode(['تمر سيوي']),
      });
      final invoiceProvider = InvoiceProvider()
        ..setInvoiceAction('شراء')
        ..addProduct(
          Product(
            name: 'Rice',
            weight: 5,
            packageWeight: 0,
            numberPackage: 0,
            price: 10,
          ),
        );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => Language()),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider.value(value: invoiceProvider),
            ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
          ],
          child: MyApp(appRouter: AppRouter()),
        ),
      );
      await tester.pumpAndSettle();
      final tableSize = tester.getSize(find.byType(DataTable).first);
      final addButtonText = tester.getRect(find.text('أضف منتج'));
      final addButton = tester.getRect(
        find.ancestor(
          of: find.text('أضف منتج'),
          matching: find.byType(TextButton),
        ),
      );
      expect(tableSize.width, greaterThanOrEqualTo(320));
      expect(addButton.contains(addButtonText.topLeft), isTrue);
      expect(addButton.contains(addButtonText.bottomRight), isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
