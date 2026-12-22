// Standalone marketing website. No workspace, AuthGate or Supabase imports.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'marketing_page.dart';
import 'marketing_handoff.dart';
import 'marketing_policies.dart';
import 'infit_brand.dart';

void main(){
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ErpDemoApp());
}

class ErpDemoApp extends StatelessWidget {
  const ErpDemoApp({super.key});
  static const localTrial=bool.fromEnvironment('INFIT_LOCAL_TRIAL');
  static const staging=bool.fromEnvironment('INFIT_MARKETING_STAGING');
  static const launchApproved=bool.fromEnvironment('INFIT_MARKETING_LAUNCH_APPROVED');
  static const approvedOrigin=String.fromEnvironment('INFIT_MARKETING_ERP_ORIGIN');

  Future<void> access(BuildContext context,{required bool trial}) async{
    // Branches are compile-time gated so the closed public artifact contains
    // neither staging nor localhost destinations.
    Uri? destination;
    if(localTrial&&!staging&&!launchApproved){
      destination=marketingDestination(audience:WebsiteAudience.local,trial:trial);
    } else if(staging&&!localTrial&&!launchApproved){
      destination=marketingDestination(audience:WebsiteAudience.staging,trial:trial,
        privateSignupApproved:const bool.fromEnvironment('INFIT_STAGING_SIGNUP_APPROVED'));
    } else if(launchApproved&&!localTrial&&!staging&&MarketingPolicies.ready){
      destination=marketingDestination(audience:WebsiteAudience.commercial,
        trial:trial,approvedOrigin:approvedOrigin);
    }
    if(destination!=null){
      try{
        if(await launchUrl(destination,webOnlyWindowName:'_self')){
          return;
        }
      }catch(_){
        // A failed handoff must never silently collect credentials on the website.
      }
    }
    if(!context.mounted){return;}
    await showDialog<void>(context:context,builder:(context)=>AlertDialog(
      title:Text(trial?'Start your free trial':'Customer login'),
      content:Text(destination!=null
        ?'We couldn’t open the customer workspace. Please try again when your connection is ready.'
        :localTrial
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
