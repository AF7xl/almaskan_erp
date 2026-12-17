import 'package:flutter/material.dart';
import 'workspace.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_gate.dart';
import 'erp_theme.dart';
import 'runtime_diagnostics.dart';
import 'erp_environment.dart';
import 'infit_assistant.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const diagnostics = bool.fromEnvironment('ERP_LOCAL_DIAGNOSTICS');
  const demo = bool.fromEnvironment('ERP_DEMO');
  if (diagnostics && !demo) {
    installRuntimeDiagnostics();
    await runWithStartupDiagnostics(startErp);
  } else {
    await startErp();
  }
}

Future<void> startErp() async {
  const legacyTest=bool.fromEnvironment('ERP_TEST');
  const legacyDemo=bool.fromEnvironment('ERP_DEMO');
  const target=String.fromEnvironment('ERP_ENV');
  const url=String.fromEnvironment('ERP_BACKEND_URL');
  const key=String.fromEnvironment('ERP_BACKEND_PUBLIC_KEY');
  const legacyUrl=String.fromEnvironment('ERP_TEST_URL');
  const legacyKey=String.fromEnvironment('ERP_TEST_KEY');
  late final ErpEnvironmentConfig config;
  try {
    if ((url.isNotEmpty||key.isNotEmpty)&&(legacyUrl.isNotEmpty||legacyKey.isNotEmpty)) {
      throw const FormatException('Mixed backend configuration');
    }
    config=ErpEnvironmentConfig.resolve(
      target:target,legacyTest:legacyTest,legacyDemo:legacyDemo,
      url:url.isNotEmpty?url:legacyUrl,key:key.isNotEmpty?key:legacyKey,
      projectRef:const String.fromEnvironment('ERP_PROJECT_REF'),
      otherHostedRef:const String.fromEnvironment('ERP_OTHER_HOSTED_REF'),
    );
    if(const bool.fromEnvironment('ERP_COMMERCIAL_REGISTRATION') &&
        !{ErpEnvironment.local,ErpEnvironment.staging,ErpEnvironment.production}.contains(config.environment)){
      throw const FormatException('Registration requires an isolated commercial or local target');
    }
    if(const bool.fromEnvironment('ERP_OPERATOR_CONSOLE') &&
        config.environment==ErpEnvironment.demo) {
      throw const FormatException('Operator and demo cannot be combined');
    }
  } catch (_) {
    runApp(const MaterialApp(home:Scaffold(body:Center(
      child:Text('We couldn’t open your workspace. Please contact support.'),
    ))));
    return;
  }
  final demo=config.environment==ErpEnvironment.demo;
  if(!demo){
    await Supabase.initialize(url:config.url,anonKey:config.publicKey,debug:false);
  }
  runApp(AlMaskanApp(demo:demo,testMode:config.environment==ErpEnvironment.local,
    staging:config.environment==ErpEnvironment.staging));
}

class AlMaskanApp extends StatelessWidget {
  const AlMaskanApp({super.key, this.demo = false, this.testMode = false, this.staging = false});
  final bool demo, testMode, staging;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: testMode ? 'InfitBooks — Local test' : staging ? 'InfitBooks — Staging' : 'InfitBooks',
      theme: buildErpTheme(),
      home: demo ? const Workspace() : const AuthGate(),
      builder:(context,child){
        final content=child??const SizedBox.shrink();
        final workspace=demo?content:InfitGuideHost(child:content);
        return testMode||staging?Column(children:[
          TestEnvironmentNotice(staging:staging),
          Expanded(child:workspace),
        ]):workspace;
      },
    );
  }
}

/// Always distinguish non-production data, without inheriting the fallback
/// debug text style above the Navigator's Material surfaces.
class TestEnvironmentNotice extends StatelessWidget {
  const TestEnvironmentNotice({super.key,required this.staging});
  final bool staging;
  @override
  Widget build(BuildContext context)=>Material(
    color:ErpStyle.sidebar,
    child:SafeArea(bottom:false,child:SizedBox(width:double.infinity,
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),
        child:Text(staging?'Staging · Test data only':'Test mode · Test data only',
          textAlign:TextAlign.center,
          style:const TextStyle(fontFamily:'PlusJakartaSans',fontSize:11,
            height:1.4,color:Colors.white,fontWeight:FontWeight.w500,
            decoration:TextDecoration.none),
        ),
      ),
    )),
  );
}
