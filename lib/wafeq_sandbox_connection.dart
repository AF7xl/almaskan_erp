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
  String? apiStatus,checkedAt;
  Map<String,dynamic>? validation;
  bool get invoicePermission=>status?['invoice_permission']==true;
  bool get upgradePending=>const ['pending','exchanging'].contains(status?['upgrade_state']);
  bool get canUpgrade=>canProbe&&!invoicePermission&&!upgradePending;
  bool get canValidate=>canProbe&&invoicePermission&&!upgradePending;
  String get validationLabel=>switch(validation?['validation_status']){
    'validated'=>'Sample invoice validated',
    'invalid'=>'Sample invoice has validation errors',
    'review_required'=>'Sample requires review',
    'permission_required'=>'Invoice permission required',
    'access_rejected'=>'Invoice API access rejected',
    'setup_required'=>'Sandbox API key setup required',
    'request_rejected'=>'Wafeq rejected the sample request',
    _=>'Validation unavailable',
  };
  bool get apiVerified=>apiStatus=='verified'&&!busy;
  bool get canProbe=>!busy&&configured&&state=='authorized';
  String get apiLabel=>switch(apiStatus){
    'verified'=>'Read API verified',
    'setup_required'=>'Sandbox API key setup required',
    'rejected'=>'API access rejected',
    'authorization_required'||'access_denied'=>'Authorization required',
    'unavailable'=>'API check unavailable',
    _=>'API access not tested',
  };
  String? get state=>status?['state']?.toString();
  bool get configured=>status?['configured']==true;
  bool get connected=>configured&&state=='authorized'&&!busy&&!const ['rejected','authorization_required','access_denied'].contains(apiStatus);
  bool get canConnect=>!busy&&configured&&['not_connected','retry'].contains(state);
  String get label=>busy?'Checking connection':switch(state){
    'authorized'=>!configured?'Authorization saved — setup required':connected?'Connected (Sandbox)':'Authorization saved — API check failed',
    'pending'||'exchanging'=>'Authorization pending',
    'retry'=>'Reconnect required',
    'not_connected'=>configured?'Not connected':'Setup required',
    _=>'Status unavailable',
  };
  Color get statusColor=>connected?const Color(0xFF167548):busy?const Color(0xFF706B76):const Color(0xFF996000);
  void _changed(){if(!_disposed)notifyListeners();}
  Future<void> refresh() async{
    if(busy||_disposed)return;
    busy=true;message=null;apiStatus=null;checkedAt=null;validation=null;_changed();
    try{
      final result=await call(companyId,'status');
      if(!_disposed)status=result;
    }catch(_){if(!_disposed){status=null;message='Unable to verify sandbox connection. Retry.';}}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  Future<void> probe() async{
    if(!canProbe||_disposed)return;
    busy=true;message=null;apiStatus=null;checkedAt=null;_changed();
    try{
      final result=await call(companyId,'probe');
      if(!_disposed){
        final value=result['api_status'];
        apiStatus=const ['verified','setup_required','rejected','authorization_required','access_denied','unavailable'].contains(value)?value as String:'unavailable';
        checkedAt=apiStatus=='verified'?result['checked_at']?.toString():null;
        if(apiStatus=='setup_required')message='Administrator must add WAFEQ_SANDBOX_API_KEY to backend secrets.';
        if(apiStatus=='rejected')message='Check the sandbox key and taxpayer grant in Wafeq. No invoices were submitted.';
      }
    }catch(_){if(!_disposed){apiStatus='unavailable';message='Unable to test API access. Retry.';}}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  Future<void> approveInvoicePermission() async{
    if(!canUpgrade||_disposed)return;
    busy=true;message=null;validation=null;_changed();
    try{
      final result=await call(companyId,'upgrade');
      final uri=Uri.tryParse(result['authorization_url']?.toString()??'');
      if(uri==null||uri.scheme!='https'||uri.host!='einvoicing.wafeq.com'||uri.port!=443||uri.userInfo.isNotEmpty||uri.path!='/sandbox/oauth/authorize')throw StateError('Invalid authorization URL');
      if(_disposed)return;
      status={...?status,'upgrade_state':'pending'};
      _changed();
      if(!await launchUrl(uri,mode:LaunchMode.externalApplication))throw StateError('Unable to open browser');
      if(!_disposed)message='Approve invoice permissions for the same sandbox taxpayer, then refresh connection.';
    }catch(_){if(!_disposed)message='Could not open permission approval. Refresh connection and retry after the attempt expires.';}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  Future<void> validateSample() async{
    if(!canValidate||_disposed)return;
    busy=true;message=null;validation=null;_changed();
    try{
      final result=await call(companyId,'validate_sample');
      if(!_disposed)validation=result;
    }catch(_){if(!_disposed)validation={'validation_status':'unavailable'};}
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
      if(state=='authorized')...[
        const SizedBox(height:14),
        Row(children:[
          Icon(controller.apiVerified?Icons.check_circle_outline:Icons.info_outline,color:controller.apiVerified?const Color(0xFF167548):const Color(0xFF706B76)),
          const SizedBox(width:8),
          Expanded(child:Text(controller.apiLabel,style:const TextStyle(fontWeight:FontWeight.w700))),
        ]),
        if(controller.checkedAt!=null)Text('Last read check (UTC): ${controller.checkedAt}'),
        const SizedBox(height:8),
        Text(controller.invoicePermission?'Invoice permission approved':controller.upgradePending?'Invoice permission approval pending':'Read permission only'),
        const SizedBox(height:6),
        const Text('Read-only test of the authorized sandbox account. Does not send an invoice.'),
      ],
      const SizedBox(height:20),
      Wrap(spacing:12,runSpacing:8,children:[
        if(state=='authorized')FilledButton.icon(onPressed:controller.canProbe?controller.probe:null,icon:const Icon(Icons.verified_outlined),label:const Text('Test API access')),
        if(controller.canUpgrade)OutlinedButton.icon(onPressed:controller.approveInvoicePermission,icon:const Icon(Icons.lock_open_outlined),label:const Text('Approve invoice permissions')),
        if(state!='authorized')FilledButton.icon(onPressed:controller.canConnect?controller.connect:null,icon:const Icon(Icons.link),label:const Text('Connect Wafeq')),
        OutlinedButton.icon(onPressed:controller.busy?null:controller.refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh connection')),
      ]),
      if(controller.busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
      if(controller.message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(controller.message!)),
      const SizedBox(height:16),
      const Text('Sandbox only. Production access, revocation and invoice submission are not enabled. Do not use real taxpayer or invoice data.'),
    ])));
  }
}

class WafeqSampleValidation extends StatelessWidget{
  const WafeqSampleValidation({super.key,required this.controller});
  final WafeqSandboxController controller;
  @override
  Widget build(BuildContext context){
    final result=controller.validation;
    return Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Sandbox invoice validation',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('Synthetic gypsum installation • AED 1,000.00 + AED 50.00 VAT = AED 1,050.00'),
      const SizedBox(height:6),
      const Text('Validation only. No invoice is saved, sent to a buyer or reported to the FTA.'),
      const SizedBox(height:12),
      if(!controller.invoicePermission)Text(controller.upgradePending?'Invoice permission approval is pending. Refresh connection after approval.':'Approve invoice permissions in ASP Connection first.'),
      if(controller.invoicePermission)FilledButton.icon(onPressed:controller.canValidate?controller.validateSample:null,icon:const Icon(Icons.fact_check_outlined),label:const Text('Validate sample invoice')),
      if(result!=null)...[
        const SizedBox(height:12),
        Text(controller.validationLabel,style:TextStyle(fontWeight:FontWeight.bold,color:result['validation_status']=='validated'?const Color(0xFF167548):const Color(0xFF996000))),
        if(result['invoice_number']!=null)Text('Test invoice: ${result['invoice_number']}'),
        if(result['route']!=null)Text('Simulated route: ${result['route']}'),
        if(result['document_type']!=null)Text('Document type: ${result['document_type']}'),
        if(result['http_status']!=null)Text('HTTP status: ${result['http_status']}'),
        if(result['errors'] is List&&(result['errors'] as List).isNotEmpty)Text('Errors: ${(result['errors'] as List).join(', ')}'),
        if(result['warnings'] is List&&(result['warnings'] as List).isNotEmpty)Text('Warnings: ${(result['warnings'] as List).join(', ')}'),
      ],
    ])));
  }
}
