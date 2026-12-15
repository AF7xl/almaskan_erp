import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

bool validAuthenticatorCode(String code)=>RegExp(r'^[0-9]{6}$').hasMatch(code);

class MfaChallenge extends StatefulWidget {
  const MfaChallenge({super.key,required this.factors,required this.verify,required this.signOut});
  final Map<String,String> factors;
  final Future<void> Function(String factor,String code) verify;
  final Future<void> Function() signOut;
  @override
  State<MfaChallenge> createState()=>_MfaChallengeState();
}
class _MfaChallengeState extends State<MfaChallenge>{
  final code=TextEditingController();
  String? factor,error;
  bool busy=false;
  @override
  void initState(){super.initState();factor=widget.factors.keys.firstOrNull;}
  @override
  void dispose(){code.dispose();super.dispose();}
  Future<void> submit() async{
    final selected=factor;
    if(busy||selected==null||!validAuthenticatorCode(code.text))return;
    setState((){busy=true;error=null;});
    try{await widget.verify(selected,code.text);}
    catch(_){if(mounted)setState(()=>error='Verification failed. Enter a new code and try again.');}
    finally{if(mounted)setState((){busy=false;code.clear();});}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Icon(Icons.lock_outline,size:40),
    const SizedBox(height:16),
    Text('Verify your sign-in',style:Theme.of(context).textTheme.headlineSmall,textAlign:TextAlign.center),
    const SizedBox(height:12),
    if(widget.factors.isEmpty)
      const Text('No supported authenticator is available. Contact your administrator to recover access.')
    else ...[
      const Text('Enter the six-digit code from your authenticator app.'),
      const SizedBox(height:12),
      if(widget.factors.length>1)DropdownButtonFormField<String>(value:factor,decoration:const InputDecoration(labelText:'Authenticator'),items:widget.factors.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:busy?null:(v)=>setState(()=>factor=v)),
      TextField(key:const ValueKey('mfa-code'),controller:code,enabled:!busy,keyboardType:TextInputType.number,autocorrect:false,enableSuggestions:false,inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(6)],decoration:const InputDecoration(labelText:'Verification code'),onSubmitted:(_)=>submit(),onChanged:(_)=>setState((){})),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      const SizedBox(height:16),
      FilledButton(onPressed:busy||!validAuthenticatorCode(code.text)?null:submit,child:Text(busy?'Verifying…':'Verify')),
    ],
    TextButton(onPressed:busy?null:widget.signOut,child:const Text('Sign out')),
  ])))));
}
