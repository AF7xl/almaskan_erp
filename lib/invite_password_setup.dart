import 'dart:convert';
import 'package:flutter/material.dart';

/// A signed-in user can set their own Auth password, not activate an ERP
/// account. Server authorization remains independent of this screen.
class InvitePasswordSetup extends StatefulWidget {
  const InvitePasswordSetup({super.key, required this.save, required this.signOut,
    required this.refreshAccess});
  final Future<void> Function(String password) save;
  final Future<void> Function() signOut;
  final Future<void> Function() refreshAccess;

  @override
  State<InvitePasswordSetup> createState() => _InvitePasswordSetupState();
}

class _InvitePasswordSetupState extends State<InvitePasswordSetup> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _message;

  String? _validate(String? value) {
    if (value == null || value.runes.length < 12 ||
        utf8.encode(value).length > 72 || value.trim().isEmpty) {
      return 'Use at least 12 characters and no more than 72 UTF-8 bytes.';
    }
    return null;
  }

  Future<void> _save() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    setState(() { _busy = true; _message = null; });
    try {
      await widget.save(_password.text);
      if (mounted) {
        setState(() {
          _message = 'Password saved. Your company administrator must activate your access.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = 'Unable to save password. Check the requirements or request a new invitation.';
        });
      }
    } finally {
      if (mounted) {
        _password.clear();
        _confirm.clear();
        setState(() => _busy = false);
      }
    }
  }

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460),
        child: Form(key: _form, child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.lock_outline, size: 40),
            const SizedBox(height: 16),
            Text('Finish account setup', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text('Your email is verified. Choose a password if you have not set one yet. Company access is approved separately.'),
            const SizedBox(height: 20),
            AutofillGroup(child: Column(children: [
              TextFormField(controller: _password, enabled: !_busy,
                obscureText: true, autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'New password'),
                validator: _validate),
              const SizedBox(height: 12),
              TextFormField(controller: _confirm, enabled: !_busy,
                obscureText: true, decoration: const InputDecoration(labelText: 'Confirm password'),
                validator: (value) => value != _password.text ? 'Passwords do not match.' : null),
            ])),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving…' : 'Save password')),
            if (_message != null) Padding(padding: const EdgeInsets.only(top: 12),
              child: Text(_message!)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _busy ? null : widget.refreshAccess,
              child: const Text('Check company activation')),
            TextButton(onPressed: _busy ? null : widget.signOut,
              child: const Text('Sign out')),
          ],
        )),
      ),
    )),
  );
}
