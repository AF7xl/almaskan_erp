import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

typedef SandboxConnectionCall=Future<Map<String,dynamic>> Function(int companyId,String action);
Future<Map<String,dynamic>> callSandboxConnection(int companyId,String action) async {
  final r=await Supabase.instance.client.functions.invoke('wafeq-sandbox-connect',body:{'company_id':companyId,'action':action});
  if(r.status!=200||r.data is! Map)throw StateError('Connection request failed');
  return Map<String,dynamic>.from(r.data as Map);
}

/// One controller per active company. Both tabs read the same status.
/// "Connected" refers to the recorded sandbox authorization, not a live API probe.
class WafeqSandboxController extends ChangeNotifier {
  WafeqSandboxController({required this.companyId,required this.call});
  final int companyId;
  final SandboxConnectionCall call;
  Map<String,dynamic>? status;
  bool busy=false, _disposed=false;
  String? message;
  String? get state=>status?['state']?.toString();
  bool get configured=>status?['configured']==true;
  bool get connected=>configured&&state=='authorized'&&!busy;
  bool get canConnect=>!busy&&configured&&['not_connected','retry'].contains(state);
  String get label=>busy?'Checking connection':switch(state){
    'authorized'=>configured?'Connected (Sandbox)':'Authorization saved — setup required',
    'pending'||'exchanging'=>'Authorization pending',
    'retry'=>'Reconnect required',
    'not_connected'=>configured?'Not connected':'Setup required',
    _=>'Status unavailable',
  };
  Color get statusColor=>connected?const Color(0xFF167548):busy?const Color(0xFF706B76):const Color(0xFF996000);
  void _changed(){if(!_disposed)notifyListeners();}
  Future<void> refresh() async{
    if(busy||_disposed)return;
    busy=true;message=null;_changed();
    try{
      final result=await call(companyId,'status');
      if(!_disposed)status=result;
    }catch(_){if(!_disposed){status=null;message='Unable to verify sandbox connection. Retry.';}}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  Future<void> connect() async{
    if(!canConnect||_disposed)return;
    busy=true;message=null;_changed();
    try{
      final result=await call(companyId,'start');
      final uri=Uri.tryParse(result['authorization_url']?.toString()??'');
      if(uri==null||uri.scheme!='https'||uri.host!='einvoicing.wafeq.com'||uri.port!=443||uri.userInfo.isNotEmpty||uri.path!='/sandbox/oauth/authorize')throw StateError('Invalid authorization URL');
      if(_disposed)return;
      status={'configured':true,'state':'pending'};
      _changed();
      if(!await launchUrl(uri,mode:LaunchMode.externalApplication))throw StateError('Unable to open browser');
      if(!_disposed)message='Complete approval using a fictional sandbox taxpayer. Then return here and refresh.';
    }catch(_){if(!_disposed){status=null;message='Could not open authorization. Refresh connection; an unfinished attempt expires after ten minutes.';}}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  @override
  void dispose(){_disposed=true;super.dispose();}
}

class WafeqConnectionBadge extends StatelessWidget {
  const WafeqConnectionBadge({super.key,required this.controller});
  final WafeqSandboxController controller;
  @override
  Widget build(BuildContext context)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),
    decoration:BoxDecoration(color:controller.statusColor.withValues(alpha:.09),borderRadius:BorderRadius.circular(30),border:Border.all(color:controller.statusColor.withValues(alpha:.22))),
    child:Row(mainAxisSize:MainAxisSize.min,children:[
      Icon(controller.connected?Icons.check_circle:controller.busy?Icons.sync:Icons.info_outline,color:controller.statusColor,size:17),
      const SizedBox(width:7),
      Flexible(child:Text(controller.label,style:TextStyle(color:controller.statusColor,fontWeight:FontWeight.w700,fontSize:12))),
    ]),
  );
}

class WafeqSandboxConnection extends StatelessWidget {
  const WafeqSandboxConnection({super.key,required this.controller});
  final WafeqSandboxController controller;
  @override
  Widget build(BuildContext context){
    final state=controller.state;
    return Card(child:Padding(padding:const EdgeInsets.all(24),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        const Icon(Icons.vpn_key_outlined),
        Text('Wafeq connection',style:Theme.of(context).textTheme.titleLarge),
        WafeqConnectionBadge(controller:controller),
      ]),
      const SizedBox(height:16),
      Text(switch(state){
        'authorized'=>'Your sandbox business authorization is recorded.',
        'pending'||'exchanging'=>'Complete authorization in the browser, then refresh.',
        'retry'=>'Previous attempt expired or failed. You can start again.',
        _=>controller.configured?'Authorize a fictional sandbox taxpayer.':'Refresh to check setup. An administrator must configure the provider before authorization.',
      }),
      const SizedBox(height:16),
      const Text('Service provider: Wafeq'),
      const SizedBox(height:6),
      const Text('Environment: Sandbox (test only)'),
      if(state=='authorized')...[
        const SizedBox(height:6),
        Text('Test TIN: ${controller.status?['tin']??''}'),
      ],
      const SizedBox(height:20),
      Wrap(spacing:12,runSpacing:8,children:[
        if(state!='authorized')FilledButton.icon(onPressed:controller.canConnect?controller.connect:null,icon:const Icon(Icons.link),label:const Text('Connect Wafeq')),
        OutlinedButton.icon(onPressed:controller.busy?null:controller.refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh connection')),
      ]),
      if(controller.busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
      if(controller.message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(controller.message!)),
      const SizedBox(height:16),
      const Text('Sandbox authorization only. Live API access, revocation and invoice submission are not yet verified. Do not use real taxpayer or invoice data.'),
    ])));
  }
}
