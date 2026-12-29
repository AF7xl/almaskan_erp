import 'einvoice_provider.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

typedef LiveSetupCall=Future<Map<String,dynamic>> Function(int company,String action);
Future<Map<String,dynamic>> callLiveSetup(int company,String action) async{
  final r=await invoiceProvider.request(InvoiceMode.live,company,action);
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
        if(uri==null||!invoiceProvider.permitsApproval(InvoiceMode.live,uri)){throw StateError('Invalid authorization URL');}
        if(!await launchUrl(uri,mode:LaunchMode.externalApplication)){throw StateError('Unable to open browser');}
        if(mounted){setState((){status={...?status,'state':'pending'};message=action=='start_outgoing'?'Complete outgoing invoice authorization in $invoiceProviderName, then refresh. Sending remains locked.':'Complete read-only authorization in $invoiceProviderName, then refresh.';});}
      }else if(mounted){
        setState((){message=r['api_status']=='verified_read_only'?'Connection checked. This check does not send invoices.':'Could not verify access. Check your permissions in $invoiceProviderName.';sellerStatus=r['seller_status']?.toString();});
      }
    }catch(_){if(mounted){setState((){if(action=='status'){status=null;}message='Live setup unavailable. Try again or contact support.';});}}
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
    final canRelease=released&&configured&&outgoingPermission&&identity;
    final card=Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Live setup with $invoiceProviderName',style:Theme.of(context).textTheme.titleLarge),
      if(widget.companyName.isNotEmpty)...[
        const SizedBox(height:6),Text(widget.companyName,style:const TextStyle(fontWeight:FontWeight.w700)),
      ],
      const SizedBox(height:8),
      Text(canRelease?'Ready for invoice review':'Live sending is locked',style:const TextStyle(fontWeight:FontWeight.bold)),
      if(busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
      if(s!=null)...[
        const SizedBox(height:8),
        check('Company details',identity?'Your tax numbers are saved.':'Add your TIN and VAT registration number in Settings.',identity),
        if(!identity&&widget.onOpenCompanySettings!=null)
          OutlinedButton.icon(onPressed:widget.onOpenCompanySettings,icon:const Icon(Icons.settings_outlined),label:const Text('Open company settings')),
        check('Connect to $invoiceProviderName',!configured?'Live setup is unavailable. You can still practise in Sandbox.':switch(state){
          'authorized_read_only'=>'Connected for viewing only. Contact support to enable sending.',
          'authorized_outgoing'=>'Your company has approved access.',
          'identity_changed'=>'Your company details changed. Review them before continuing.',
          'pending'||'exchanging'=>'Finish approval in the other tab, then refresh here.',
          'retry'=>'Approval ended. Please connect again.',
          'not_connected'=>'Your business must appoint $invoiceProviderName in EmaraTax and approve InfitBooks.',
          _=>'Refresh to check your connection.',
        },configured&&authorized),
        if(configured&&authorized)check('Sending',canRelease?'Review the details and confirm each invoice before sending.':'You can prepare drafts. Sending is still locked.',canRelease),
      ]else if(!busy)const Text('Could not check setup. Refresh or contact InfitBooks support.'),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:busy?null:()=>run('status'),icon:const Icon(Icons.refresh),label:const Text('Refresh live setup')),
        if(configured&&identity&&outgoing&&const ['not_connected','retry'].contains(state))
          FilledButton.icon(onPressed:busy?null:()=>run('start_outgoing'),icon:const Icon(Icons.link),label:const Text('Connect live — outgoing invoices')),
        if(configured&&identity&&!outgoing&&const ['not_connected','retry'].contains(state))
          OutlinedButton(onPressed:busy?null:()=>run('start'),child:const Text('Connect live — read only')),
        if(configured&&authorized)
          OutlinedButton(onPressed:busy?null:()=>run('probe'),child:const Text('Check connection')),
      ]),
      if(sellerStatus!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(sellerStatus=='matched'?'Registered seller details match.':sellerStatus=='mismatch'?'Registered seller details differ — review needed.':'Registered seller details not confirmed.')),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(message!)),

    ])));
    return LayoutBuilder(builder:(context,constraints)=>constraints.hasBoundedHeight
      ? SingleChildScrollView(child:card)
      : card);
  }
}
