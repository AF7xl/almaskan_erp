import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'mfa_challenge.dart';

// Local-only rollout until server enforcement and account recovery are accepted.
// main.dart rejects ERP_TEST against any non-local Supabase URL.
const mfaSetupTestEnabled=bool.fromEnvironment('ERP_TEST')&&bool.fromEnvironment('ERP_MFA_ENROLLMENT');

class MfaSetupPage extends StatefulWidget{
  const MfaSetupPage({super.key});
  @override
  State<MfaSetupPage> createState()=>_MfaSetupPageState();
}
class _MfaSetupPageState extends State<MfaSetupPage>{
  final auth=Supabase.instance.client.auth;
  final code=TextEditingController();
  late final String? identity=auth.currentUser?.id;
  bool busy=false,complete=false;
  String? factorId,secret,error;
  bool get sameUser=>identity!=null&&auth.currentUser?.id==identity;
  @override
  void dispose(){code.dispose();secret=null;super.dispose();}
  Future<void> start()async{
    if(busy||!mfaSetupTestEnabled||!sameUser||factorId!=null)return;
    setState((){busy=true;error=null;});
    try{
      final user=(await auth.getUser()).user;
      if(user?.id!=identity||!sameUser)throw StateError('Account changed');
      if((user?.factors??[]).any((f)=>f.status.name=='verified')){
        if(mounted)setState(()=>error='An authenticator is already registered. Contact your administrator for recovery.');
        return;
      }
      final result=await auth.mfa.enroll(factorType:FactorType.totp,issuer:'Al Maskan ERP',friendlyName:'ERP authenticator');
      if(!mounted||!sameUser)return;
      final setupSecret=result.totp?.secret;
      if(setupSecret==null||setupSecret.isEmpty){
        // Only discard this attempt if the server confirms it is unverified.
        final current=(await auth.getUser()).user;
        if(sameUser&&current?.id==identity&&(current?.factors??[]).any((f)=>f.id==result.id&&f.status.name=='unverified')){
          await auth.mfa.unenroll(result.id);
        }
        throw StateError('Authenticator setup unavailable');
      }
      if(!mounted||!sameUser)return;
      setState((){factorId=result.id;secret=setupSecret;});
    }catch(_){if(mounted)setState(()=>error='Could not start setup. Try again or contact your administrator.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> confirm()async{
    final id=factorId;
    if(busy||!sameUser||id==null||!validAuthenticatorCode(code.text))return;
    setState((){busy=true;error=null;});
    try{
      await auth.mfa.challengeAndVerify(factorId:id,code:code.text);
      if(!sameUser)throw StateError('Account changed');
      if(mounted)setState((){complete=true;secret=null;factorId=null;});
    }catch(_){if(mounted)setState(()=>error='Verification could not be confirmed. Check your authenticator before retrying.');}
    finally{if(mounted)setState((){busy=false;code.clear();});}
  }
  Future<void> cancel()async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final id=factorId;
      if(id!=null&&sameUser){
        final user=(await auth.getUser()).user;
        if(user?.id!=identity||!sameUser)throw StateError('Account changed');
        final unverified=(user?.factors??[]).any((f)=>f.id==id&&f.status.name=='unverified');
        if(unverified){await auth.mfa.unenroll(id);}
      }
      if(mounted)Navigator.pop(context);
    }catch(_){if(mounted)setState(()=>error='Could not confirm cancellation. Contact your administrator.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy&&factorId==null,child:Scaffold(
    appBar:AppBar(title:const Text('Two-step verification')),
    body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:460),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Icon(Icons.security,size:40),
      const SizedBox(height:20),
      if(complete)...[
        const Text('Authenticator verified. Keep access to your authenticator app.'),
        FilledButton(onPressed:()=>Navigator.pop(context),child:const Text('Done')),
      ]else if(!mfaSetupTestEnabled)...[
        const Text('Authenticator setup is not available yet.'),
      ]else if(secret==null)...[
        const Text('Add an authenticator to protect your account. Make sure you can recover access before continuing.'),
        const SizedBox(height:16),
        FilledButton(onPressed:busy?null:start,child:const Text('Set up authenticator')),
      ]else...[
        const Text('In your authenticator app, add a time-based account using the setup key below. Keep the key private.'),
        const SizedBox(height:12),
        SelectableText(secret!,style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:16),
        TextField(controller:code,enabled:!busy,keyboardType:TextInputType.number,autocorrect:false,enableSuggestions:false,inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(6)],decoration:const InputDecoration(labelText:'Six-digit verification code'),onChanged:(_)=>setState((){})),
        const SizedBox(height:12),
        FilledButton(onPressed:busy||!validAuthenticatorCode(code.text)?null:confirm,child:const Text('Verify authenticator')),
        TextButton(onPressed:busy?null:cancel,child:const Text('Cancel setup')),
      ],
      if(busy)const LinearProgressIndicator(),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ])))),
  ));
}
