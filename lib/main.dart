import 'dart:async';
import 'dart:ui' show PlatformDispatcher;
import 'incident_monitor.dart';
import 'package:flutter/material.dart';
import 'workspace.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_gate.dart';
import 'erp_theme.dart';
import 'runtime_diagnostics.dart';
import 'erp_environment.dart';

Future<void> main() async {
  const demo=bool.fromEnvironment('ERP_DEMO');
  const target=String.fromEnvironment('ERP_ENV');
  const environment=target==''?(bool.fromEnvironment('ERP_TEST')?'local':'internal'):target;
  final enabled=configureMonitoring(
    dsn:const String.fromEnvironment('SENTRY_DSN'),
    environment:environment,
    demo:demo||target=='demo',
  );
  if(!enabled){
    await _launch(false);
    return;
  }
  // Keep binding initialization and runApp in the same zone, including on web.
  await runZonedGuarded<Future<void>>(() => _launch(true), (error,stack){
    reportFailure(ErpOperation.asynchronous,error,stack);
  });
}

Future<void> _launch(bool monitored) async {
  WidgetsFlutterBinding.ensureInitialized();
  const local=bool.fromEnvironment('ERP_LOCAL_DIAGNOSTICS')&&
      !bool.fromEnvironment('ERP_DEMO')&&String.fromEnvironment('ERP_ENV')!='demo';
  if(local) installRuntimeDiagnostics();
  if(!monitored){
    if(local){
      await runWithStartupDiagnostics(startErp);
    }else{
      await startErp();
    }
    return;
  }
  final previousFramework=FlutterError.onError;
  FlutterError.onError=(details){
    reportFailure(ErpOperation.framework,details.exception,details.stack);
    previousFramework?.call(details);
  };
  final previousPlatform=PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError=(error,stack){
    reportFailure(ErpOperation.platform,error,stack);
    return previousPlatform?.call(error,stack)??false;
  };
  ErrorWidget.builder=(_)=>const Material(child:Center(
    child:Text('This section couldn’t load. Reopen it or contact support.'),
  ));
  if(const bool.fromEnvironment('ERP_SENTRY_TEST')&&const String.fromEnvironment('ERP_ENV')=='local'){
    reportFailure(ErpOperation.connectivityTest,StateError('test'),StackTrace.current);
  }
  await runWithStartupDiagnostics(() async{
    try{
      await startErp();
    }catch(error,stack){
      reportFailure(ErpOperation.startup,error,stack);
      rethrow;
    }
  });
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
      existingStagingApproved:const bool.fromEnvironment('ERP_EXISTING_STAGING_APPROVED'),
    );
    if(const bool.fromEnvironment('ERP_COMMERCIAL_REGISTRATION') &&
        !{ErpEnvironment.local,ErpEnvironment.staging,ErpEnvironment.production}.contains(config.environment)){
      throw const FormatException('Registration requires an isolated commercial or local target');
    }
    const privateSignup=bool.fromEnvironment('ERP_STAGING_SIGNUP_APPROVED');
    const reused=bool.fromEnvironment('ERP_EXISTING_STAGING_APPROVED');
    const registration=bool.fromEnvironment('ERP_COMMERCIAL_REGISTRATION');
    if(privateSignup && !(config.environment==ErpEnvironment.staging && reused && registration)){
      throw const FormatException('Private signup requires approved staging');
    }
    if(reused && registration && !privateSignup){
      throw const FormatException('Existing staging requires private tester access');
    }
    if(const bool.fromEnvironment('ERP_FOUNDER_PREVIEW') &&
        !(config.environment==ErpEnvironment.local ||
          ({ErpEnvironment.staging,ErpEnvironment.production}.contains(config.environment) &&
            const bool.fromEnvironment('ERP_OPERATOR_CONSOLE')))) {
      throw const FormatException('Founder tools require local testing or approved operator access');
    }
    if(const bool.fromEnvironment('ERP_OPERATOR_CONSOLE') &&
        config.environment==ErpEnvironment.demo) {
      throw const FormatException('Operator and demo cannot be combined');
    }
  } catch (error,stack) {
    reportFailure(ErpOperation.configuration,error,stack);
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
      builder: (testMode || staging) ? (context, child) => Column(children: [
        TestEnvironmentNotice(staging:staging),
        Expanded(child: child ?? const SizedBox.shrink()),
      ]) : null,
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
