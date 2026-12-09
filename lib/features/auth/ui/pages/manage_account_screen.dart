import 'package:arqamy/app/widgets/arqamy_app_bar.dart';
import 'package:arqamy/features/auth/domain/auth_failure.dart';
import 'package:arqamy/features/auth/domain/auth_user.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/auth/ui/auth_messages.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The signed-in user's account: email, sign-in method, change password and
/// account deletion. Deleting the account does not touch data on the device.
class ManageAccountScreen extends StatelessWidget {
  const ManageAccountScreen({super.key});

  Future<void> _changePassword(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final email = auth.user?.email;
    if (email == null || auth.isBusy) return;
    final strings = S.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final ok = await auth.sendPasswordReset(email: email);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? strings.auth_reset_link_sent
              : authFailureMessage(
                  strings,
                  auth.failure ?? AuthFailureCode.unknown,
                ),
        ),
      ),
    );
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final user = auth.user;
    if (user == null || auth.isBusy) return;
    final strings = S.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final request = await showDialog<_DeleteRequest>(
      context: context,
      builder: (_) => _DeleteAccountDialog(
        usesPassword: user.signInMethod == AuthSignInMethod.emailPassword,
      ),
    );
    if (request == null) return;

    // On success the signed-out state sends the user back to the login
    // screen through the auth gate, so there is nothing to do afterwards.
    final ok = await auth.deleteAccount(password: request.password);
    if (!ok) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            authFailureMessage(
              strings,
              auth.failure ?? AuthFailureCode.unknown,
            ),
          ),
        ),
      );
    }
  }

  String _methodLabel(S strings, AuthSignInMethod? method) {
    switch (method) {
      case AuthSignInMethod.emailPassword:
        return strings.account_method_email;
      case AuthSignInMethod.google:
        return strings.account_method_google;
      case AuthSignInMethod.other:
      case null:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    final usesPassword = user?.signInMethod == AuthSignInMethod.emailPassword;

    return Scaffold(
      appBar: ArqamyAppBar(
        title: strings.account_manage_title,
        showDrawerButton: false,
      ),
      body: ListView(
        children: [
          if (auth.isBusy) const LinearProgressIndicator(),
          ListTile(
            leading: const Icon(Icons.email_outlined),
            title: Text(strings.auth_email),
            subtitle: Text(user?.email ?? '', textDirection: TextDirection.ltr),
          ),
          ListTile(
            leading: const Icon(Icons.login),
            title: Text(strings.account_sign_in_method),
            subtitle: Text(_methodLabel(strings, user?.signInMethod)),
          ),
          ListTile(
            key: const ValueKey('account-change-password'),
            leading: const Icon(Icons.lock_reset),
            title: Text(strings.account_change_password),
            subtitle: Text(
              usesPassword
                  ? strings.account_change_password_hint
                  : strings.account_change_password_google,
            ),
            enabled: usesPassword && !auth.isBusy,
            onTap: () => _changePassword(context),
          ),
          const Divider(),
          ListTile(
            key: const ValueKey('account-delete'),
            leading: Icon(
              Icons.delete_forever_outlined,
              color: theme.colorScheme.error,
            ),
            title: Text(
              strings.account_delete,
              style: TextStyle(color: theme.colorScheme.error),
            ),
            enabled: !auth.isBusy,
            onTap: () => _deleteAccount(context),
          ),
        ],
      ),
    );
  }
}

class _DeleteRequest {
  const _DeleteRequest(this.password);

  /// The password typed to confirm, or null for a Google account.
  final String? password;
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.usesPassword});

  final bool usesPassword;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  bool get _canConfirm =>
      !widget.usesPassword || _passwordController.text.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final strings = S.of(context);
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text(strings.account_delete_title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(strings.account_delete_body),
            const SizedBox(height: 16),
            if (widget.usesPassword)
              TextField(
                key: const ValueKey('account-delete-password'),
                controller: _passwordController,
                obscureText: true,
                autofocus: true,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: strings.auth_password,
                  helperText: strings.account_delete_password_hint,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              )
            else
              Text(strings.account_delete_google_note),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          key: const ValueKey('account-delete-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: _canConfirm
              ? () => Navigator.pop(
                  context,
                  _DeleteRequest(
                    widget.usesPassword ? _passwordController.text : null,
                  ),
                )
              : null,
          child: Text(strings.account_delete_confirm),
        ),
      ],
    );
  }
}