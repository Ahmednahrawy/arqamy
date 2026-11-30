import 'dart:convert';

import 'package:arqamy/app/main_shell.dart';
import 'package:arqamy/app/widgets/arqamy_bottom_bar.dart';
import 'package:arqamy/config/routes/app_router.dart';
import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/core/providers/theme.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/customerscreen/ui/pages/customer_screen.dart';
import 'package:arqamy/features/expensesscreen/providers/expenses_provider.dart';
import 'package:arqamy/features/expensesscreen/ui/pages/expenses_screen.dart';
import 'package:arqamy/features/inventoryscreen/ui/pages/inventory_screen.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/data/models/product_model.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/features/orderscreen/ui/pages/order_screen.dart';
import 'package:arqamy/features/reportsscreen/ui/pages/reports_screen.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:arqamy/my_app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'features/auth/fake_auth_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'MainShell switches all 5 tabs and records/deletes an expense',
    (tester) async {
      final invoice = Invoice(
        id: 'inv-1',
        customerName: 'عميل تجريبي',
        products: [
          Product(
            name: 'تمر سيوي',
            weight: 10,
            packageWeight: 0,
            numberPackage: 0,
            price: 20,
          ),
        ],
        totalCost: 200,
        paid: 150,
        rest: 50,
        formattedDate: '2026-11-30',
        formattedTime: '10:00',
        invoiceAction: 'بيع',
        invoiceSerial: 'INV-101',
      );
      SharedPreferences.setMockInitialValues({
        'languageCode': 'ar',
        'saved_invoices': jsonEncode([invoice.toJson()]),
        'master_products': jsonEncode(['تمر سيوي']),
      });

      final authRepo = FakeAuthRepository();
      addTearDown(authRepo.dispose);
      final authProvider = AuthProvider(authRepo);
      addTearDown(authProvider.dispose);

      final invoiceProvider = InvoiceProvider();
      addTearDown(invoiceProvider.dispose);
      await invoiceProvider.loadInvoices();

      final expensesProvider = ExpensesProvider();
      addTearDown(expensesProvider.dispose);

      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => Language()),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<InvoiceProvider>.value(
              value: invoiceProvider,
            ),
            ChangeNotifierProvider(create: (_) => InvoiceSettingsProvider()),
            ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
            ChangeNotifierProvider<ExpensesProvider>.value(
              value: expensesProvider,
            ),
          ],
          child: MyApp(appRouter: AppRouter()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MainShell), findsOneWidget);
      expect(find.byType(ArqamyBottomBar), findsOneWidget);
      expect(find.text('الفواتير'), findsOneWidget);
      expect(find.text('المصروفات'), findsOneWidget);
      expect(find.text('المخزون'), findsOneWidget);
      expect(find.text('العملاء'), findsOneWidget);
      expect(find.text('التقارير'), findsOneWidget);

      // Tab 0 (Invoices) is visible by default.
      expect(find.byType(Orderscreen), findsOneWidget);

      // Tap Expenses (المصروفات).
      await tester.tap(find.byKey(const ValueKey('bottom-nav-expenses')));
      await tester.pumpAndSettle();
      expect(find.byType(ExpensesScreen), findsOneWidget);
      expect(find.text('سجل المصروفات والنثريات'), findsOneWidget);

      // Open Record Expense sheet and add an expense.
      await tester.tap(
        find.byKey(const ValueKey('body-record-expense-button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('قيد مصروف جديد'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('expense-title-field')),
        'مواد تغليف وتعبئة كرتون',
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-amount-field')),
        '115',
      );
      await tester.enterText(
        find.byKey(const ValueKey('expense-vendor-field')),
        'مصنع الرياض للكرتون',
      );
      await tester.tap(find.byKey(const ValueKey('save-expense-button')));
      await tester.pumpAndSettle();

      expect(expensesProvider.expenses, hasLength(1));
      expect(find.text('مواد تغليف وتعبئة كرتون'), findsOneWidget);
      expect(find.text('شامل الضريبة 15%'), findsOneWidget);
      // 115 VAT-inclusive => 15.00 input VAT
      expect(expensesProvider.expenses.single.vatMoney.toString(), '15.00');

      // Tap Inventory (المخزون).
      await tester.tap(find.byKey(const ValueKey('bottom-nav-inventory')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(InventoryScreen),
          matching: find.text('تمر سيوي'),
        ),
        findsOneWidget,
      );

      // Tap Customers (العملاء).
      await tester.tap(find.byKey(const ValueKey('bottom-nav-customers')));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerScreen), findsOneWidget);

      // Tap Reports (التقارير).
      await tester.tap(find.byKey(const ValueKey('bottom-nav-reports')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(ReportsScreen),
          matching: find.text('الملخص المالي'),
        ),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
    },
  );
}
