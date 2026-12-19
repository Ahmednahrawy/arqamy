import 'dart:io';

import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/features/settingscreen/ui/pages/database_diagnostics_screen.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temporaryDirectory;
  late DatabaseSessionHost host;
  late DatabaseSession session;
  late String databasePath;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_database_diagnostics_',
    );
    databasePath =
        '${temporaryDirectory.path}${Platform.pathSeparator}database.sqlite';
    host = await DatabaseSessionHost.open(databasePath: databasePath);
    session = host.session;
  });

  tearDown(() async {
    if (host.state == DatabaseSessionState.failed) {
      session.invoiceProvider.dispose();
      await session.database.close();
    } else {
      await host.close();
    }
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  Future<void> pumpDiagnostics(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<DatabaseSessionHost>.value(
        value: host,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: const DatabaseDiagnosticsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows ready session diagnostics without throwing', (
    WidgetTester tester,
  ) async {
    await pumpDiagnostics(tester);

    expect(find.text('Ready'), findsOneWidget);
    expect(find.text(databasePath), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Session generation'),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Active database operations'),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(find.text('Yes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders recovering and failed states without reading session', (
    WidgetTester tester,
  ) async {
    await pumpDiagnostics(tester);

    await host.beginRestoreRecovery();
    await tester.pumpAndSettle();
    expect(find.text('Recovering'), findsOneWidget);
    expect(find.text('No'), findsOneWidget);
    expect(tester.takeException(), isNull);

    host.failRestoreRecovery();
    await tester.pumpAndSettle();
    expect(find.text('Failed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders the closed state', (WidgetTester tester) async {
    await pumpDiagnostics(tester);

    await host.close();
    await tester.pumpAndSettle();

    expect(find.text('Closed'), findsOneWidget);
    expect(find.text(databasePath), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
