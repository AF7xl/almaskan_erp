import 'package:flutter/material.dart';
import 'proposed_pricing.dart';
import 'erp_theme.dart';
import 'customer_journey.dart';
import 'infit_brand.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Access decisions come only from server-side entitlement.
class SubscriptionPage extends StatelessWidget {
  const SubscriptionPage({super.key, required this.status, required this.onRefresh,
    this.onSignOut,this.welcome=false,this.onContinue,this.preferredPlan,this.paymentResult,this.checkoutFirst=false,this.billingCall=callStagingBilling,this.companyChoices=const [],this.onCompanyChoice,this.onBackToWorkspace});
  final BillingCall billingCall;
  final List<Map<String,dynamic>> companyChoices;
  final ValueChanged<int>? onCompanyChoice;
  final VoidCallback? onBackToWorkspace;
  final bool welcome,checkoutFirst;
  final String? preferredPlan,paymentResult;
  final VoidCallback? onContinue;
  final Map<String, dynamic> status;
  final Future<void> Function() onRefresh;
  final Future<void> Function()? onSignOut;

  @override
  Widget build(BuildContext context) {
    final state = status['state'];
    const sandboxCheckout=bool.fromEnvironment('ERP_STAGING_SIGNUP_APPROVED') &&
      String.fromEnvironment('ERP_ENV')=='staging' && !bool.fromEnvironment('ERP_OPERATOR_CONSOLE');
    final canCheckout=sandboxCheckout && paymentResult!='return' && {'trial','complimentary','expired','unsubscribed'}.contains(state);
    final complete = state=='active' && status['plan_code']=='complete' && status['amount_fils']==44900;
    final title = switch (state) {
      'trial' => 'Trial active',
      'complimentary' => 'Free access active',
      'active' => 'Subscription active',
      'grace' => 'Payment grace period',
      'expired' => 'Subscription expired',
      'scheduled' => 'Subscription scheduled',
      'unsubscribed' => 'Subscription required',
      'billing_review' => 'Subscription under review',
      _ => 'Subscription unavailable',
    };
    final date = DateTime.tryParse(status['access_ends_before']?.toString() ?? '');
    final lastDay = date?.subtract(const Duration(days: 1));
    final label = lastDay == null ? null :
      '${lastDay.day.toString().padLeft(2, '0')}/${lastDay.month.toString().padLeft(2, '0')}/${lastDay.year}';
    final free=state=='trial'||state=='complimentary';
    final amount=status['amount_fils'];
    final confirmedPrice=amount is num&&amount>=0?'AED ${(amount/100).toStringAsFixed(2)} / month':'See billing records';
    final price=state=='active'?confirmedPrice:free?'No subscription charge':'${ProposedPricing.standardLabel} / month';
    final guidance=switch (state) {
      'active' => 'Your workspace is available.',
      'complimentary' => 'Your company has complimentary access. Contact support if you need help.',
      'trial' => 'Explore your workspace during the trial. No automatic charge is initiated here.',
      'grace' => 'Contact support to renew before the grace period ends.',
      'billing_review' => 'Contact support to resolve your billing review. Your business records are retained.',
      _ => 'Contact support to activate or renew your subscription. Existing business records are not deleted when access expires.',
    };
    final statusIcon=state=='active'||free?Icons.check_circle_outline:
      state=='billing_review'||state=='grace'?Icons.info_outline:Icons.lock_outline;
    return Scaffold(
      backgroundColor:ErpStyle.canvas,
      appBar:AppBar(title:const Text('Plans & subscription')),
      body:Center(child:SingleChildScrollView(
        padding:const EdgeInsets.all(20),
        child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:920),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if(status['company_name'] is String)Padding(padding:const EdgeInsets.only(bottom:14),child:Text(status['company_name'] as String,style:Theme.of(context).textTheme.titleLarge)),
            if(companyChoices.length>1&&onCompanyChoice!=null)DropdownButtonFormField<int>(value:companyChoices.any((c)=>c['id']==status['company_id'])?status['company_id'] as int:null,decoration:const InputDecoration(labelText:'Company'),items:companyChoices.map((c)=>DropdownMenuItem<int>(value:c['id'] as int,child:Text(c['short_name'] as String))).toList(),onChanged:(id){if(id!=null)onCompanyChoice!(id);}),
            if(onBackToWorkspace!=null)TextButton(onPressed:onBackToWorkspace,child:const Text('Back to my companies')),
            if(welcome)...[
              const InfitWordmark(size:28),const SizedBox(height:18),
              Text(checkoutFirst?'Complete your subscription':'Your company is ready',style:Theme.of(context).textTheme.headlineMedium),
              Text(checkoutFirst?'Review your plan and continue to secure payment.':'Review your access and choose how to get started.'),const SizedBox(height:16),
            ],
            if(paymentResult=='return')Card(child:Padding(padding:const EdgeInsets.all(18),child:Row(children:[
              Icon(state=='active'?Icons.check_circle_outline:Icons.hourglass_top,color:ErpStyle.brand),const SizedBox(width:12),
              Expanded(child:Text(state=='active'?'Subscription active — your access is confirmed.':'Checkout returned. We have not confirmed payment yet. Check subscription or contact support before trying again.')),
            ]))),
            if(paymentResult=='cancel')const Card(child:Padding(padding:EdgeInsets.all(18),child:Text('Checkout was closed. Check your subscription before trying again.'))),
            if(canCheckout&&checkoutFirst)...[_SandboxCheckout(key:ValueKey(status['company_id']),preferredPlan:preferredPlan,companyId:status['company_id'] as int?),const SizedBox(height:16)],
            if(state!='active')ErpPageBanner(title:title,description:guidance,icon:statusIcon)
            else ...[
              Text('Subscription & billing',style:Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height:6),
              const Text('Manage your company plan, access and renewal preferences.'),
            ],
            const SizedBox(height:16),
            Card(child:Padding(padding:const EdgeInsets.all(22),
              child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
                Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Container(width:44,height:44,decoration:BoxDecoration(color:ErpStyle.mint,borderRadius:BorderRadius.circular(12)),
                    child:const Icon(Icons.workspace_premium_outlined,color:ErpStyle.brand,size:24)),
                  const SizedBox(width:13),
                  Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(free?'Your access':state=='active'?(customerPlan(status['plan_code'])==null?'Current plan':'${planName(status['plan_code'] as String)} plan'):complete?'Complete plan':'Standard plan price',style:Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height:5),
                    Text(price,style:const TextStyle(fontSize:26,fontWeight:FontWeight.w800,color:ErpStyle.ink)),
                  ])),
                  if(state=='active')Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
                    decoration:BoxDecoration(color:ErpStyle.mint,borderRadius:BorderRadius.circular(20)),
                    child:const Text('Active',style:TextStyle(color:ErpStyle.brand,fontWeight:FontWeight.w700))),
                ]),
                const SizedBox(height:12),
                Text(complete?'Complete plan. Live e-invoicing requires separate provider activation.':
                  free?'Your current free access does not require payment.':'Per company. ASP services are separate.'),
                if(label!=null)...[
                  const SizedBox(height:16),
                  Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:ErpStyle.cool,borderRadius:BorderRadius.circular(12)),
                    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      const Icon(Icons.event_available_outlined,color:ErpStyle.brand,size:21),const SizedBox(width:10),
                      Expanded(child:Text('Access through $label (UAE time)',style:const TextStyle(fontWeight:FontWeight.w700))),
                    ])),
                ],
                const Divider(height:34),
                Row(children:[const Icon(Icons.calendar_month_outlined,size:20,color:ErpStyle.muted),const SizedBox(width:10),const Expanded(child:Text('Billing cycle')),Text(state=='active'?'Monthly':free?'Free access':'Not active',style:const TextStyle(fontWeight:FontWeight.w700))]),
                const SizedBox(height:20),
                Wrap(spacing:12,runSpacing:10,alignment:WrapAlignment.start,children:[
                  OutlinedButton.icon(onPressed:onRefresh,icon:const Icon(Icons.refresh),label:const Text('Check subscription')),
                  if(state=='active'&&status['plan_code']=='standard')FilledButton.icon(
                    onPressed:()=>showDialog<void>(context:context,builder:(dialogContext)=>AlertDialog(
                      title:const Text('Upgrade to Complete'),
                      content:const Text('Complete includes live e-invoicing eligibility after provider activation. Ask InfitBooks support to upgrade your existing subscription. No new subscription or charge will be created here.'),
                      actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Close'))],
                    )),icon:const Icon(Icons.upgrade),label:const Text('Upgrade plan')),
                ]),
                if(welcome&&onContinue!=null&&{'trial','active','grace','complimentary'}.contains(state))...[
                  const SizedBox(height:10),OutlinedButton.icon(onPressed:onContinue,icon:const Icon(Icons.arrow_forward),label:Text(free?'Continue with free access':'Open my workspace')),
                ],
                if(state=='active'&&!sandboxCheckout)const Padding(padding:EdgeInsets.only(top:12),child:Text('Contact support to manage this subscription.')),
                if(onSignOut!=null)TextButton(onPressed:onSignOut,child:const Text('Sign out')),
              ]),
            )),
            if(state=='active'&&sandboxCheckout&&status['company_id'] is int)...[
              const SizedBox(height:16),
              _SubscriptionManagement(key:ValueKey(status['company_id']),companyId:status['company_id'] as int,call:billingCall),
            ],
            if(canCheckout&&!checkoutFirst)...[const SizedBox(height:12),_SandboxCheckout(key:ValueKey(status['company_id']),preferredPlan:preferredPlan,companyId:status['company_id'] as int?)],
            const SizedBox(height:12),
            const Card(child:Padding(padding:EdgeInsets.all(16),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Icon(Icons.lock_outline,color:ErpStyle.brand,size:22),SizedBox(width:12),
              Expanded(child:Text('Payment information: card details are entered only on Stripe. Access changes only after verified payment confirmation.')),
            ]))),
          ]),
        ),
      )),
    );
  }
}

class _SandboxCheckout extends StatefulWidget {
  const _SandboxCheckout({super.key,this.preferredPlan,this.companyId});
  final int? companyId;
  final String? preferredPlan;
  @override
  State<_SandboxCheckout> createState()=>_SandboxCheckoutState();
}
class _SandboxCheckoutState extends State<_SandboxCheckout>{
  String? busy,error;
  late String selected=customerPlan(widget.preferredPlan)??'standard';
  Future<void> open(String plan) async{
    if(busy!=null)return;
    setState((){busy=plan;error=null;});
    try{
      final response=await Supabase.instance.client.functions.invoke('stripe-staging-checkout',body:{'plan':plan,if(widget.companyId!=null)'company_id':widget.companyId});
      final data=response.data;
      final uri=Uri.tryParse(data is Map?data['url']?.toString()??'':'');
      if(uri==null||uri.scheme!='https'||uri.host!='checkout.stripe.com'||uri.userInfo.isNotEmpty||uri.hasPort){
        throw StateError('Checkout unavailable');
      }
      if(!await launchUrl(uri,webOnlyWindowName:'_self'))throw StateError('Checkout navigation failed');
    }catch(_){
      if(mounted)setState(()=>error='We couldn’t open test checkout. Please try again or ask support to review your existing payment attempt.');
    }finally{if(mounted)setState(()=>busy=null);}
  }
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Choose your plan',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('Sandbox only. Use a Stripe test card. No real money will be collected. Your free access is unchanged until payment is verified.'),
      const SizedBox(height:16),
      // The server resolves and verifies the actual Stripe price.
      ...[
        PlanOptions(selected:selected,onSelect:busy==null?(value)=>setState(()=>selected=value):null),
        const SizedBox(height:20),
        Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:ErpStyle.cool,borderRadius:BorderRadius.circular(14)),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text('Order summary',style:Theme.of(context).textTheme.titleMedium),
            const SizedBox(height:12),
            Text('${planName(selected)} · Monthly subscription'),
            const Divider(height:24),
            Text('${planPrice(selected)} / month',style:Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height:8),
            const Text('Test recurring subscription. No real charge. Verify the amount in Stripe before confirming.'),
            const SizedBox(height:16),
            Align(alignment:Alignment.centerRight,child:FilledButton.icon(
              onPressed:busy==null?()=>open(selected):null,icon:const Icon(Icons.lock_outline),
              label:Text(busy!=null?'Opening secure checkout…':'Continue to secure checkout'))),
          ])),
        const SizedBox(height:12),
      ],
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
    ])));
}


typedef BillingCall = Future<Map<String,dynamic>> Function(int companyId,String action,bool confirmed);
Future<Map<String,dynamic>> callStagingBilling(int companyId,String action,bool confirmed) async {
  final response=await Supabase.instance.client.functions.invoke('stripe-staging-checkout',body:{
    'company_id':companyId,'action':action,'confirmed':confirmed,
  });
  if(response.status!=200||response.data is! Map) throw StateError('Billing unavailable');
  return Map<String,dynamic>.from(response.data as Map);
}

class _SubscriptionManagement extends StatefulWidget {
  const _SubscriptionManagement({super.key,required this.companyId,required this.call});
  final int companyId;
  final BillingCall call;
  @override
  State<_SubscriptionManagement> createState()=>_SubscriptionManagementState();
}
class _SubscriptionManagementState extends State<_SubscriptionManagement>{
  Map<String,dynamic>? details;
  bool busy=false;
  String? error;
  @override
  void initState(){super.initState();load('subscription_status');}
  Future<void> load(String action) async {
    if(busy)return;
    setState((){busy=true;error=null;});
    try{
      final result=await widget.call(widget.companyId,action,action!='subscription_status');
      if(!mounted)return;
      if(result['managed']!=true&&result['managed']!=false)throw StateError('Unverified billing response');
      setState(()=>details=result);
    }catch(_){
      if(mounted)setState((){details=null;error='Billing status could not be confirmed. Check again before making changes.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> change(bool cancel) async{
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(cancel?'Cancel your plan?':'Resume automatic renewal?'),
      content:Text(cancel?'Your subscription will not renew after the current paid period. You can continue using InfitBooks until your confirmed access ends. Your records will not be deleted.':'Your plan will renew automatically at the end of the current billing period.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:Text(cancel?'Keep my plan':'Go back')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),style:cancel?FilledButton.styleFrom(backgroundColor:Theme.of(ctx).colorScheme.error):null,
          child:Text(cancel?'Confirm cancellation':'Resume renewal')),
      ],
    ));
    if(accepted==true&&mounted)await load(cancel?'cancel_plan':'resume_plan');
  }
  @override
  Widget build(BuildContext context){
    final t=Theme.of(context).textTheme;
    final managed=details?['managed']==true;
    final active=details?['status']=='active';
    final cancel=details?['cancel_at_period_end']==true;
    final raw=details?['period_end'];
    final end=raw is int?DateTime.fromMillisecondsSinceEpoch(raw*1000,isUtc:true).add(const Duration(hours:4)):null;
    final date=end==null?'Not confirmed':'${end.day.toString().padLeft(2,'0')}/${end.month.toString().padLeft(2,'0')}/${end.year} (UAE)';
    return Card(child:Padding(padding:const EdgeInsets.all(24),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        const Icon(Icons.credit_card_outlined,color:ErpStyle.brand),
        const SizedBox(width:12),
        Expanded(child:Text('Plan management',style:t.titleLarge)),
        IconButton(onPressed:busy?null:()=>load('subscription_status'),tooltip:'Refresh billing status',icon:const Icon(Icons.refresh)),
      ]),
      if(busy)const LinearProgressIndicator(),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!)),
      if(details?['managed']==false)const Padding(padding:EdgeInsets.only(top:12),child:Text('This plan is managed by InfitBooks support. Contact support for changes.')),
      if(managed)...[
        const SizedBox(height:14),
        Row(children:[Expanded(child:Text('Renewal',style:t.bodyLarge)),Text(active?(cancel?'Cancelled at period end':'Automatic'):'Not active',style:const TextStyle(fontWeight:FontWeight.w700))]),
        const Divider(height:26),
        Row(children:[Expanded(child:Text(cancel?'Subscription ends':'Current period ends')),Text(date,style:const TextStyle(fontWeight:FontWeight.w700))]),
        const Divider(height:30),
        if(active)...[
          Text(cancel?'Resume subscription':'Cancel plan',style:t.titleMedium),
          const SizedBox(height:6),
          Text(cancel?'Keep your subscription renewing automatically.':'Stop automatic renewal. Keep access for the remainder of your paid period.'),
          const SizedBox(height:12),
          Align(alignment:Alignment.centerLeft,child:OutlinedButton(
            style:cancel?null:OutlinedButton.styleFrom(foregroundColor:Theme.of(context).colorScheme.error),
            onPressed:busy?null:()=>change(!cancel),
            child:Text(cancel?'Resume plan':'Cancel plan'),
          )),
        ],
        const SizedBox(height:12),
        const Text('Sandbox subscription · No real charges',style:TextStyle(color:ErpStyle.muted,fontSize:12)),
      ],
    ])));
  }
}
