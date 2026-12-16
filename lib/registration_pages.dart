import 'dart:convert';
import 'package:flutter/material.dart';

/// No payment collection; Auth provider sends confirmation email.
class RegistrationSignup extends StatefulWidget {
  const RegistrationSignup({super.key,required this.signUp});
  final Future<void> Function(String,String) signUp;
  @override
  State<RegistrationSignup> createState()=>_RegistrationSignupState();
}
class _RegistrationSignupState extends State<RegistrationSignup>{
  final email=TextEditingController(),password=TextEditingController(),confirm=TextEditingController();
  bool busy=false;
  String? notice;
  @override
  void dispose(){email.dispose();password.dispose();confirm.dispose();super.dispose();}
  Future<void> submit()async{
    if(busy)return;
    if(!email.text.trim().contains('@')||password.text.runes.length<12||
        utf8.encode(password.text).length>72||password.text!=confirm.text){
      setState(()=>notice='Enter a valid email and matching passwords of at least 12 characters. Keep your password within the supported length.');
      return;
    }
    setState((){busy=true;notice=null;});
    try{
      await widget.signUp(email.text.trim(),password.text);
      if(mounted)setState(()=>notice='If your account can be registered, check your email for a confirmation link, then sign in.');
    }catch(_){
      if(mounted)setState(()=>notice='Registration could not be completed. Try again later.');
    }finally{
      if(mounted)setState((){busy=false;password.clear();confirm.clear();});
    }
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Create account')),
    body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:440),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Request company access',style:Theme.of(context).textTheme.headlineSmall),
        const Text('Verify your email first. Access requires administrator approval. No payment is collected.'),
        const SizedBox(height:20),
        TextField(controller:email,enabled:!busy,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Company email')),
        const SizedBox(height:12),
        TextField(controller:password,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Password')),
        const SizedBox(height:12),
        TextField(controller:confirm,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Confirm password')),
        const SizedBox(height:16),
        if(notice!=null)Text(notice!),
        FilledButton(onPressed:busy?null:submit,child:const Text('Create account')),
      ])))));
}

class RegistrationRequestPage extends StatefulWidget{
  const RegistrationRequestPage({super.key,required this.state,required this.submit,required this.refresh,required this.signOut});
  final String state;
  final Future<void> Function(String,String,String) submit;
  final Future<void> Function() refresh,signOut;
  @override
  State<RegistrationRequestPage> createState()=>_RegistrationRequestPageState();
}
class _RegistrationRequestPageState extends State<RegistrationRequestPage>{
  final legal=TextEditingController(),short=TextEditingController(),owner=TextEditingController();
  bool busy=false;
  String? notice;
  @override
  void dispose(){legal.dispose();short.dispose();owner.dispose();super.dispose();}
  Future<void> send()async{
    if(busy)return;
    if([legal,short,owner].any((c)=>c.text.trim().isEmpty)){
      setState(()=>notice='Complete all company details.');return;
    }
    setState(()=>busy=true);
    try{await widget.submit(legal.text.trim(),short.text.trim(),owner.text.trim());await widget.refresh();}
    catch(_){if(mounted)setState(()=>notice='We couldn’t confirm your request. Check your status before trying again.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Company access'),actions:[
    TextButton(onPressed:busy?null:widget.signOut,child:const Text('Sign out'))]),
    body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:460),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(switch(widget.state){'pending'=>'Awaiting approval','rejected'=>'Request not approved','approved'=>'Company approved',_=>'Company details'},style:Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height:12),
        if(widget.state=='not_requested')...[
          const Text('Provide company details for administrator review. Do not upload documents or banking details.'),
          const SizedBox(height:16),
          TextField(controller:legal,enabled:!busy,maxLength:250,decoration:const InputDecoration(labelText:'Legal company name')),
          TextField(controller:short,enabled:!busy,maxLength:100,decoration:const InputDecoration(labelText:'Short company name')),
          TextField(controller:owner,enabled:!busy,maxLength:150,decoration:const InputDecoration(labelText:'Owner name')),
          FilledButton(onPressed:busy?null:send,child:const Text('Submit access request')),
        ]else const Text('Contact the administrator if you need assistance. Approval alone does not activate a paid plan or free trial.'),
        if(notice!=null)Text(notice!),
        OutlinedButton(onPressed:busy?null:widget.refresh,child:const Text('Refresh status')),
      ])))));
}

class RegistrationQueuePage extends StatefulWidget{
  const RegistrationQueuePage({super.key,required this.load,required this.review,required this.back});
  final VoidCallback back;
  final Future<List<Map<String,dynamic>>> Function() load;
  final Future<void> Function(String,String,String) review;
  @override
  State<RegistrationQueuePage> createState()=>_RegistrationQueuePageState();
}
class _RegistrationQueuePageState extends State<RegistrationQueuePage>{
  late Future<List<Map<String,dynamic>>> feed;
  bool busy=false;
  @override
  void initState(){super.initState();feed=widget.load();}
  Future<void> decide(Map<String,dynamic> row,String decision)async{
    if(busy)return;
    String reference='';
    final result=await showDialog<String>(context:context,builder:(context)=>AlertDialog(
      title:Text(decision=='approved'?'Approve company':'Reject request'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(row['legal_name'].toString()),
        const Text('Verify the company and owner independently. Approval creates an unsubscribed company only.'),
        TextField(maxLength:150,onChanged:(v)=>reference=v,decoration:const InputDecoration(labelText:'Review reference')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
        FilledButton(onPressed:(){if(reference.trim().isNotEmpty)Navigator.pop(context,reference.trim());},child:const Text('Confirm'))]));
    if(!mounted||result==null)return;
    setState(()=>busy=true);
    try{await widget.review(row['request_id'].toString(),decision,result);}
    catch(_){if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('We couldn’t confirm your decision. Refresh the requests before trying again.')));}}
    finally{if(mounted)setState((){busy=false;feed=widget.load();});}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(leading:IconButton(onPressed:busy?null:widget.back,icon:const Icon(Icons.arrow_back)),title:const Text('Company access requests'),actions:[
    IconButton(onPressed:busy?null:()=>setState(()=>feed=widget.load()),icon:const Icon(Icons.refresh))]),
    body:FutureBuilder<List<Map<String,dynamic>>>(future:feed,builder:(context,s){
      if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(s.hasError||!s.hasData)return const Center(child:Text('Request list unavailable.'));
      final rows=s.data!;
      return ListView(padding:const EdgeInsets.all(20),children:[
        const Text('Pending requests (up to 100). Approval and trial activation are separate.'),
        if(rows.isEmpty)const Text('No pending requests.'),
        for(final row in rows)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(row['legal_name'].toString(),style:Theme.of(context).textTheme.titleLarge),
          Text('${row['owner_name']} · ${row['email']}'),
          Wrap(spacing:8,children:[
            FilledButton(onPressed:busy?null:()=>decide(row,'approved'),child:const Text('Approve')),
            OutlinedButton(onPressed:busy?null:()=>decide(row,'rejected'),child:const Text('Reject')),
          ]),
        ]))),
      ]);
    }));
}
