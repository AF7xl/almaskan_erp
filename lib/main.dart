import 'package:flutter/material.dart';
import 'workspace.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const demo = bool.fromEnvironment('ERP_DEMO');
  const testMode = bool.fromEnvironment('ERP_TEST');
  const testUrl = String.fromEnvironment('ERP_TEST_URL');
  const testKey = String.fromEnvironment('ERP_TEST_KEY');
  if (testMode && !demo) {
    final uri = Uri.tryParse(testUrl);
    if (uri == null || uri.scheme != 'http' ||
        !{'127.0.0.1', 'localhost'}.contains(uri.host) ||
        uri.port != 54321 || testKey.isEmpty) {
      runApp(const MaterialApp(home: Scaffold(body: Center(child: Text('Test configuration invalid. A local Supabase URL and public key are required.')))));
      return;
    }
  }
  if (!demo) {
    await Supabase.initialize(
      url: testMode ? testUrl : 'https://njzotqunubczpvhzmysb.supabase.co',
      anonKey: testMode ? testKey : 'sb_publishable_PuX0EuK7AVbq--UVlnLi6w_8XbceJnA',
      debug: false,
    );
  }
  runApp(const AlMaskanApp(demo: demo, testMode: testMode));
}

class AlMaskanApp extends StatelessWidget {
  const AlMaskanApp({super.key, this.demo = false, this.testMode = false});
  final bool demo, testMode;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF651E30);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: testMode ? 'Al Maskan ERP — TEST' : 'Al Maskan ERP',
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Lato',
        textTheme: const TextTheme(
          displayLarge: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.8),
          headlineLarge: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.6),
          headlineMedium: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.4),
          titleLarge: TextStyle(fontWeight: FontWeight.w700),
          titleMedium: TextStyle(fontWeight: FontWeight.w700),
          bodyLarge: TextStyle(height: 1.35),
          bodyMedium: TextStyle(height: 1.35),
          labelLarge: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.1),
        ),
        colorScheme: ColorScheme.fromSeed(seedColor: ink),
        scaffoldBackgroundColor: const Color(0xFFFAF6F6),
        dividerColor: const Color(0xFFEADDE0),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      home: demo ? const Workspace() : const AuthGate(),
      builder: testMode ? (context, child) => Column(children: [
        Container(color: const Color(0xFF651E30), width: double.infinity,
          padding: const EdgeInsets.all(6), child: const Text('LOCAL TEST DATABASE — synthetic data only',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
        Expanded(child: child ?? const SizedBox.shrink()),
      ]) : null,
    );
  }
}
