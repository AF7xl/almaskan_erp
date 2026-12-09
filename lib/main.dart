import 'package:flutter/material.dart';
import 'workspace.dart';

void main() => runApp(const AlMaskanApp());

class AlMaskanApp extends StatelessWidget {
  const AlMaskanApp({super.key});

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF183A36);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Al Maskan ERP',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: ink),
        scaffoldBackgroundColor: const Color(0xFFF5F6F3),
        dividerColor: const Color(0xFFE2E7E1),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      home: const Workspace(),
    );
  }
}
