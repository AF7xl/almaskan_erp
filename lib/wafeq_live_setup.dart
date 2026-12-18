import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

typedef LiveSetupCall=Future<Map<String,dynamic>> Function(int company,String action);
Future<Map<String,dynamic>> callLiveSetup(int company,String action) async{
  final r=await Supabase.instance.client.functions.invoke('wafeq-live-connect',body:{'company_id':company,'action':action});
  if(r.status!=200||r.data is! Map){throw StateError('Live setup unavailable');}
  return Map<String,dynamic>.from(r.data as Map);
}
class WafeqLiveSetup extends StatefulWidget{
  const WafeqLiveSetup({super.key,required this.companyId,this.companyName='',this.call=callLiveSetup,this.onOpenCompanySettings});
  final int companyId;
  final String companyName;
  final LiveSetupCall call;
  final VoidCallback? onOpenCompanySettings;
  @override
  State<WafeqLiveSetup> createState()=>_WafeqLiveSetupState();
}
class _WafeqLiveSetupState extends State<WafeqLiveSetup>{
  Map<String,dynamic>? status;
  bool busy=false;
  String? message;
  String? sellerStatus;
  @override
  void initState(){super.initState();run('status');}
  Future<void> run(String action) async{
    if(busy)return;
    setState((){busy=true;message=null;sellerStatus=null;});
    try{
      final r=await widget.call(widget.companyId,action);
      if(!mounted)return;
      if(r['send_enabled']!=false||(r['environment']!=null&&r['environment']!='live')){throw StateError('Unsafe response');}
      if(action=='status'){
        setState(()=>status=r);
      }else if(action=='start'||action=='start_outgoing'){
        final uri=Uri.tryParse(r['authorization_url']?.toString()??'');
        if(uri==null||uri.scheme!='https'||uri.host!='einvoicing.wafeq.com'||uri.port!=443||uri.userInfo.isNotEmpty||uri.path!='/oauth/authorize'){throw StateError('Invalid authorization URL');}
        if(!await launchUrl(uri,mode:LaunchMode.externalApplication)){throw StateError('Unable to open browser');}
        if(mounted){setState((){status={...?status,'state':'pending'};message=action=='start_outgoing'?'Complete outgoing invoice authorization in Wafeq, then refresh. Sending remains locked.':'Complete read-only authorization in Wafeq, then refresh.';});}
      }else if(mounted){
        setState((){message=r['api_status']=='verified_read_only'?'Live read access verified. Sending remains disabled.':'Live read access not verified. Review the grant in Wafeq.';sellerStatus=r['seller_status']?.toString();});
      }
    }catch(_){if(mounted){setState((){if(action=='status'){status=null;}message='Live setup unavailable. Review configuration and try again.';});}}
    finally{if(mounted){setState(()=>busy=false);}}
  }
  Widget check(String title,String subtitle,bool done)=>Padding(
    padding:const EdgeInsets.symmetric(vertical:9),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(done?Icons.check_circle_outline:Icons.radio_button_unchecked,color:done?const Color(0xFF167548):const Color(0xFF996000)),
      const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:const TextStyle(fontWeight:FontWeight.w700)),Text(subtitle),
      ])),
    ]),
  );
  @override
  Widget build(BuildContext context){
    final s=status,configured=s?['configured']==true,identity=s?['identity_ready']==true;
    final state=s?['state'];
    final outgoing=s?['outgoing_configured']==true;
    final authorized=const ['authorized_read_only','authorized_outgoing'].contains(state);
    final outgoingPermission=state=='authorized_outgoing'&&s?['outgoing_permission']==true;
    final released=s?['submission_release_enabled']==true;
    final setup=s?['provider_setup'];
    final canRelease=released&&configured&&outgoingPermission&&identity;
    final card=Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Live Wafeq connection',style:Theme.of(context).textTheme.titleLarge),
      if(widget.companyName.isNotEmpty)...[
        const SizedBox(height:6),Text(widget.companyName,style:const TextStyle(fontWeight:FontWeight.w700)),
      ],
      const SizedBox(height:8),
      const Text('Activate real e-invoicing only when your business is ready. Your company must have its own approved ASP authorization. Setup does not transmit or issue an invoice.'),
      const SizedBox(height:16),
      Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:canRelease?const Color(0xFFE9F4ED):const Color(0xFFFFF5DD),borderRadius:BorderRadius.circular(8)),
        child:Text(canRelease?'Production workflow available — individual invoice approval required':'Production sending: locked',style:const TextStyle(fontWeight:FontWeight.bold))),
      if(busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
      if(s!=null)...[
        const SizedBox(height:8),
        check('Company identity',identity?'Company TIN and VAT TRN are locally consistent. Registered identity still needs verification.':'Confirm the company TIN and VAT TRN in Settings.',identity),
        if(!identity&&widget.onOpenCompanySettings!=null)
          OutlinedButton.icon(onPressed:widget.onOpenCompanySettings,icon:const Icon(Icons.settings_outlined),label:const Text('Open company settings')),
        const Divider(),
        check('Provider setup',configured?'Live provider connection configuration present.':'Live onboarding is not yet available in this environment.',configured),
        if(setup is Map)...[
          if(setup['hosted_callback_ready']==false)
            const Text('A secure hosted callback is required. Real ASP authorization is not available in local preview.'),
          if(setup['oauth_credentials_ready']==false||setup['api_key_ready']==false)
            const Text('InfitBooks support must complete the live provider configuration.'),
          if(setup['onboarding_enabled']==false)
            const Text('Live onboarding has not been released.'),
          if(setup['outgoing_onboarding_enabled']==false)
            const Text('Outgoing invoice authorization has not been released.'),
        ],
        const Divider(),
        check('Business authorization',switch(state){
          'authorized_read_only'=>'Live read-only authorization recorded.',
          'authorized_outgoing'=>'Live outgoing authorization recorded.',
          'identity_changed'=>'Company identity changed — review required.',
          'pending'||'exchanging'=>'Authorization in progress. Return after approval and refresh.',
          'retry'=>'Authorization expired or failed. Start a new attempt.',
          'not_connected'=>'Not connected. Authorize your company in Wafeq when available.',
          _=>'Status unavailable.',
        },authorized),
        check('Outgoing invoice permission',outgoingPermission?'Outgoing permission recorded. Each invoice must still pass its independent review.':state=='authorized_read_only'?'Read-only grant cannot transmit invoices. Contact support to review an outgoing authorization.':'Outgoing authorization is required before real sending.',outgoingPermission),
        const Divider(),
        check('Production release',released?'Server release checks are enabled. Only individually verified and confirmed invoices may be transmitted.':'Live submission release is not confirmed. You can review and prepare local drafts.',released),
      ]else if(!busy)const Padding(padding:EdgeInsets.only(top:8),child:Text('Unable to verify live setup. Refresh or contact InfitBooks support.')),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:busy?null:()=>run('status'),icon:const Icon(Icons.refresh),label:const Text('Refresh live setup')),
        if(configured&&identity&&outgoing&&const ['not_connected','retry'].contains(state))
          FilledButton.icon(onPressed:busy?null:()=>run('start_outgoing'),icon:const Icon(Icons.link),label:const Text('Connect live — outgoing invoices')),
        if(configured&&identity&&!outgoing&&const ['not_connected','retry'].contains(state))
          OutlinedButton(onPressed:busy?null:()=>run('start'),child:const Text('Connect live — read only')),
        if(configured&&authorized)
          OutlinedButton(onPressed:busy?null:()=>run('probe'),child:const Text('Verify live read access')),
      ]),
      if(sellerStatus!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(sellerStatus=='matched'?'Registered seller details match.':sellerStatus=='mismatch'?'Registered seller details differ — review needed.':'Registered seller details not confirmed.')),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(message!)),
      const SizedBox(height:12),
      const Text('Next: review outgoing invoices and prepare local drafts. Live sending, buyer delivery and tax reporting are separate stages and must be verified.'),
    ])));
    return LayoutBuilder(builder:(context,constraints)=>constraints.hasBoundedHeight
      ? SingleChildScrollView(child:card)
      : card);
  }
}
