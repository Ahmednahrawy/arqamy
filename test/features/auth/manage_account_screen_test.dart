import 'package:arqamy/features/auth/domain/auth_failure.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/auth/ui/pages/manage_account_screen.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:cupertino_ui/cupertino_ui.dart' as cupertino;
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'fake_auth_repository.dart';

void main() {
  late FakeAuthRepository repository;
  late AuthProvider provider;

  setUp(() {
    repository = FakeAuthRepository();
    addTearDown(repository.dispose);
  });

  Future<void> pumpAccount(
    WidgetTester tester, {
    bool google = false,
    Locale locale = const Locale('en'),
  }) async {
    if (google) {
      await repository.signInWithGoogle();
    } else {
      await repository.signUp(email: 'a@b.co', password: 'password1');
    }
    provider = AuthProvider(repository);
    addTearDown(provider.dispose);
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: provider,
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            cupertino.GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.delegate.supportedLocales,
          home: const ManageAccountScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openDeleteDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('account-delete')));
    await tester.pumpAndSettle();
  }

  bool confirmEnabled(WidgetTester tester) => tester
      .widget<FilledButton>(find.byKey(const ValueKey('account-delete-confirm')))
      .onPressed != null;

  testWidgets('shows the email and the sign-in method', (tester) async {
    await pumpAccount(tester);

    expect(find.text('a@b.co'), findsOneWidget);
    expect(find.text('Email and password'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Google account cannot change its password here', (
    tester,
  ) async {
    await pumpAccount(tester, google: true);

    expect(find.text('Your password is managed by Google.'), findsOneWidget);
    final tile = tester.widget<ListTile>(
      find.byKey(const ValueKey('account-change-password')),
    );
    expect(tile.enabled, isFalse);
  });

  testWidgets('change password sends a reset link', (tester) async {
    await pumpAccount(tester);

    await tester.tap(find.byKey(const ValueKey('account-change-password')));
    await tester.pumpAndSettle();

    expect(repository.passwordResetRequests, ['a@b.co']);
    expect(
      find.text('If an account exists for this email, a reset link has been sent.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed password reset shows the reason', (tester) async {
    await pumpAccount(tester);
    repository.failNextWith = AuthFailureCode.networkUnavailable;

    await tester.tap(find.byKey(const ValueKey('account-change-password')));
    await tester.pumpAndSettle();

    expect(
      find.text('No internet connection. Check your connection and try again.'),
      findsOneWidget,
    );
  });

  testWidgets('cancelling the delete dialog keeps the account', (tester) async {
    await pumpAccount(tester);

    await openDeleteDialog(tester);
    expect(find.text('Delete your account?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(repository.hasAccount('a@b.co'), isTrue);
    expect(provider.isSignedIn, isTrue);
  });

  testWidgets('deleting needs the password to be typed first', (tester) async {
    await pumpAccount(tester);

    await openDeleteDialog(tester);
    expect(confirmEnabled(tester), isFalse);

    await tester.enterText(
      find.byKey(const ValueKey('account-delete-password')),
      'password1',
    );
    await tester.pump();

    expect(confirmEnabled(tester), isTrue);
  });

  testWidgets('the right password deletes the account', (tester) async {
    await pumpAccount(tester);

    await openDeleteDialog(tester);
    await tester.enterText(
      find.byKey(const ValueKey('account-delete-password')),
      'password1',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('account-delete-confirm')));
    await tester.pumpAndSettle();

    expect(provider.isSignedIn, isFalse);
    expect(repository.hasAccount('a@b.co'), isFalse);
    expect(repository.deletedAccounts, ['a@b.co']);
  });

  testWidgets('a wrong password keeps the account and says why', (
    tester,
  ) async {
    await pumpAccount(tester);

    await openDeleteDialog(tester);
    await tester.enterText(
      find.byKey(const ValueKey('account-delete-password')),
      'not-my-password',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('account-delete-confirm')));
    await tester.pumpAndSettle();

    expect(provider.isSignedIn, isTrue);
    expect(repository.hasAccount('a@b.co'), isTrue);
    expect(find.text('Incorrect email or password'), findsOneWidget);
  });

  testWidgets('a Google account confirms through Google, not a password', (
    tester,
  ) async {
    await pumpAccount(tester, google: true);

    await openDeleteDialog(tester);
    expect(find.byKey(const ValueKey('account-delete-password')), findsNothing);
    expect(
      find.text('You will be asked to confirm with Google.'),
      findsOneWidget,
    );
    expect(confirmEnabled(tester), isTrue);

    await tester.tap(find.byKey(const ValueKey('account-delete-confirm')));
    await tester.pumpAndSettle();

    expect(provider.isSignedIn, isFalse);
  });

  testWidgets('renders in Arabic', (tester) async {
    await pumpAccount(tester, locale: const Locale('ar'));

    expect(find.text('حذف الحساب'), findsOneWidget);
    expect(find.text('تغيير كلمة المرور'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}