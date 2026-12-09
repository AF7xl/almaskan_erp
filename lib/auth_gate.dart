import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'live_workspace.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final client = Supabase.instance.client;
  late final StreamSubscription<AuthState> subscription;
  Map<String, dynamic>? member;
  List<Map<String, dynamic>> companies = [];
  bool loading = true;
  String? error;
  int request = 0;
  @override
  void initState() {
    super.initState();
    subscription = client.auth.onAuthStateChange.listen((state) {
      // Token refresh does not change the authenticated identity. Avoid destroying open forms.
      refresh(preserve: state.event == AuthChangeEvent.tokenRefreshed && member != null);
    },
      onError: (Object e) {
        if (!mounted) return;
        request++;
        setState(() { member = null; companies = []; loading = false; error = 'Session unavailable. Retry or sign out.'; });
      });
    refresh();
  }
  Future<void> refresh({bool preserve = false}) async {
    final generation = ++request;
    final user = client.auth.currentUser;
    if (!mounted) return;
    if (!preserve || user == null) {
      setState(() { member = null; companies = []; error = null; loading = user != null; });
    }
    if (user == null) return;
    try {
      final profile = await client.from('erp_members').select('display_name,role,active')
        .eq('user_id', user.id).maybeSingle();
      final valid = profile != null && profile['active'] == true &&
          profile['role'] == 'admin';
      final companyProfiles = valid ? await client.from('erp_company')
          .select('id,short_name,legal_name').order('id') : <Map<String, dynamic>>[];
      if (!mounted || generation != request) return;
      final unchanged = preserve && valid && companyProfiles.isNotEmpty &&
          companies.length == companyProfiles.length &&
          companies.every((c) => companyProfiles.any((p) => p['id'] == c['id']));
      if (unchanged) return;
      setState(() {
        member = valid && companyProfiles.isNotEmpty ? profile : null;
        companies = companyProfiles;
        loading = false;
      });
    } catch (_) {
      if (!mounted || generation != request) return;
      setState(() { member = null; companies = []; error = 'Unable to verify company access. Retry or sign out.'; loading = false; });
    }
  }
  Future<void> signOut() async {
    try {
      await client.auth.signOut();
    } catch (_) {
      if (!mounted) return;
      setState(() { member = null; companies = []; error = 'Sign-out failed. Try again.'; });
    }
  }
  @override
  void dispose() {
    subscription.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (client.auth.currentSession == null && error == null) return const LoginPage();
    final profile = member;
    if (profile == null) {
      return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Text(error ?? 'Your company account has not been activated. Contact the administrator.'),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: refresh, child: const Text('Retry')),
          TextButton(onPressed: signOut, child: const Text('Sign out')),
        ],
      ))));
    }
    return LiveWorkspace(
      key: ValueKey('${client.auth.currentUser?.id}:${companies.map((c) => c['id']).join(',')}'),
      displayName: profile['display_name'] as String,
      companies: companies,
      onSignOut: signOut,
      onRefreshAccess: () => refresh(),
    );
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}
class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false, hidden = true;
  String? message;
  Future<void> login() async {
    if (busy || !(form.currentState?.validate() ?? false)) return;
    setState(() { busy = true; message = null; });
    try {
      await Supabase.instance.client.auth.signInWithPassword(email: email.text.trim(), password: password.text);
    } catch (_) {
      if (mounted) setState(() => message = 'Unable to sign in. Check your credentials or contact your administrator.');
    } finally {
      if (mounted) setState(() { busy = false; password.clear(); });
    }
  }
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440),
      child: Card(child: Padding(padding: const EdgeInsets.all(28),
        child: Form(key: form, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.apartment, size: 48, color: Color(0xFF501425)),
          const SizedBox(height: 16),
          Text('AL MASKAN', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
          const Text('Company workspace · secure sign in', textAlign: TextAlign.center),
          const SizedBox(height: 28),
          TextFormField(controller: email, enabled: !busy, keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Company email'),
            validator: (v) => v == null || !v.contains('@') ? 'Enter your email' : null),
          const SizedBox(height: 14),
          TextFormField(controller: password, enabled: !busy, obscureText: hidden,
            decoration: InputDecoration(labelText: 'Password', suffixIcon: IconButton(
              onPressed: () => setState(() => hidden = !hidden),
              icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined))),
            validator: (v) => v == null || v.isEmpty ? 'Enter your password' : null,
            onFieldSubmitted: (_) => login()),
          if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(message!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 20),
          FilledButton(onPressed: busy ? null : login, child: Text(busy ? 'Signing in…' : 'Sign in')),
          const SizedBox(height: 12),
          const Text('Accounts are issued by the company administrator.', textAlign: TextAlign.center),
        ]))),
      )),
  )));
}
