import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

typedef SandboxConnectionCall=Future<Map<String,dynamic>> Function(int companyId,String action);
Future<Map<String,dynamic>> callSandboxConnection(int companyId,String action) async {
  final r=await Supabase.instance.client.functions.invoke('wafeq-sandbox-connect',body:{'company_id':companyId,'action':action});
  if(r.status!=200||r.data is! Map)throw StateError('Connection request failed');
  return Map<String,dynamic>.from(r.data as Map);
}
class WafeqSandboxConnection extends StatefulWidget {
  const WafeqSandboxConnection({super.key,required this.companyId,this.call=callSandboxConnection});
  final int companyId;
  final SandboxConnectionCall call;
  @override
  State<WafeqSandboxConnection> createState()=>_WafeqSandboxConnectionState();
}
class _WafeqSandboxConnectionState extends State<WafeqSandboxConnection>{
  Map<String,dynamic>? status;
  bool busy=false;
  String? message;
  @override
  void initState(){super.initState();refresh();}
  Future<void> refresh() async{
    if(busy)return;
    setState((){busy=true;message=null;});
    try{
      final result=await widget.call(widget.companyId,'status');
      if(mounted)setState(()=>status=result);
    }catch(_){if(mounted)setState((){status=null;message='Unable to verify sandbox connection. Retry.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> connect() async{
    if(busy)return;
    setState((){busy=true;message=null;});
    try{
      final result=await widget.call(widget.companyId,'start');
      final uri=Uri.tryParse(result['authorization_url']?.toString()??'');
      if(uri==null||uri.scheme!='https'||uri.host!='einvoicing.wafeq.com'||uri.port!=443||uri.userInfo.isNotEmpty||uri.path!='/sandbox/oauth/authorize')throw StateError('Invalid authorization URL');
      if(!mounted)return;
      setState(()=>status={'configured':true,'state':'pending'});
      if(!await launchUrl(uri,mode:LaunchMode.externalApplication))throw StateError('Unable to open browser');
      if(mounted)setState(()=>message='Complete approval using a fictional sandbox taxpayer. Then return here and refresh.');
    }catch(_){if(mounted)setState(()=>message='Could not open authorization. Refresh connection; an unfinished attempt expires after ten minutes.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context){
    final state=status?['state'];
    final configured=status?['configured']==true;
    return Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        const Icon(Icons.vpn_key_outlined),
        Text('Connect Wafeq',style:Theme.of(context).textTheme.titleLarge),
        const Chip(label:Text('Sandbox only')),
      ]),
      const SizedBox(height:10),
      Text(switch(state){
        'authorized'=>'Sandbox authorization recorded. No production connection or invoice submission.',
        'pending'||'exchanging'=>'Authorization in progress. Complete the browser steps, then refresh.',
        'retry'=>'Previous attempt expired or failed. You can start again.',
        _=>configured?'Not connected. Authorize a fictional sandbox taxpayer.':'Administrator setup required. No customer secrets are entered here.',
      }),
      if(state=='authorized')Text('Test TIN: ${status?['tin']??''}'),
      const SizedBox(height:12),
      Wrap(spacing:12,runSpacing:8,children:[
        FilledButton.icon(onPressed:busy||!configured||!['not_connected','retry'].contains(state)?null:connect,icon:const Icon(Icons.link),label:const Text('Connect Wafeq')),
        OutlinedButton.icon(onPressed:busy?null:refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh connection')),
      ]),
      if(busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!)),
      const SizedBox(height:10),
      const Text('No live taxpayer or real invoice data. Authorization is not yet a verified active API connection.'),
    ])));
  }
}
