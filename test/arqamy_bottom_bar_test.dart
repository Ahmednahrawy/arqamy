import 'package:arqamy/app/widgets/arqamy_bottom_bar.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  MainNavTab? tapped;

  Future<void> pumpBar(
    WidgetTester tester, {
    MainNavTab current = MainNavTab.invoices,
  }) async {
    tapped = null;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          bottomNavigationBar: ArqamyBottomBar(
            currentTab: current,
            onTabSelected: (tab) => tapped = tab,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  FontWeight? weightOf(WidgetTester tester, String label) =>
      tester.widget<Text>(find.text(label)).style?.fontWeight;

  testWidgets('shows the five tab labels', (tester) async {
    await pumpBar(tester);

    for (final label in ['الفواتير', 'المصروفات', 'المخزون', 'العملاء', 'التقارير']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('the selected label is heavier than the others', (tester) async {
    await pumpBar(tester);

    expect(weightOf(tester, 'الفواتير'), FontWeight.w800);
    expect(weightOf(tester, 'العملاء'), FontWeight.w600);
  });

  testWidgets('tapping a tab reports it', (tester) async {
    await pumpBar(tester);

    await tester.tap(find.byKey(const ValueKey('bottom-nav-inventory')));

    expect(tapped, MainNavTab.inventory);
  });

  testWidgets('the bar is 66 logical pixels high', (tester) async {
    await pumpBar(tester);

    final size = tester.getSize(find.byType(ArqamyBottomBar));

    expect(size.height, greaterThanOrEqualTo(66));
  });
}