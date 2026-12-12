import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_handler.dart';
import '../widgets/new_password_fields.dart';

class PasswordScreen extends StatefulWidget {
  const PasswordScreen({
    super.key,
    required this.client,
    this.recovery = false,
  });
  final SupabaseClient client;
  final bool recovery;
  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  bool get _ready =>
      NewPasswordFields.valid(_password.text, _confirmation.text);

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_ready) return;
    setState(() => _busy = true);
    try {
      final auth = widget.client.auth;
      await auth.updateUser(UserAttributes(password: _password.text));
      if (widget.recovery) await auth.signOut(scope: SignOutScope.local);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.recovery
                ? 'Password saved. Sign in with your new password.'
                : 'Password changed.',
          ),
        ),
      );
      if (widget.recovery) {
        context.go(AppRoutes.login);
      } else {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppErrorHandler.friendlyMessage(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.recovery ? 'Reset password' : 'Change password'),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          NewPasswordFields(
            password: _password,
            confirmation: _confirmation,
            enabled: !_busy,
          ),
          const SizedBox(height: 24),
          ListenableBuilder(
            listenable: Listenable.merge([_password, _confirmation]),
            builder: (context, child) => GradientButton(
              text: 'Save password',
              isLoading: _busy,
              onPressed: _ready && !_busy ? _save : null,
            ),
          ),
        ],
      ),
    ),
  );
}
