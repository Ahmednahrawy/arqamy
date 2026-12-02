import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/features/auth/domain/auth_failure.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/auth/ui/pages/verify_email_screen.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:cupertino_ui/cupertino_ui.dart' as cupertino;
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_auth_repository.dart';

void main() {
  late FakeAuthRepository repository;
  late AuthProvider provider;

  setUp(() {
    SharedPreferences.setMockInitialValues({'languageCode': 'en'});
    repository = FakeAuthRepository();
    addTearDown(repository.dispose);
  });

  Future<void> pumpVerify(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    Duration cooldown = const Duration(seconds: 60),
  }) async {
    await repository.signUp(email: 'a@b.co', password: 'password1');
    provider = AuthProvider(repository);
    addTearDown(provider.dispose);
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: provider),
          ChangeNotifierProvider(create: (_) => Language()),
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            cupertino.GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: VerifyEmailScreen(resendCooldown: cooldown),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool resendEnabled(WidgetTester tester) =>
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('verify-resend')))
          .onPressed !=
      null;

  testWidgets('shows the address and the actions', (tester) async {
    await pumpVerify(tester);

    expect(find.byKey(const ValueKey('verify-email-address')), findsOneWidget);
    expect(find.text('a@b.co'), findsOneWidget);
    expect(find.byKey(const ValueKey('verify-done')), findsOneWidget);
    expect(find.byKey(const ValueKey('verify-resend')), findsOneWidget);
    expect(find.byKey(const ValueKey('verify-sign-out')), findsOneWidget);
    expect(resendEnabled(tester), isTrue);
  });

  testWidgets('resend sends an email, waits, then re-enables', (tester) async {
    await pumpVerify(tester, cooldown: const Duration(seconds: 5));

    await tester.tap(find.byKey(const ValueKey('verify-resend')));
    await tester.pumpAndSettle();

    expect(repository.verificationEmailsSent, ['a@b.co']);
    expect(find.byKey(const ValueKey('verify-sent')), findsOneWidget);
    expect(resendEnabled(tester), isFalse);

    await tester.pump(const Duration(seconds: 6));
    await tester.pump();

    expect(resendEnabled(tester), isTrue);
  });

  testWidgets('a failed resend shows an error and does not start the wait', (
    tester,
  ) async {
    await pumpVerify(tester);
    repository.failNextWith = AuthFailureCode.tooManyRequests;

    await tester.tap(find.byKey(const ValueKey('verify-resend')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('verify-error')), findsOneWidget);
    expect(find.text('Too many attempts. Try again later.'), findsOneWidget);
    expect(find.byKey(const ValueKey('verify-sent')), findsNothing);
    expect(resendEnabled(tester), isTrue);
  });

  testWidgets('"done" before confirming shows the hint', (tester) async {
    await pumpVerify(tester);

    await tester.tap(find.byKey(const ValueKey('verify-done')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('verify-not-yet')), findsOneWidget);
    expect(provider.needsEmailVerification, isTrue);
  });

  testWidgets('returning to the app checks the address by itself', (
    tester,
  ) async {
    await pumpVerify(tester);
    repository.confirmEmail('a@b.co');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(provider.needsEmailVerification, isFalse);
    expect(find.byKey(const ValueKey('verify-not-yet')), findsNothing);
  });

  testWidgets('renders in Arabic', (tester) async {
    await pumpVerify(tester, locale: const Locale('ar'));

    expect(find.text('تأكيد البريد الإلكتروني'), findsWidgets);
    expect(find.text('لقد أكدت بريدي الإلكتروني'), findsOneWidget);
    expect(find.text('إعادة إرسال الرسالة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
