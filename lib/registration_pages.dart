import 'dart:convert';
import 'package:flutter/material.dart';
import 'erp_theme.dart';

/// No payment collection; Auth provider sends confirmation email.
class RegistrationSignup extends StatefulWidget {
  const RegistrationSignup({super.key,required this.signUp,this.onBack});
  final VoidCallback? onBack;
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
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Create account'),leading:widget.onBack==null?null:IconButton(tooltip:'Back to sign in',onPressed:busy?null:widget.onBack,icon:const Icon(Icons.arrow_back))),
    body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:440),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const ErpPageBanner(title:'Request company access',description:'Verify your email first. Access requires administrator approval. No payment is collected.',icon:Icons.person_add_alt_1_outlined),
        const SizedBox(height:20),
        TextField(controller:email,enabled:!busy,keyboardType:TextInputType.emailAddress,decoration:const InputDecoration(labelText:'Company email')),
        const SizedBox(height:12),
        TextField(controller:password,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Password')),
        const SizedBox(height:12),
        TextField(controller:confirm,enabled:!busy,obscureText:true,decoration:const InputDecoration(labelText:'Confirm password')),
        const SizedBox(height:16),
        if(notice!=null)Text(notice!),
        FilledButton(onPressed:busy?null:submit,child:const Text('Create account')),
        if(widget.onBack!=null)TextButton(onPressed:busy?null:widget.onBack,child:const Text('Already have an account? Sign in')),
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
        ErpPageBanner(title:switch(widget.state){'pending'=>'Awaiting approval','rejected'=>'Request not approved','approved'=>'Company approved',_=>'Company details'},description:widget.state=='not_requested'?'Tell us about your business.':'Check the status of your company access.',icon:Icons.business_outlined),
        const SizedBox(height:12),
        if(widget.state=='not_requested')...[
          const Text('Provide company details for administrator review. Do not upload documents or banking details.'),
          const SizedBox(height:16),
          TextField(controller:legal,enabled:!busy,maxLength:250,decoration:const InputDecoration(labelText:'Legal company name')),
          TextField(controller:short,enabled:!busy,maxLength:100,decoration:const InputDecoration(labelText:'Short company name')),
          TextField(controller:owner,enabled:!busy,maxLength:150,decoration:const InputDecoration(labelText:'Owner name')),
          FilledButton(onPressed:busy?null:send,child:const Text('Submit access request')),
        ]else const Text('Contact the administrator if you need assistance. Approval never starts a paid plan. If the free-trial policy is enabled, access is granted on approval.'),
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
  String query='';
  String? notice;
  @override
  void initState(){super.initState();feed=widget.load();}

  Future<void> decide(Map<String,dynamic> row,String decision)async{
    if(busy)return;
    String reference='';
    final result=await showDialog<String>(context:context,builder:(context)=>StatefulBuilder(
      builder:(context,update)=>AlertDialog(
      title:Text(decision=='approved'?'Approve company':'Reject request'),
      content:SingleChildScrollView(child:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(row['legal_name'].toString(),style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:8),
          Text('${row['owner_name']} · ${row['email']}'),
          const SizedBox(height:12),
          Text(decision=='approved'?'Verify the company and owner independently. Approval creates the company. If the launch trial policy is enabled, free access starts automatically; otherwise grant access separately. No charge is made.':
            'Verify the application independently before rejecting. The applicant will not receive company access.'),
          const SizedBox(height:14),
          TextField(maxLength:150,onChanged:(v)=>update(()=>reference=v),
            decoration:const InputDecoration(labelText:'Review reference',helperText:'Do not enter passwords or sensitive details.'),),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
        FilledButton(onPressed:reference.trim().isEmpty?null:()=>Navigator.pop(context,reference.trim()),
          child:const Text('Confirm'))])));
    if(!mounted||result==null)return;
    setState((){busy=true;notice=null;});
    try{
      await widget.review(row['request_id'].toString(),decision,result);
      if(mounted)setState(()=>notice=decision=='approved'?'Company approved. Check Subscriptions to confirm free access.':'Request rejected.');
    }
    catch(_){if(mounted)setState(()=>notice='We couldn’t confirm your decision. Check the refreshed requests before trying again.');}
    finally{if(mounted)setState((){busy=false;feed=widget.load();});}
  }

  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(
    leading:IconButton(tooltip:'Back to admin overview',onPressed:busy?null:widget.back,icon:const Icon(Icons.arrow_back)),
    title:const Text('Registration requests'),actions:[
      IconButton(tooltip:'Refresh requests',onPressed:busy?null:()=>setState(()=>feed=widget.load()),icon:const Icon(Icons.refresh))]),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1100),
      child:FutureBuilder<List<Map<String,dynamic>>>(future:feed,builder:(context,s){
        if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        if(s.hasError||!s.hasData){
          return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Text('Request list unavailable.'),const SizedBox(height:12),
          OutlinedButton(onPressed:busy?null:()=>setState(()=>feed=widget.load()),child:const Text('Retry')),
        ]));
        }
        final rows=s.data!;
        final visible=rows.where((r)=>'${r['legal_name']} ${r['owner_name']} ${r['email']}'.toLowerCase().contains(query.trim().toLowerCase())).toList();
        return ListView(padding:const EdgeInsets.all(24),children:[
          Text('Company applications',style:Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height:5),const Text('Review each business before providing access. When the launch trial policy is enabled, approval starts free access.'),
          const SizedBox(height:16),
          Card(child:Padding(padding:const EdgeInsets.all(18),child:Row(children:[
            const CircleAvatar(child:Icon(Icons.person_add_alt_1_outlined)),const SizedBox(width:14),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('${rows.length}${rows.length==100?'+':''} pending requests',style:Theme.of(context).textTheme.titleLarge),
              const Text('Up to 100 requests loaded'),
            ])),
          ]))),
          if(notice!=null)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(notice!)),
          const SizedBox(height:12),
          TextField(onChanged:(v)=>setState(()=>query=v),decoration:const InputDecoration(
            prefixIcon:Icon(Icons.search),labelText:'Search company, owner or email')),
          const SizedBox(height:14),
          if(busy)const LinearProgressIndicator(),
          if(visible.isEmpty)Card(child:Padding(padding:const EdgeInsets.all(24),child:Text(
            rows.isEmpty?'No pending requests.':'No matching requests.'))),
          for(final row in visible)Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[
              const Icon(Icons.business_outlined),const SizedBox(width:10),
              Expanded(child:Text(row['legal_name'].toString(),style:Theme.of(context).textTheme.titleLarge)),
              const Chip(label:Text('Pending')),
            ]),
            const SizedBox(height:10),Text('Owner: ${row['owner_name']}'),
            SelectableText('Email: ${row['email']}'),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:8,children:[
              FilledButton.icon(onPressed:busy?null:()=>decide(row,'approved'),icon:const Icon(Icons.check),label:const Text('Approve')),
              OutlinedButton(onPressed:busy?null:()=>decide(row,'rejected'),child:const Text('Reject')),
            ]),
          ]))),
        ]);
      }))));
}
