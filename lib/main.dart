import 'package:flutter/material.dart';
import 'workspace.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const demo = bool.fromEnvironment('ERP_DEMO');
  if (!demo) {
    await Supabase.initialize(
      url: 'https://njzotqunubczpvhzmysb.supabase.co',
      anonKey: 'sb_publishable_PuX0EuK7AVbq--UVlnLi6w_8XbceJnA',
      debug: false,
    );
  }
  runApp(const AlMaskanApp(demo: demo));
}

class AlMaskanApp extends StatelessWidget {
  const AlMaskanApp({super.key, this.demo = false});
  final bool demo;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF651E30);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Al Maskan ERP',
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
    );
  }
}
