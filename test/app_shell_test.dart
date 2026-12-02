import 'dart:convert';

import 'package:arqamy/config/routes/app_router.dart';
import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/core/providers/theme.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/expensesscreen/providers/expenses_provider.dart';
import 'package:arqamy/features/orderscreen/data/models/invoice.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/features/orderscreen/ui/pages/order_screen.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:arqamy/my_app.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'features/auth/fake_auth_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'MyApp uses a single MaterialApp and ScreenUtilInit across auth and bootstrap',
    (tester) async {
      SharedPreferences.setMockInitialValues({'languageCode': 'en'});
      final repository = FakeAuthRepository();
      addTearDown(repository.dispose);
      repository.confirmEmail('a@b.co');
      await repository.signUp(email: 'a@b.co', password: 'password1');
      await repository.signOut();

      final authProvider = AuthProvider(repository);
      addTearDown(authProvider.dispose);

      final invoice = Invoice(
        id: 'invoice-1',
        customerName: 'Existing customer',
        products: const [],
        totalCost: 100,
        paid: 25,
        rest: 75,
        formattedDate: '2026-11-25',
        formattedTime: '10:00',
        invoiceAction: 'شراء',
        invoiceSerial: 'INV-001',
      );
      final invoiceProvider = InvoiceProvider.withStorageWriter(
        (_) async => true,
        invoiceStorageReader: () async => jsonEncode([invoice.toJson()]),
      );
      addTearDown(invoiceProvider.dispose);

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
            ChangeNotifierProvider(create: (_) => ExpensesProvider()),
          ],
          child: MyApp(
            appRouter: AppRouter(),
            requireAuth: true,
            bootstrapInvoices: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Signed out: single MaterialApp and ScreenUtilInit, showing login.
      expect(find.byType(MaterialApp), findsOneWidget);
      expect(find.byType(ScreenUtilInit), findsOneWidget);
      expect(find.byKey(const ValueKey('login-email')), findsOneWidget);

      // Auth flow navigation works inside the single MaterialApp.
      await tester.tap(find.byKey(const ValueKey('login-create-account')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('signup-email')), findsOneWidget);
      expect(find.byType(MaterialApp), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('signup-have-account')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('login-email')), findsOneWidget);

      // Signing in transitions to bootstrapped Orderscreen with the same MaterialApp.
      await tester.enterText(
        find.byKey(const ValueKey('login-email')),
        'a@b.co',
      );
      await tester.enterText(
        find.byKey(const ValueKey('login-password')),
        'password1',
      );
      await tester.tap(find.byKey(const ValueKey('login-submit')));
      await tester.pumpAndSettle();

      expect(find.byType(MaterialApp), findsOneWidget);
      expect(find.byType(ScreenUtilInit), findsOneWidget);
      expect(find.byType(Orderscreen), findsOneWidget);
      expect(invoiceProvider.invoices, hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );
}
