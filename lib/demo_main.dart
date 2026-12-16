// Public demonstration entry point. Do not import main.dart, AuthGate,
// LiveWorkspace, or Supabase. The legacy design preview uses in-memory
// fictional data only. This is not a full-feature customer trial.
import 'package:flutter/material.dart';
import 'erp_theme.dart';
import 'workspace.dart';
import 'marketing_page.dart';
import 'infit_brand.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ErpDemoApp());
}

class ErpDemoApp extends StatelessWidget {
  const ErpDemoApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'InfitBooks — From projects to payments',
    theme: buildErpTheme().copyWith(colorScheme:ColorScheme.fromSeed(seedColor:InfitBrand.forest,primary:InfitBrand.forest,secondary:InfitBrand.green)),
    home: Builder(builder:(context)=>MarketingPage(openWorkspace:(){
      Navigator.of(context).push(MaterialPageRoute<void>(builder:(context)=>Column(children:[
        Material(color:Colors.white,child:Align(alignment:Alignment.centerLeft,
          child:TextButton.icon(onPressed:()=>Navigator.of(context).pop(),
            icon:const Icon(Icons.arrow_back),label:const Text('Back to website')))),
        const Expanded(child:Workspace()),
      ])));
    })),
    builder: (context, child) => Column(
      children: [
        Material(
          color: InfitBrand.forest,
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
