import 'package:arqamy/config/theme/dark_theme.dart';
import 'package:arqamy/config/theme/light_theme.dart';
import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/core/providers/theme.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/auth/ui/pages/forgot_password_screen.dart';
import 'package:arqamy/features/auth/ui/pages/login_screen.dart';
import 'package:arqamy/features/auth/ui/pages/sign_up_screen.dart';
import 'package:arqamy/features/auth/ui/pages/verify_email_screen.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';

/// Switches between the sign-in flow and the application.
///
/// The auth screens themselves only report what happened, so this gate is the
/// missing app-level piece: it watches [AuthProvider] and shows the login flow
/// until a user is signed in. Sign-out from Settings then returns here too.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.child});

  /// The application to show once a user is signed in.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (auth.canUseApp) return child;
    // The saved session is not known yet: wait instead of flashing the login.
    if (!auth.isReady) return const _AuthLoading();

    // A signed-in email/password account must confirm its address first. The
    // key makes Flutter drop any sign-in routes still on the navigator stack,
    // for example the sign-up page the user just came from.
    final verifying = auth.needsEmailVerification;
    return KeyedSubtree(
      key: ValueKey<bool>(verifying),
      child: _authShell(
        context,
        verifying ? const VerifyEmailScreen() : const _RootAuthFlow(),
      ),
    );
  }

  Widget _authShell(BuildContext context, Widget home) {
    final hasMaterialApp =
        Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        ) !=
        null;
    if (hasMaterialApp) {
      return Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => home),
      );
    }

    final language = context.watch<Language>();
    final theme = context.watch<ThemeProvider>();

    return ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Arqamy',
        themeMode: theme.themeMode,
        theme: lightTheme,
        darkTheme: darkTheme,
        locale: language.currentLocale,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.delegate.supportedLocales,
        builder: (context, child) {
          final direction = language.isArabic
              ? TextDirection.rtl
              : TextDirection.ltr;
          return Directionality(
            textDirection: direction,
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: home,
      ),
    );
  }
}
/// Login as the root route, with sign-up and reset pushed on top of it.
class _RootAuthFlow extends StatelessWidget {
  const _RootAuthFlow();

  @override
  Widget build(BuildContext context) {
    return LoginScreen(
      // The gate swaps to the app as soon as AuthProvider publishes the user.
      onSignedIn: () {},
      onSkip: () => context.read<AuthProvider>().skipSignIn(),
      onCreateAccount: () {
        Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(
            builder: (signUpContext) => SignUpScreen(
              onSignedUp: () {},
              onHaveAccount: () => Navigator.of(signUpContext).pop(false),
            ),
          ),
        );
      },
      onForgotPassword: () {
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (resetContext) => ForgotPasswordScreen(
              onBackToSignIn: () => Navigator.of(resetContext).pop(),
            ),
          ),
        );
      },
    );
  }
}

/// A neutral screen shown for the moment before the saved sign-in state is
/// known, so a returning user does not see the login screen flash by.
class _AuthLoading extends StatelessWidget {
  const _AuthLoading();

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arqamy',
      themeMode: theme.themeMode,
      theme: lightTheme,
      darkTheme: darkTheme,
      home: const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}
