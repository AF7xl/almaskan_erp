// Public demonstration entry point. Do not import main.dart, AuthGate,
// LiveWorkspace, or Supabase. The legacy design preview uses in-memory
// fictional data only. This is not a full-feature customer trial.
import 'package:flutter/material.dart';
import 'erp_theme.dart';
import 'workspace.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ErpDemoApp());
}

class ErpDemoApp extends StatelessWidget {
  const ErpDemoApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'ERP — Sample workspace',
    theme: buildErpTheme(),
    home: const Workspace(),
    builder: (context, child) => Column(
      children: [
        Material(
          color: ErpStyle.sidebar,
          child: const SafeArea(
            bottom: false,
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  'DEMONSTRATION ONLY — Fictional data. Do not enter real business information.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
          ),
        ),
        Expanded(child: child ?? const SizedBox.shrink()),
      ],
    ),
  );
}
