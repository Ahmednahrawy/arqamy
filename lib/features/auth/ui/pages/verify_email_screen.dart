import 'dart:async';

import 'package:arqamy/core/widgets/language_picker_button.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/auth/ui/auth_messages.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Shown to a signed-in email/password account until its address is
/// confirmed. It does not navigate: once [AuthProvider] reports a verified
/// user, `AuthGate` swaps this screen for the app.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({
    super.key,
    this.resendCooldown = const Duration(seconds: 60),
  });

  /// How long the resend button stays disabled after an email was sent.
  final Duration resendCooldown;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen>
    with WidgetsBindingObserver {
  Timer? _cooldownTimer;
  bool _coolingDown = false;
  bool _justSent = false;
  bool _notYet = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cooldownTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the mail app: check without making the user tap.
    if (state == AppLifecycleState.resumed) {
      unawaited(_check(showHint: false));
    }
  }

  Future<void> _check({required bool showHint}) async {
    final provider = context.read<AuthProvider>();
    if (provider.isBusy) return;
    setState(() {
      _justSent = false;
      _notYet = false;
    });

    final ok = await provider.refreshUser();
    if (!mounted) return;
    // When the address is confirmed, the gate replaces this screen first, so
    // reaching this point with an unverified user means it is still pending.
    if (ok && provider.needsEmailVerification && showHint) {
      setState(() => _notYet = true);
    }
  }

  Future<void> _resend() async {
    final provider = context.read<AuthProvider>();
    if (provider.isBusy || _coolingDown) return;
    setState(() {
      _justSent = false;
      _notYet = false;
    });

    final ok = await provider.sendVerificationEmail();
    if (!mounted || !ok) return;
    setState(() {
      _justSent = true;
      _coolingDown = true;
    });
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(widget.resendCooldown, () {
      if (mounted) setState(() => _coolingDown = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final failure = auth.failure;
    final email = auth.user?.email ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.auth_verify_email_title),
        actions: const [LanguagePickerButton()],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.mark_email_read_outlined,
                    size: 48,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    strings.auth_verify_email_title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    strings.auth_verify_email_intro,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    email,
                    key: const ValueKey('verify-email-address'),
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    strings.auth_verify_email_spam_hint,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 24),
                  if (_notYet)
                    _Notice(
                      key: const ValueKey('verify-not-yet'),
                      text: strings.auth_verify_email_not_yet,
                      background: theme.colorScheme.errorContainer,
                      foreground: theme.colorScheme.onErrorContainer,
                    ),
                  if (_justSent)
                    _Notice(
                      key: const ValueKey('verify-sent'),
                      text: strings.auth_verify_email_sent,
                      background: theme.colorScheme.secondaryContainer,
                      foreground: theme.colorScheme.onSecondaryContainer,
                    ),
                  if (failure != null)
                    _Notice(
                      key: const ValueKey('verify-error'),
                      text: authFailureMessage(strings, failure),
                      background: theme.colorScheme.errorContainer,
                      foreground: theme.colorScheme.onErrorContainer,
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const ValueKey('verify-done'),
                    onPressed: auth.isBusy
                        ? null
                        : () => _check(showHint: true),
                    child: auth.isBusy
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(strings.auth_verify_email_done),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    key: const ValueKey('verify-resend'),
                    onPressed: auth.isBusy || _coolingDown ? null : _resend,
                    child: Text(strings.auth_verify_email_resend),
                  ),
                  if (_coolingDown)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        strings.auth_verify_email_wait,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 16),
                  TextButton(
                    key: const ValueKey('verify-sign-out'),
                    onPressed: auth.isBusy
                        ? null
                        : () => context.read<AuthProvider>().signOut(),
                    child: Text(strings.auth_verify_email_use_other),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.text,
    required this.background,
    required this.foreground,
  });

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(text, style: TextStyle(color: foreground)),
        ),
      ),
    );
  }
}