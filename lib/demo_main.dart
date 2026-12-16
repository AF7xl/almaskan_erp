// Standalone public marketing website. Legacy filename retained for the
// preview and release scripts. No workspace, AuthGate or Supabase imports.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'marketing_page.dart';
import 'infit_brand.dart';

void main(){
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ErpDemoApp());
}

class ErpDemoApp extends StatelessWidget {
  const ErpDemoApp({super.key});
  static const localTrial=bool.fromEnvironment('INFIT_LOCAL_TRIAL');
  Future<void> access(BuildContext context,{required bool trial}) async{
    // Only the explicitly selected local testing build may open a customer
    // destination. Commercial origin must be approved in a later release.
    if(localTrial){
      try{
        if(await launchUrl(Uri.parse('http://127.0.0.1:3003'),webOnlyWindowName:'_blank')){
          return;
        }
      }catch(_){
        // Use the same explanatory dialog if the local browser cannot open.
      }
      if(!context.mounted){
        return;
      }
    }
    if(!context.mounted){
      return;
    }
    await showDialog<void>(context:context,builder:(context)=>AlertDialog(
      title:Text(trial?'Start your free trial':'Customer login'),
      content:Text(localTrial
        ?'Start the local customer ERP on port 3003 and use a synthetic test account. No hosted access or payment is enabled.'
        :'Free-trial registration opens after customer service acceptance. No personal details or payments are collected on this website.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
    ));
  }
  @override
  Widget build(BuildContext context)=>MaterialApp(
    debugShowCheckedModeBanner:false,
    title:'InfitBooks — From projects to payments',
    theme:ThemeData(useMaterial3:true,fontFamily:'PlusJakartaSans',
      colorScheme:ColorScheme.fromSeed(seedColor:InfitBrand.forest,primary:InfitBrand.forest,secondary:InfitBrand.green),
      scaffoldBackgroundColor:Colors.white),
    home:Builder(builder:(context)=>MarketingPage(onTrial:()=>access(context,trial:true),onLogin:()=>access(context,trial:false))),
  );
}
