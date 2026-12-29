import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'live_workspace.dart';
import 'erp_theme.dart';
import 'infit_brand.dart';
import 'mfa_challenge.dart';
import 'invite_password_setup.dart';
import 'subscription_page.dart';
import 'project_viewer_page.dart';
import 'operations_page.dart';
import 'founder_page.dart';
import 'registration_pages.dart';
import 'marketing_handoff.dart';
import 'customer_journey.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  final client = Supabase.instance.client;
  late final StreamSubscription<AuthState> subscription;
  Map<String, dynamic>? member;
  List<Map<String, dynamic>> companies = [];
  List<Map<String,dynamic>> companyCatalog=[];
  int? preferredCompanyId;
  int? get returnedCompanyId=>!billingReturnHandled&&billingReturn!=null?int.tryParse(Uri.base.queryParameters['company']??''):null;
  bool loading = true;
  String? error;
  int request = 0;
  String? verifiedUserId;
  String? setupUserId;
  Map<String,dynamic>? subscriptionStatus;
  Map<String,dynamic>? viewerWorkspace;
  Map<String,dynamic>? operationsOverview;
  static const commercialRegistration=bool.fromEnvironment('ERP_COMMERCIAL_REGISTRATION');
  String? registrationState;
  bool reviewQueue=false;
  String? founderSection;
  static const founderPreview=bool.fromEnvironment('ERP_FOUNDER_PREVIEW');
  static const operatorConsole=bool.fromEnvironment('ERP_OPERATOR_CONSOLE');
  bool signingOut = false;
  bool trialEntryAvailable=false;
  String? get billingReturn=>Uri.base.queryParametersAll['billing']?.length==1?Uri.base.queryParameters['billing']:null;
  bool billingReturnHandled=false;
  bool get requestedSubscription=>!billingReturnHandled&&wantsSubscriptionEntry(Uri.base,registrationEnabled:commercialRegistration,operatorConsole:operatorConsole);
  String? get requestedPlan=>Uri.base.queryParametersAll['plan']?.length==1?customerPlan(Uri.base.queryParameters['plan']):null;
  bool needsMfa=false;
  Map<String,String> mfaFactors={};
  @override
  void initState() {
    super.initState();
    trialEntryAvailable=client.auth.currentSession==null&&wantsTrialEntry(Uri.base,
      registrationEnabled:commercialRegistration,operatorConsole:operatorConsole);
    WidgetsBinding.instance.addObserver(this);
    subscription = client.auth.onAuthStateChange.listen((state) {
      // Password setup stays on the same restricted screen after saving.
      // No ERP access is granted by an Auth user update.
      if (state.event == AuthChangeEvent.userUpdated && setupUserId != null &&
          client.auth.currentUser?.id == setupUserId) {
        return;
      }
      // Token refresh does not change the authenticated identity. Avoid destroying open forms.
      refresh(preserve: state.event == AuthChangeEvent.tokenRefreshed && member != null);
    },
      onError: (Object e) {
        if (!mounted) return;
        request++;
        setState(() { member = null; companies = []; companyCatalog=[]; preferredCompanyId=null; subscriptionStatus=null; viewerWorkspace=null; operationsOverview=null; registrationState=null; reviewQueue=false; founderSection=null; setupUserId = null; loading = false; error = 'Your session has ended. Please try again or sign in.'; });
      });
    refresh();
  }
  Future<void> refresh({bool preserve = false}) async {
    if(signingOut)return;
    final generation = ++request;
    final user = client.auth.currentUser;
    preserve=preserve&&user?.id==verifiedUserId;
    if (!mounted) return;
    if (!preserve || user == null) {
      if(verifiedUserId!=null&&verifiedUserId!=user?.id){preferredCompanyId=null;companyCatalog=[];}
      setState(() { verifiedUserId=null; setupUserId=null; subscriptionStatus=null; viewerWorkspace=null; operationsOverview=null; member = null; companies = []; needsMfa=false; mfaFactors={}; error = null; loading = user != null; });
    }
    if (user == null) {companyCatalog=[];preferredCompanyId=null;return;}
    try {
      // Check fresh verified factors before exposing the workspace.
      final fresh=(await client.auth.getUser()).user;
      if(!mounted||generation!=request||client.auth.currentUser?.id!=user.id)return;
      if(fresh?.id!=user.id)throw StateError('Session identity unavailable');
      final factors=(fresh?.factors??[]).where((f)=>f.status.name=='verified').toList();
      final assurance=client.auth.mfa.getAuthenticatorAssuranceLevel();
      if(factors.isNotEmpty&&assurance.currentLevel?.name!='aal2'){
        final supported=<String,String>{};
        for(final f in factors.where((f)=>f.factorType.name=='totp')){
          supported[f.id]=f.friendlyName??'Authenticator ${supported.length+1}';
        }
        setState((){member=null;companies=[];subscriptionStatus=null; viewerWorkspace=null; operationsOverview=null;verifiedUserId=null;setupUserId=null;needsMfa=true;mfaFactors=supported;error=null;loading=false;});
        return;
      }
      if (operatorConsole) {
        final result=await client.rpc('erp_saas_operations_overview');
        if (!mounted || generation!=request || client.auth.currentUser?.id!=user.id) return;
        setState(() {
          operationsOverview=result==null?null:Map<String,dynamic>.from(result as Map);
          member=null; companies=[]; viewerWorkspace=null; subscriptionStatus=null;
          verifiedUserId=operationsOverview==null?null:user.id;
          error=operationsOverview==null?'Administrator access requires an approved account and two-step verification.':null;
          needsMfa=false; mfaFactors={}; loading=false;
        });
        return;
      }
      Map<String,dynamic>? billing;
      List<Map<String,dynamic>> catalog=[];
      if(commercialRegistration){
        final result=await client.rpc('erp_my_company_catalog');
        if(!mounted||generation!=request||client.auth.currentUser?.id!=user.id)return;
        if(result is List)catalog=result.map((r)=>Map<String,dynamic>.from(r as Map)).toList();
      }
      if (const bool.fromEnvironment('ERP_SUBSCRIPTION_UI', defaultValue: true)) {
        final result=await client.rpc('erp_my_subscription');
        if (result != null) {
          billing=Map<String,dynamic>.from(result as Map);
        }
        final entitled=catalog.where((c)=>c['can_access']==true).toList();
        final chosen=catalog.where((c)=>c['id']==(returnedCompanyId??preferredCompanyId)).firstOrNull
          ??entitled.firstOrNull??catalog.firstOrNull;
        if(chosen!=null){
          final value=chosen['subscription'];
          billing=value is Map?Map<String,dynamic>.from(value):null;
        }
        if (!mounted || generation!=request || client.auth.currentUser?.id!=user.id) return;
        if (billing!=null && !{'trial','active','grace','complimentary'}.contains(billing['state'])&&!catalog.any((c)=>c['can_access']==true)) {
          setState(() {
            member=null; companies=[]; verifiedUserId=null; setupUserId=null;
            subscriptionStatus=billing; companyCatalog=catalog; viewerWorkspace=null; operationsOverview=null; needsMfa=false; mfaFactors={};
            error=null; loading=false;
          });
          return;
        }
      }
      final profile = await client.from('erp_members').select('display_name,role,active')
        .eq('user_id', user.id).maybeSingle();
      Map<String,dynamic>? viewer;
      if (profile==null && const bool.fromEnvironment('ERP_PROJECT_VIEWER', defaultValue: true)) {
        final result=await client.rpc('erp_my_project_viewer_workspace');
        if (result!=null) {
          viewer=Map<String,dynamic>.from(result as Map);
        }
        if (!mounted || generation!=request || client.auth.currentUser?.id!=user.id) return;
      }
      final valid = profile != null && profile['active'] == true &&
          profile['role'] == 'admin';
      final companyProfiles = valid ? await client.from('erp_company')
          .select('id,short_name,legal_name').order('id') : <Map<String, dynamic>>[];
      if (!mounted || generation != request || client.auth.currentUser?.id!=user.id) return;
      final unchanged = preserve && valid && companyProfiles.isNotEmpty &&
          companies.length == companyProfiles.length &&
          companies.every((c) => companyProfiles.any((p) => p['id'] == c['id']));
      if (unchanged) {
        setState(() {subscriptionStatus=billing;companyCatalog=catalog;});
        return;
      }
      String? applicantState;
      if(commercialRegistration && !valid && viewer==null && profile==null){
        final result=await client.rpc('erp_registration_status');
        if(!mounted||generation!=request||client.auth.currentUser?.id!=user.id)return;
        if(result is Map)applicantState=result['state'] as String?;
      }
      setState(() {
        registrationState=applicantState;
        member = valid && companyProfiles.isNotEmpty ? profile : null;
        verifiedUserId=member==null?null:user.id;
        companies = companyProfiles;
        companyCatalog=catalog;
        subscriptionStatus=billing;
        viewerWorkspace=viewer;
        setupUserId=viewer==null && profile==null && fresh?.emailConfirmedAt!=null &&
          const bool.fromEnvironment('ERP_INVITE_SETUP') ? user.id : null;
        needsMfa=false;mfaFactors={};error=null;
        loading = false;
      });
    } catch (_) {
      if (!mounted || generation != request) return;
      setState(() { member = null; companies = []; subscriptionStatus=null; viewerWorkspace=null; operationsOverview=null; setupUserId=null; needsMfa=false; mfaFactors={}; error = 'We couldn’t open your company workspace. Please try again or sign in.'; loading = false; });
    }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed&&!signingOut&&client.auth.currentUser!=null){
      refresh(preserve:true);
    }
  }
  Future<void> signOut() async {
    if(signingOut)return;
    request++;
    setState((){signingOut=true;founderSection=null;reviewQueue=false;verifiedUserId=null;setupUserId=null;subscriptionStatus=null; viewerWorkspace=null; operationsOverview=null;member=null;companies=[];companyCatalog=[];preferredCompanyId=null;needsMfa=false;mfaFactors={};error=null;loading=true;});
    try {
      await client.auth.signOut();
      if(!mounted)return;
      setState(()=>signingOut=false);
      await refresh();
    } catch (_) {
      if (!mounted) return;
      setState(() { signingOut=false; loading=false; error = 'We couldn’t sign you out. Please try again.'; });
    }
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    subscription.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    if (loading) return const JourneyLoading();
    if (client.auth.currentSession == null && error == null) {
      final startTrial=trialEntryAvailable;
      trialEntryAvailable=false;
      return LoginPage(initialSignup:startTrial,initialPlan:customerPlan(Uri.base.queryParametersAll['plan']?.length==1?Uri.base.queryParameters['plan']:null),initialSubscribe:Uri.base.queryParameters['preference']=='subscribe');
    }
    if(needsMfa){return MfaChallenge(key:ValueKey(client.auth.currentUser?.id),factors:mfaFactors,signOut:signOut,verify:(factor,code)async{
      final identity=client.auth.currentUser?.id;
      if(identity==null||!mfaFactors.containsKey(factor))throw StateError('Session changed');
      await client.auth.mfa.challengeAndVerify(factorId:factor,code:code);
      if(client.auth.currentUser?.id!=identity)throw StateError('Session changed');
      await refresh();
    });}
    if (operatorConsole && operationsOverview!=null && error==null) {
      if(founderPreview && founderSection!=null){
        final identity=verifiedUserId;
        void guard(){
          if(identity==null||identity!=client.auth.currentUser?.id||identity!=verifiedUserId||signingOut||operationsOverview==null)throw StateError('Operator session changed');
        }
        final asOf=DateTime.tryParse(operationsOverview!['as_of']?.toString()??'');
        if(asOf!=null){
          return FounderPage(key:ValueKey('$identity:$founderSection'),section:founderSection!,today:asOf,
            back:(){setState(()=>founderSection=null);refresh();},
            load:(month)async{
              guard();
              final result=await client.rpc('erp_founder_snapshot',params:{'p_month':month});
              guard();
              return Map<String,dynamic>.from(result as Map);
            },
            command:(action,payload)async{
              guard();
              final random=Random.secure();
              final bytes=List<int>.generate(16,(_)=>random.nextInt(256));
              bytes[6]=(bytes[6]&15)|64;
              bytes[8]=(bytes[8]&63)|128;
              final hex=bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
              final id='${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
              await client.rpc('erp_founder_command',params:{'p_request':id,'p_action':action,'p_payload':payload});
              guard();
            });
        }
      }
      if(commercialRegistration && reviewQueue){
        final identity=verifiedUserId;
        void guard(){
          if(identity==null||identity!=client.auth.currentUser?.id||identity!=verifiedUserId||signingOut||operationsOverview==null)throw StateError('Operator session changed');
        }
        return RegistrationQueuePage(key:ValueKey(identity),back:(){setState(()=>reviewQueue=false);refresh();},
          load:()async{
            guard();
            final result=await client.rpc('erp_registration_queue');
            guard();
            return (result as List).map((r)=>Map<String,dynamic>.from(r as Map)).toList();
          },review:(id,decision,reference)async{
            guard();
            await client.rpc('erp_review_registration',params:{'p_request':id,'p_decision':decision,'p_reference':reference});
            guard();
          });
      }
      return OperationsPage(overview:operationsOverview!,onRefresh:()=>refresh(),
        onRuntimeIncidents:(environment) async {
          final identity=verifiedUserId;
          void guard(){
            if(identity==null||identity!=client.auth.currentUser?.id||identity!=verifiedUserId||signingOut||operationsOverview==null)throw StateError('Operator session changed');
          }
          guard();
          final result=await client.functions.invoke('founder-incidents',body:{'environment':environment});
          guard();
          if(result.status!=200||result.data is! Map)throw StateError('Monitoring unavailable');
          return Map<String,dynamic>.from(result.data as Map);
        },
        onFounder:founderPreview? (section)=>setState(()=>founderSection=section):null,
        onRegistration:commercialRegistration?()=>setState(()=>reviewQueue=true):null,
        onSignOut:signOut,onCommand:(company,action,revision,reason,reference) async {
          final identity=client.auth.currentUser?.id;
          if (identity==null || identity!=verifiedUserId || signingOut || operationsOverview==null) {
            throw StateError('Operator session changed');
          }
          final random=Random.secure();
          final bytes=List<int>.generate(16,(_)=>random.nextInt(256));
          bytes[6]=(bytes[6]&15)|64;
          bytes[8]=(bytes[8]&63)|128;
          final hex=bytes.map((b)=>b.toRadixString(16).padLeft(2,'0')).join();
          final id='${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
          await client.rpc('erp_saas_operator_command',params:{
            'p_request':id,'p_company':company,'p_action':action,
            'p_revision':revision,'p_reason':reason,'p_reference':reference,
          });
          if (client.auth.currentUser?.id!=identity) {
            throw StateError('Operator session changed');
          }
        });
    }
    final profile = member;
    final billing = subscriptionStatus;
    if (profile == null && billing != null && error == null) {
      return SubscriptionPage(status: billing, onRefresh: () => refresh(), onSignOut: signOut,
        paymentResult:billingReturnHandled?null:billingReturn,preferredPlan:requestedPlan,checkoutFirst:requestedSubscription,
        companyChoices:companyCatalog,onCompanyChoice:(id){setState((){preferredCompanyId=id;billingReturnHandled=true;});refresh();});
    }
    final viewer = viewerWorkspace;
    if (profile == null && viewer != null && error == null) {
      return ProjectViewerPage(workspace: viewer, onRefresh: () => refresh(), onSignOut: signOut);
    }
    final applicant=registrationState;
    if(commercialRegistration && profile==null && applicant!=null && error==null){
      final identity=client.auth.currentUser?.id;
      return RegistrationRequestPage(key:ValueKey(identity),state:applicant,refresh:()=>refresh(),signOut:signOut,
        submit:(legal,short,name)async{
          if(identity==null||identity!=client.auth.currentUser?.id||signingOut)throw StateError('Session changed');
          await client.rpc('erp_request_registration',params:{'p_legal':legal,'p_short':short,'p_name':name});
          if(identity!=client.auth.currentUser?.id)throw StateError('Session changed');
        });
    }
    final setupIdentity = setupUserId;
    if (profile == null && setupIdentity != null && error == null &&
        client.auth.currentUser?.id == setupIdentity) {
      return InvitePasswordSetup(key: ValueKey(setupIdentity),
        refreshAccess: () => refresh(), signOut: signOut,
        save: (password) async {
          if (signingOut || setupUserId != setupIdentity ||
              client.auth.currentUser?.id != setupIdentity) {
            throw StateError('Session changed');
          }
          await client.auth.updateUser(UserAttributes(password: password));
          if (client.auth.currentUser?.id != setupIdentity) {
            throw StateError('Session changed');
          }
        });
    }
    if (profile == null) {
      return Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          Text(error ?? 'Your company account has not been activated. Contact the administrator.'),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: refresh, child: const Text('Retry')),
          TextButton(onPressed: signOut, child: const Text('Sign out')),
        ],
      ))));
    }
    final workspace = LiveWorkspace(
      key: ValueKey('${client.auth.currentUser?.id}:${companies.map((c) => c['id']).join(',')}'),
      displayName: profile['display_name'] as String,
      tourUserId: client.auth.currentUser?.id,
      companies: companies,
      subscriptionStatus: subscriptionStatus,
      companyCatalog:companyCatalog,
      initialCompanyId:returnedCompanyId??preferredCompanyId,
      onCompanySelected:(id)=>preferredCompanyId=id,
      onCreateCompany:commercialRegistration? (legal,short)async{
        final identity=verifiedUserId;
        if(identity==null||identity!=client.auth.currentUser?.id||signingOut)throw StateError('Session changed');
        final result=await client.rpc('erp_add_owned_company',params:{'p_legal':legal,'p_short':short});
        if(!mounted||identity!=client.auth.currentUser?.id||signingOut||result is! Map)throw StateError('Session changed');
        final id=result['company_id'];
        final rows=await client.rpc('erp_my_company_catalog');
        if(!mounted||identity!=client.auth.currentUser?.id||signingOut||rows is! List)throw StateError('Session changed');
        final row=rows.whereType<Map>().firstWhere((r)=>r['id']==id);
        return Map<String,dynamic>.from(row);
      }:null,
      onSignOut: signOut,
      onRefreshAccess: () => refresh(),
    );
    if(!commercialRegistration) return workspace;
    if(billing!=null&&!{'trial','active','grace','complimentary'}.contains(billing['state'])){
      if(!billingReturnHandled&&billingReturn!=null){
        return SubscriptionPage(status:billing,paymentResult:billingReturn,onRefresh:()=>refresh(),onSignOut:signOut,
          onBackToWorkspace:(){setState((){billingReturnHandled=true;preferredCompanyId=companies.first['id'] as int;});refresh();});
      }
      return workspace;
    }
    if(billing==null){
      if(!requestedSubscription)return workspace;
      return Scaffold(appBar:AppBar(title:const Text('Subscription setup')),body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:520),child:Card(child:Padding(padding:const EdgeInsets.all(24),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Icon(Icons.info_outline,size:40,color:ErpStyle.brand),const SizedBox(height:16),
        Text('No subscription is linked to this account',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:8),const Text('Stripe checkout requires an approved company with an eligible subscription record. Contact support or check again after company approval.'),
        const SizedBox(height:18),FilledButton(onPressed:()=>refresh(),child:const Text('Check again')),
        TextButton(onPressed:()=>setState(()=>billingReturnHandled=true),child:const Text('Return to workspace')),
        TextButton(onPressed:signOut,child:const Text('Sign out')),
      ])))))));
    }
    final user=client.auth.currentUser!;
    return _FirstWorkspaceGate(key:ValueKey('welcome:${user.id}:${companies.map((c)=>c['id']).join(',')}'),
      storageKey:'infit.welcome.v1.${user.id}.${companies.first['id']}',
      workspace:workspace,status:billing,preferredPlan:requestedSubscription?requestedPlan:customerPlan(user.userMetadata?['onboarding_plan']),
      checkoutRequested:requestedSubscription,preferCheckout:requestedSubscription||user.userMetadata?['onboarding_preference']=='subscribe',
      paymentResult:billingReturnHandled?null:billingReturn,onContinue:()=>billingReturnHandled=true,
      onRefresh:()=>refresh(preserve:true),onSignOut:signOut);
  }
}

// Local preference affects presentation only, never access.
class _FirstWorkspaceGate extends StatefulWidget {
  const _FirstWorkspaceGate({super.key,required this.storageKey,required this.workspace,required this.status,
    required this.preferredPlan,required this.paymentResult,required this.checkoutRequested,required this.preferCheckout,required this.onContinue,required this.onRefresh,required this.onSignOut});
  final String storageKey;
  final Widget workspace;
  final Map<String,dynamic> status;
  final String? preferredPlan,paymentResult;
  final bool checkoutRequested,preferCheckout;
  final VoidCallback onContinue;
  final Future<void> Function() onRefresh,onSignOut;
  @override
  State<_FirstWorkspaceGate> createState()=>_FirstWorkspaceGateState();
}
class _FirstWorkspaceGateState extends State<_FirstWorkspaceGate>{
  bool? finished;
  @override
  void initState(){super.initState();read();}
  Future<void> read()async{
    bool seen=false;
    try{seen=(await SharedPreferences.getInstance()).getBool(widget.storageKey)??false;}catch(_){}
    if(mounted)setState(()=>finished=!shouldShowWorkspaceWelcome(seen:seen,checkoutRequested:widget.checkoutRequested,freeTrial:!widget.preferCheckout&&{'trial','complimentary'}.contains(widget.status['state']),paymentResult:widget.paymentResult));
  }
  Future<void> proceed()async{
    widget.onContinue();
    if(mounted)setState(()=>finished=true);
    try{await (await SharedPreferences.getInstance()).setBool(widget.storageKey,true);}catch(_){}
  }
  @override
  Widget build(BuildContext context){
    if(finished==null)return const JourneyLoading(title:'Getting your company ready');
    if(finished==true)return widget.workspace;
    return SubscriptionPage(status:widget.status,onRefresh:widget.onRefresh,onSignOut:widget.onSignOut,
      preferredPlan:widget.preferredPlan,welcome:true,checkoutFirst:widget.preferCheckout,onContinue:proceed,paymentResult:widget.paymentResult);
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key,this.initialSignup=false,this.initialPlan,this.initialSubscribe=false});
  final bool initialSignup,initialSubscribe;
  final String? initialPlan;
  @override
  State<LoginPage> createState() => _LoginPageState();
}
class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false, hidden = true;
  static const registrationEnabled=bool.fromEnvironment('ERP_COMMERCIAL_REGISTRATION')&&!bool.fromEnvironment('ERP_OPERATOR_CONSOLE');
  late bool showSignup;
  String? message;
  @override
  void initState(){super.initState();showSignup=widget.initialSignup&&registrationEnabled;}
  Future<void> register(String email,String password) async {
    final client=Supabase.instance.client;
    final result=await client.auth.signUp(email:email,password:password,data:{if(customerPlan(widget.initialPlan)!=null)'onboarding_plan':widget.initialPlan,'onboarding_preference':widget.initialSubscribe?'subscribe':'trial'});
    if(result.session!=null){
      await client.auth.signOut();
      throw StateError('Email confirmation must be enabled');
    }
  }
  Future<void> login() async {
    if (busy || !(form.currentState?.validate() ?? false)) return;
    setState(() { busy = true; message = null; });
    try {
      await Supabase.instance.client.auth.signInWithPassword(email: email.text.trim(), password: password.text);
    } catch (_) {
      if (mounted) setState(() => message = 'Unable to sign in. Check your email and password, or contact your administrator.');
    } finally {
      if (mounted) setState(() { busy = false; password.clear(); });
    }
  }
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }
  Widget loginForm(BuildContext context)=>ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
    const Center(child:InfitWordmark(size:30)),
    const SizedBox(height:24),
    Text('Welcome back',textAlign:TextAlign.center,style:Theme.of(context).textTheme.headlineLarge),
    const SizedBox(height:8),Text('Sign in to your company workspace.',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodyMedium?.copyWith(color:ErpStyle.muted)),
    const SizedBox(height:32),
    AutofillGroup(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      TextFormField(controller:email,enabled:!busy,keyboardType:TextInputType.emailAddress,textInputAction:TextInputAction.next,autofillHints:const [AutofillHints.email],decoration:const InputDecoration(labelText:'Company email',prefixIcon:Icon(Icons.mail_outline)),validator:(v)=>v==null||!v.contains('@')?'Enter your email':null),
      const SizedBox(height:18),
      TextFormField(controller:password,enabled:!busy,obscureText:hidden,textInputAction:TextInputAction.done,autofillHints:const [AutofillHints.password],decoration:InputDecoration(labelText:'Password',prefixIcon:const Icon(Icons.lock_outline),suffixIcon:IconButton(tooltip:hidden?'Show password':'Hide password',onPressed:busy?null:()=>setState(()=>hidden=!hidden),icon:Icon(hidden?Icons.visibility_outlined:Icons.visibility_off_outlined))),validator:(v)=>v==null||v.isEmpty?'Enter your password':null,onFieldSubmitted:(_)=>login()),
    ])),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:const TextStyle(color:Colors.red))),
    const SizedBox(height:24),
    FilledButton(onPressed:busy?null:login,child:Text(busy?'Signing in…':'Sign in')),
    if(busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
    const SizedBox(height:20),
    if(registrationEnabled)
      ...[
        Text('New to InfitBooks? Set up your company in a few simple steps. No payment is collected during signup.',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:12),
        OutlinedButton.icon(onPressed:busy?null:()=>setState(()=>showSignup=true),icon:const Icon(Icons.person_add_alt_1_outlined),label:const Text('Create an account')),
      ]
    else Text('Need an account? Contact your company administrator.',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall),
  ])));
  Widget brandPanel()=>Container(decoration:const BoxDecoration(gradient:ErpStyle.banner),padding:const EdgeInsets.all(48),child:Center(child:SingleChildScrollView(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:500),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
    const InfitWordmark(dark:true,size:30),
    const SizedBox(height:18),const Text('From projects\nto payments.',style:TextStyle(color:Colors.white,fontSize:40,fontWeight:FontWeight.w800,height:1.15)),
    const SizedBox(height:18),const Text('Manage quotations, project billing, payments and expenses in your company workspace.',style:TextStyle(color:Color(0xFFDAE7E0),fontSize:17,height:1.5)),
    const SizedBox(height:36),
    for(final item in [(Icons.folder_open_outlined,'Project documents'),(Icons.receipt_long_outlined,'Invoices & payments'),(Icons.lock_outline,'Company-specific access')])Padding(padding:const EdgeInsets.only(bottom:18),child:Row(children:[Icon(item.$1,color:const Color(0xFFDAE7E0)),const SizedBox(width:14),Expanded(child:Text(item.$2,style:const TextStyle(color:Colors.white,fontSize:15)))])),
  ])))));
  @override
  Widget build(BuildContext context)=>showSignup&&registrationEnabled
    ? RegistrationSignup(signUp:register,plan:widget.initialPlan,subscribe:widget.initialSubscribe,onBack:()=>setState(()=>showSignup=false))
    : Scaffold(body:LayoutBuilder(builder:(context,c){
    final wide=c.maxWidth>=900;
    final formArea=Center(child:SingleChildScrollView(padding:EdgeInsets.all(wide?40:16),child:Container(
      padding:EdgeInsets.all(wide?30:22),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(20),
        border:Border.all(color:ErpStyle.line),boxShadow:const [BoxShadow(color:Color(0x10102B36),blurRadius:24,offset:Offset(0,8))]),
      child:loginForm(context))));
    return wide?Row(children:[Expanded(child:brandPanel()),Expanded(child:formArea)]):formArea;
  }));
}


