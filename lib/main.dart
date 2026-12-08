import 'package:arqamy/config/google_sign_in_config.dart';
import 'package:arqamy/config/routes/app_router.dart';
import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/core/database/app_database.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:arqamy/features/customerscreen/data/customer_linking_service.dart';
import 'package:arqamy/features/orderscreen/data/repositories/invoice_repository.dart';
import 'package:arqamy/features/auth/data/firebase_auth_repository.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/expensesscreen/providers/expenses_provider.dart';
import 'package:arqamy/features/orderscreen/providers/invoice_provider.dart';
import 'package:arqamy/core/providers/theme.dart';
import 'package:arqamy/features/settingscreen/providers/invoice_setting_provider.dart';
import 'package:arqamy/my_app.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'firebase_options.dart';

Future<void> main() async {
  // Make sure Flutter is initialized
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  // await Future.delayed(const Duration(milliseconds: 300));
  // Prevent duplicate Firebase initialization
  // Initialize Firebase safely
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint('Firebase initialization error: $e');
  }

  // GoogleSignIn 7 requires initialize() once before any other call. A missing
  // native config only makes the Google button fail with a mapped error; the
  // rest of the app still starts.
  try {
    await GoogleSignIn.instance.initialize(
      serverClientId: googleServerClientId,
    );
  } catch (error) {
    debugPrint('Google Sign-In initialization error: $error');
  }

  final themeProvider = ThemeProvider();
  try {
    await themeProvider.loadTheme();
  } catch (error) {
    debugPrint('Theme preference loading error: $error');
  }

  final databasePath = await CustomerLinkingService.ledgerDatabasePath();
  final invoiceDatabase = await AppDatabase.open(path: databasePath);
  final fullDatabaseBackupService = FullDatabaseBackupService(
    database: invoiceDatabase,
    sourceDatabasePath: databasePath,
  );
  await invoiceDatabase.ensureInitialCurrency();
  final invoiceRepository = DriftInvoiceRepository(
    invoiceDatabase,
    currencyCode: 'EGP',
  );
  final invoiceProvider = InvoiceProvider.withRepository(invoiceRepository);
  final invoiceSettings = InvoiceSettingsProvider();
  try {
    await invoiceSettings.loadSettings();
  } catch (error) {
    debugPrint('Could not load invoice settings: $error');
  }

  final authProvider = AuthProvider(FirebaseAuthRepository());
  try {
    await authProvider.loadSkipPreference();
  } catch (error) {
    debugPrint('Could not load sign-in skip preference: $error');
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => Language()),
        ChangeNotifierProvider.value(value: themeProvider),
        ChangeNotifierProvider.value(value: invoiceProvider),
        Provider<FullDatabaseBackupService>.value(
          value: fullDatabaseBackupService,
        ),
        ChangeNotifierProvider.value(value: invoiceSettings),
        ChangeNotifierProvider.value(value: authProvider),
        ChangeNotifierProvider(create: (_) => ExpensesProvider()),
      ],
      child: MyApp(
        appRouter: AppRouter(),
        requireAuth: true,
        bootstrapInvoices: true,
      ),
    ),
  );
}
