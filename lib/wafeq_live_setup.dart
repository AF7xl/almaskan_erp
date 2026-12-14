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
  const WafeqLiveSetup({super.key,required this.companyId,this.call=callLiveSetup});
  final int companyId;
  final LiveSetupCall call;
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
      if(r['send_enabled']!=false){throw StateError('Unsafe response');}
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
  @override
  Widget build(BuildContext context){
    final s=status,configured=s?['configured']==true,identity=s?['identity_ready']==true;
    final state=s?['state'];
    return Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Live Wafeq connection',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('Separate production onboarding. Choose outgoing invoice permission when available; no invoice is transmitted by setup and no incoming-document permission is requested.'),
      const SizedBox(height:12),
      const Text('Production sending: locked',style:TextStyle(fontWeight:FontWeight.bold)),
      if(s!=null)...[
        Text(configured?'Live connection configuration present':'Administrator must configure live credentials and enable onboarding.'),
        Text(identity?'Company TIN and TRN are locally consistent':'Confirm the company TIN and VAT TRN in Settings.'),
        Text(switch(state){'authorized_read_only'=>'Live read-only authorization recorded','authorized_outgoing'=>'Live outgoing authorization recorded — sending locked','identity_changed'=>'Company identity changed — review required','pending'||'exchanging'=>'Authorization in progress','retry'=>'Authorization expired or failed','not_connected'=>'Not connected',_=>'Status unavailable'}),
      ],
      if(busy)const LinearProgressIndicator(),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton(onPressed:busy?null:()=>run('status'),child:const Text('Refresh live setup')),
        if(configured&&identity&&const ['not_connected','retry'].contains(state))FilledButton(onPressed:busy?null:()=>run('start'),child:const Text('Connect live — read only')),
        if(configured&&identity&&s?['outgoing_configured']==true&&const ['not_connected','retry'].contains(state))FilledButton(onPressed:busy?null:()=>run('start_outgoing'),child:const Text('Connect live — outgoing invoices')),
        if(configured&&const ['authorized_read_only','authorized_outgoing'].contains(state))OutlinedButton(onPressed:busy?null:()=>run('probe'),child:const Text('Verify live read access')),
      ]),
      if(sellerStatus!=null)Text(sellerStatus=='matched'?'Registered seller details match.':sellerStatus=='mismatch'?'Registered seller details differ — review needed.':'Registered seller details not confirmed.'),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(message!)),
      const SizedBox(height:12),
      const Text('Before sending: verify the registered seller and buyer identities, tax treatment, credit-note history, subscription and live submission/reconciliation acceptance.'),
    ])));
  }
}
