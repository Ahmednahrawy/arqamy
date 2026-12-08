import 'package:arqamy/features/settingscreen/ui/widgets/settings_actions_dropdown.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as fl;
import 'package:cupertino_ui/cupertino_ui.dart' as cupertino;

void main() {
  Future<void> pumpDropdown(
    WidgetTester tester, {
    required bool showDebugOptions,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          S.delegate,
          mui.GlobalMaterialLocalizations.delegate,
          fl.GlobalWidgetsLocalizations.delegate,
          cupertino.GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: SettingsActionsDropdown(
            showDebugOptions: showDebugOptions,
            onSelected: (_) {},
          ),
        ),
      ),
    );
  }

  testWidgets('hides the full database backup action outside debug mode', (
    tester,
  ) async {
    await pumpDropdown(tester, showDebugOptions: false);
    await tester.tap(find.byType(DropdownButton<SettingsAction>));
    await tester.pumpAndSettle();

    expect(find.text('Full database backup (debug)'), findsNothing);
  });

  testWidgets('shows the full database backup action in debug mode', (
    tester,
  ) async {
    await pumpDropdown(tester, showDebugOptions: true);
    await tester.tap(find.byType(DropdownButton<SettingsAction>));
    await tester.pumpAndSettle();

    expect(find.text('Full database backup (debug)'), findsOneWidget);
  });
  testWidgets('selecting the debug action dispatches the backup action', (
    tester,
  ) async {
    SettingsAction? selectedAction;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          S.delegate,
          mui.GlobalMaterialLocalizations.delegate,
          fl.GlobalWidgetsLocalizations.delegate,
          cupertino.GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: SettingsActionsDropdown(
            showDebugOptions: true,
            onSelected: (action) => selectedAction = action,
          ),
        ),
      ),
    );

    await tester.tap(find.byType(DropdownButton<SettingsAction>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Full database backup (debug)').last);
    await tester.pumpAndSettle();

    expect(selectedAction, SettingsAction.fullDatabaseBackup);
  });
}
