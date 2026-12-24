import 'dart:convert';
import 'package:flutter/material.dart';
import 'erp_theme.dart';

import 'infit_brand.dart';
import 'customer_journey.dart';

/// Shared layout for the customer journey; keeps every form reachable on mobile.
class _OnboardingFrame extends StatelessWidget {
  const _OnboardingFrame({required this.step,required this.child,this.action});
  final int step;
  final Widget child;
  final Widget? action;
  static const steps=['Create your account','Set up your company','Access your workspace'];
  @override
  Widget build(BuildContext context)=>Scaffold(body:SafeArea(child:LayoutBuilder(builder:(context,c){
    final wide=c.maxWidth>=900;
    final form=Center(child:SingleChildScrollView(padding:EdgeInsets.all(wide?36:18),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[const Expanded(child:Align(alignment:Alignment.centerLeft,child:InfitWordmark(size:25))),if(action!=null)action!]),
          const SizedBox(height:24),
          Text('Step ${step+1} of 3 · ${steps[step]}',style:const TextStyle(color:InfitBrand.green,fontWeight:FontWeight.w700)),
          const SizedBox(height:10),
          Row(children:[for(int i=0;i<3;i++)Expanded(child:Padding(padding:const EdgeInsets.only(right:5),child:Container(height:5,decoration:BoxDecoration(color:i<=step?InfitBrand.green:InfitBrand.line,borderRadius:BorderRadius.circular(5)))))]),
          const SizedBox(height:22),
          Container(padding:EdgeInsets.all(wide?30:20),decoration:BoxDecoration(color:Colors.white,
            border:Border.all(color:InfitBrand.line),borderRadius:BorderRadius.circular(24),
            boxShadow:const [BoxShadow(color:Color(0x10102B27),blurRadius:28,offset:Offset(0,10))]),child:child),
        ]))));
    if(!wide)return form;
    return Row(children:[
      Expanded(child:Container(decoration:const BoxDecoration(gradient:ErpStyle.banner),
        padding:const EdgeInsets.all(40),child:Center(child:SingleChildScrollView(child:ConstrainedBox(
          constraints:const BoxConstraints(maxWidth:480),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const InfitWordmark(dark:true,size:30),
            const SizedBox(height:36),
            const Text('Your business.\nAll together.',style:TextStyle(color:Colors.white,fontSize:44,fontWeight:FontWeight.w800,height:1.13)),
            const SizedBox(height:18),
            const Text('Organise projects, quotations, invoices and payments in one workspace.',style:TextStyle(color:Color(0xFFE1EEE6),fontSize:17,height:1.5)),
            const SizedBox(height:34),
            for(int i=0;i<3;i++)Padding(padding:const EdgeInsets.only(bottom:20),child:Row(children:[
              Container(width:40,height:40,decoration:BoxDecoration(color:i<=step?InfitBrand.lime:const Color(0xFF31574B),borderRadius:BorderRadius.circular(12)),
                child:Icon(i<step?Icons.check:i==0?Icons.mail_outline:i==1?Icons.business_outlined:Icons.dashboard_outlined,color:i<=step?InfitBrand.forest:Colors.white)),
              const SizedBox(width:14),Expanded(child:Text(steps[i],style:const TextStyle(color:Colors.white,fontSize:16,fontWeight:FontWeight.w600))),
            ])),
          ])))))),
      Expanded(child:form),
    ]);
  })));
}

class _OnboardingNotice extends StatelessWidget {
  const _OnboardingNotice(this.message,{this.success=false});
  final String message;
  final bool success;
  @override
  Widget build(BuildContext context)=>Semantics(liveRegion:true,child:Container(
    padding:const EdgeInsets.all(14),margin:const EdgeInsets.only(bottom:14),
    decoration:BoxDecoration(color:success?const Color(0xFFE8F5E9):const Color(0xFFFFF4DF),borderRadius:BorderRadius.circular(12)),
    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(success?Icons.mark_email_read_outlined:Icons.info_outline,color:success?InfitBrand.green:const Color(0xFF805900)),
      const SizedBox(width:10),Expanded(child:Text(message,style:const TextStyle(color:InfitBrand.ink,height:1.4))),
    ])));
}

/// No payment collection; Auth provider sends confirmation email.
class RegistrationSignup extends StatefulWidget {
  const RegistrationSignup({super.key,required this.signUp,this.onBack,this.plan,this.subscribe=false});
  final String? plan;
  final bool subscribe;
  final VoidCallback? onBack;
  final Future<void> Function(String,String) signUp;
  @override
  State<RegistrationSignup> createState()=>_RegistrationSignupState();
}
class _RegistrationSignupState extends State<RegistrationSignup>{
  final email=TextEditingController(),password=TextEditingController(),confirm=TextEditingController();
  bool busy=false,hidden=true,confirmHidden=true,success=false;
  String? notice;
  @override
  void dispose(){email.dispose();password.dispose();confirm.dispose();super.dispose();}
  Future<void> submit()async{
    if(busy)return;
    if(!email.text.trim().contains('@')||password.text.runes.length<12||
        utf8.encode(password.text).length>72||password.text!=confirm.text){
      setState((){success=false;notice='Enter a valid email and matching passwords of at least 12 characters. Keep your password within the supported length.';});
      return;
    }
    setState((){busy=true;notice=null;success=false;});
    try{
      await widget.signUp(email.text.trim(),password.text);
      if(mounted)setState((){success=true;notice='If your account can be registered, check your email for a confirmation link, then sign in.';});
    }catch(_){
      if(mounted)setState(()=>notice='Registration could not be completed. Try again later.');
    }finally{
      if(mounted)setState((){busy=false;password.clear();confirm.clear();});
    }
  }
  @override
  Widget build(BuildContext context)=>_OnboardingFrame(step:0,child:Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Create your account',style:Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height:8),
      const Text('Start with your email. Verify it, add your company details and request access. No card is needed to sign up.'),
      if(customerPlan(widget.plan)!=null)...[
        const SizedBox(height:12),
        _OnboardingNotice('${planName(widget.plan!)} · ${widget.subscribe?'Subscription selected':'Free trial selected'} — payment is not collected at signup.',success:true),
      ],
      const SizedBox(height:24),
      TextField(controller:email,enabled:!busy,keyboardType:TextInputType.emailAddress,textInputAction:TextInputAction.next,decoration:const InputDecoration(labelText:'Company email',prefixIcon:Icon(Icons.mail_outline))),
      const SizedBox(height:16),
      TextField(controller:password,enabled:!busy,obscureText:hidden,textInputAction:TextInputAction.next,decoration:InputDecoration(labelText:'Password',helperText:'At least 12 characters',prefixIcon:const Icon(Icons.lock_outline),suffixIcon:IconButton(tooltip:hidden?'Show password':'Hide password',onPressed:busy?null:()=>setState(()=>hidden=!hidden),icon:Icon(hidden?Icons.visibility_outlined:Icons.visibility_off_outlined)))),
      const SizedBox(height:16),
      TextField(controller:confirm,enabled:!busy,obscureText:confirmHidden,textInputAction:TextInputAction.done,onSubmitted:(_)=>submit(),decoration:InputDecoration(labelText:'Confirm password',prefixIcon:const Icon(Icons.lock_outline),suffixIcon:IconButton(tooltip:confirmHidden?'Show confirmation':'Hide confirmation',onPressed:busy?null:()=>setState(()=>confirmHidden=!confirmHidden),icon:Icon(confirmHidden?Icons.visibility_outlined:Icons.visibility_off_outlined)))),
      const SizedBox(height:22),
      if(notice!=null)_OnboardingNotice(notice!,success:success),
      FilledButton(onPressed:busy?null:submit,child:Text(busy?'Creating account…':'Create account')),
      if(busy)const LinearProgressIndicator(),
      const SizedBox(height:12),
      const _OnboardingNotice('Free trial: no card required. Once your trial ends, choose a paid plan to continue. We will not automatically charge you unless you actively subscribe.',success:true),
      const SizedBox(height:8),
      if(widget.onBack!=null)TextButton(onPressed:busy?null:widget.onBack,child:const Text('Already have an account? Sign in')),
    ]));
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
  Widget build(BuildContext context)=>_OnboardingFrame(
    step:widget.state=='not_requested'?1:2,
    action:TextButton(onPressed:busy?null:widget.signOut,child:const Text('Sign out')),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Icon(widget.state=='pending'?Icons.hourglass_top_rounded:Icons.business_outlined,color:InfitBrand.green,size:32),
      const SizedBox(height:16),
      Text(switch(widget.state){'pending'=>'Awaiting approval','rejected'=>'Request not approved','approved'=>'Company approved',_=>'Set up your company'},style:Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height:8),
      Text(switch(widget.state){
        'not_requested'=>'Add the details you want to use for your business workspace. We’ll review your request before activating access.',
        'pending'=>'Your request has been received. Once approved, refresh this page to enter your workspace.',
        'approved'=>'Your company has been approved. Refresh to continue to your workspace.',
        _=>'Your request has not been approved. Contact the administrator for help.',
      }),
      const SizedBox(height:24),
      if(widget.state=='not_requested')...[
        TextField(controller:legal,enabled:!busy,maxLength:250,decoration:const InputDecoration(labelText:'Legal company name',helperText:'As shown on your trade licence',prefixIcon:Icon(Icons.business_outlined))),
        TextField(controller:short,enabled:!busy,maxLength:100,decoration:const InputDecoration(labelText:'Short company name',helperText:'The name you use day to day',prefixIcon:Icon(Icons.storefront_outlined))),
        TextField(controller:owner,enabled:!busy,maxLength:150,decoration:const InputDecoration(labelText:'Owner name',prefixIcon:Icon(Icons.person_outline))),
        const SizedBox(height:8),
        const Text('No bank details or documents required at this step.'),
        const SizedBox(height:16),
        FilledButton(onPressed:busy?null:send,child:Text(busy?'Submitting…':'Submit access request')),
      ]else const Text('Approval never starts a paid plan. If the free-trial policy is enabled, free access starts on approval.'),
      if(notice!=null)_OnboardingNotice(notice!),
      if(busy)const LinearProgressIndicator(),
      const SizedBox(height:12),
      OutlinedButton.icon(onPressed:busy?null:widget.refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh status')),
    ]));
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

