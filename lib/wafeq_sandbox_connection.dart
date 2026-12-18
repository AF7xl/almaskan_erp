import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

typedef SandboxConnectionCall=Future<Map<String,dynamic>> Function(int companyId,String action);
class SandboxConnectionFailure implements Exception {
  SandboxConnectionFailure(this.status,Object? details):
    code=details is Map?details['code']?.toString():null;
  final int status;
  final String? code;
  String get userMessage=>switch((status,code)){
    (401,_)=>'Your session expired. Sign in again and refresh the sandbox connection.',
    (403,_)=>'Your current session cannot manage this company. Sign in as an authorized administrator.',
    (404,_)=>'The sandbox service is not available. Contact InfitBooks support.',
    (503,'SANDBOX_SCHEMA_UNAVAILABLE')=>'The sandbox database setup is incomplete. Contact InfitBooks support.',
    (503,'SANDBOX_SERVER_CONFIG')=>'The sandbox service configuration is incomplete. Contact InfitBooks support.',
    (500,_)||(503,_)=>'The sandbox service is temporarily unavailable. Refresh or contact InfitBooks support.',
    _=>'Unable to verify sandbox connection. Retry.',
  };
}
Future<Map<String,dynamic>> callSandboxConnection(int companyId,String action) async {
  try{
    final r=await Supabase.instance.client.functions.invoke('wafeq-sandbox-connect',body:{'company_id':companyId,'action':action});
    if(r.status!=200)throw SandboxConnectionFailure(r.status,r.data);
    if(r.data is! Map)throw StateError('Connection request failed');
    return Map<String,dynamic>.from(r.data as Map);
  }on FunctionException catch(e){throw SandboxConnectionFailure(e.status,e.details);}
}

/// One controller per active company. Both tabs read the same status.
/// "Connected" refers to the recorded sandbox authorization, not a live API probe.
class WafeqSandboxController extends ChangeNotifier {
  WafeqSandboxController({
    required this.companyId,
    required this.call,
    this.openBrowser,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  final Future<bool> Function(Uri)? openBrowser;
  // Never persist the OAuth URL or include it in status, messages or logs.
  Uri? _approvalUrl;
  DateTime? _expires, _localDeadline;
  bool _polling = false;
  bool get awaitingApproval => state == 'pending' || state == 'exchanging' || upgradePending;
  bool get exchanging => state == 'exchanging' || status?['upgrade_state'] == 'exchanging';
  int? get secondsLeft {
    final deadline = _localDeadline;
    if (deadline == null) return null;
    final ms = deadline.difference(_clock()).inMilliseconds;
    return ms <= 0 ? 0 : (ms + 999) ~/ 1000;
  }
  bool get canReopen => awaitingApproval && !exchanging && _approvalUrl != null && secondsLeft != 0;

  void _updateWindow(Map<String, dynamic> data, {Uri? started}) {
    final expires = DateTime.tryParse(data['authorization_expires_at']?.toString() ?? '')?.toUtc();
    final server = DateTime.tryParse(data['server_time']?.toString() ?? '')?.toUtc();
    if (!awaitingApproval || exchanging || data['own_attempt'] == false ||
        expires == null || expires != _expires) {
      _approvalUrl = null;
    }
    _expires = awaitingApproval ? expires : null;
    _localDeadline = awaitingApproval && expires != null && server != null
        ? _clock().add(expires.difference(server))
        : null;
    if (started != null && secondsLeft != 0) {
      _approvalUrl = started;
      _localDeadline ??= _clock().add(const Duration(minutes: 10));
    }
  }

  Future<void> _openApproval() async {
    final url = _approvalUrl;
    if (url == null || !canReopen || _disposed) return;
    message = null;
    var opened = false;
    try {
      opened = await (openBrowser?.call(url) ?? launchUrl(url, mode: LaunchMode.externalApplication));
    } catch (_) {
      // A blocked browser can be reopened by a direct click.
    }
    if (!_disposed && _approvalUrl == url && !opened) {
      message = 'Allow pop-ups for InfitBooks, then select Reopen Wafeq.';
    }
  }

  Future<void> reopen() async {
    if (busy || _disposed || !canReopen) return;
    busy = true;
    _changed();
    try {
      await _openApproval();
    } finally {
      busy = false;
      _changed();
    }
  }
  final int companyId;
  final SandboxConnectionCall call;
  Map<String,dynamic>? status;
  bool busy=false, _disposed=false;
  String? message;
  String? apiStatus,checkedAt;
  Map<String,dynamic>? validation,sample;
  String? sampleMessage;
  Map<String,dynamic>? fixtureResult;
  Map<String,dynamic>? contract;
  String? contractMessage;
  Map<String,dynamic>? erpTest;
  String? erpTestMessage;
  bool get canPrepareErpTest=>canValidateFixtures&&erpTest==null;
  bool get canSendErpTest=>canValidateFixtures&&erpTest?['status']=='validated';
  bool get canTrackErpTest=>canValidateFixtures&&erpTest?['status']=='accepted';
  bool get canRecoverErpTest=>canValidateFixtures&&const ['submitting','needs_review'].contains(erpTest?['status']);
  bool get erpEvidencePending=>erpTest?['status']=='accepted'&&!const ['failed','rejected','attention_required','not_applicable'].contains(erpTest?['delivery_status'])&&erpTest?['provider_document_status']!='failed'&&erpTest?['amount_status']!='mismatch'&&erpTest?['xml_status']!='mismatch'&&!(erpTest?['provider_document_status']=='delivered'&&erpTest?['amount_status']=='total_matched'&&erpTest?['xml_status']=='matched'&&const ['reported','not_reported'].contains(erpTest?['sandbox_tax_response']));
  bool get canVerifyErpTestXml=>canTrackErpTest&&!const ['matched','mismatch'].contains(erpTest?['xml_status']);
  Future<void> refreshErpEvidence() async{
    if(!canTrackErpTest||_disposed)return;
    await runErpTest('track_erp_test');
    if(!_disposed&&canVerifyErpTestXml&&erpTest?['provider_document_status']=='delivered'&&erpTest?['amount_status']=='total_matched'&&erpTestMessage=='Provider observations refreshed.'){
      await runErpTest('verify_erp_test_xml');
    }
  }
  void readErpTest(Object? value){erpTest=value is Map?Map<String,dynamic>.from(value):null;}
  Future<void> runErpTest(String action) async{
    if(_disposed||!(action=='prepare_erp_test'?canPrepareErpTest:action=='send_erp_test'?canSendErpTest:action=='verify_erp_test_xml'?canVerifyErpTestXml:action=='recover_erp_test'?canRecoverErpTest:action=='track_erp_test'&&canTrackErpTest))return;
    busy=true;erpTestMessage=null;_changed();
    try{
      final result=await call(companyId,action);
      if(!_disposed){
        if(result['erp_test'] is Map)readErpTest(result['erp_test']);
        final outcome=result['operation_status'];
        if(action=='send_erp_test'&&result['erp_test'] is! Map&&outcome!='permission_required'&&outcome!='setup_required'){
          erpTest={...?erpTest,'status':'needs_review'};
        }
        erpTestMessage=switch(outcome){
          'prepared'=>'Fictional ERP draft validated and saved.',
          'already_prepared'=>'Existing test document retained.',
          'accepted'=>'Sandbox document accepted. Check delivery and amounts.',
          'tracked'=>'Provider observations refreshed.',
          'receipt_recovered'=>'Original sandbox receipt recovered. No invoice was resent.',
          'receipt_unconfirmed'=>'Receipt not confirmed. Keep the original key and retry lookup only; do not resend.',
          'xml_checked'=>'XML verification checked. Review the saved result below.',
          'validation_failed'=>'Sandbox validation failed. No document submitted (HTTP ${result['http_status']??'unknown'}).',
          'tracking_unavailable'=>'Provider status could not be verified. Refresh or retry tracking only.',
          'permission_required'=>'Refresh sandbox authorization.',
          'setup_required'=>'Sandbox API key setup required.',
          _=>'Review required. Refresh connection; do not repeat an uncertain submission.',
        };
      }
    }catch(_){if(!_disposed){
      if(action=='send_erp_test'){erpTest={...?erpTest,'status':'needs_review'};}
      erpTestMessage='Outcome unknown. Refresh connection before taking any action.';
    }}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  String? get nextContract=>contract?['next_stage']?.toString();
  bool get canPrepareContract=>canValidateFixtures&&contract?['state']=='not_prepared';
  bool get canSendContract=>canValidateFixtures&&const ['advance','progress','final'].contains(nextContract);
  bool get canTrackContract=>canProbe&&contract?['state']=='prepared'&&(contract?['rows'] as List? ?? []).any((r)=>r is Map&&r['status']=='accepted');
  bool get canVerifyContractXml=>canTrackContract&&invoicePermission&&!upgradePending&&(contract?['rows'] as List? ?? []).any((r)=>r is Map&&r['status']=='accepted'&&(!const ['matched','mismatch'].contains(r['xml_status'])||r['xml_result'] is! Map||r['xml_result']['verifier_version']!=2));
  void readContract(Object? value){contract=value is Map?Map<String,dynamic>.from(value):null;}
  Future<void> contractOperation(String action) async{
    if(_disposed||!(action=='prepare_contract'?canPrepareContract:action=='track_contract'?canTrackContract:action=='verify_contract_xml'?canVerifyContractXml:canSendContract&&action=='send_contract_$nextContract'))return;
    busy=true;contractMessage=null;_changed();
    try{
      final result=await call(companyId,action);
      if(!_disposed){
        readContract(result['contract']);
        contractMessage=switch(result['operation_status']){
          'prepared'=>'Three validated test invoices saved.',
          'accepted'=>'Test invoice accepted by Wafeq. Check its delivery and amount.',
          'tracking_checked'=>'Read completed. Only returned provider totals are compared.',
          'xml_checked'=>'XML verification checked. Review each saved result below.',
          'already_prepared'=>'Existing test batch retained.',
          'validation_failed'=>'Wafeq refused validation. No invoices submitted.',
          'permission_required'=>'Refresh the sandbox authorization.',
          _=>'Review required. Refresh connection before taking further action.',
        };
      }
    }catch(_){if(!_disposed){contract=null;contractMessage='Outcome unknown. Refresh connection; do not resubmit.';}}
    finally{if(!_disposed){busy=false;_changed();}}
  }

  bool get canValidateFixtures=>canProbe&&invoicePermission&&!upgradePending;
  Future<void> validateFixtures() async{
    if(!canValidateFixtures||_disposed)return;
    busy=true;fixtureResult=null;_changed();
    try{final result=await call(companyId,'validate_percentage_fixtures');if(!_disposed)fixtureResult=result;}
    catch(_){if(!_disposed)fixtureResult={'fixture_status':'unavailable'};}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  String? get sampleState=>sample?['status']?.toString();
  bool get canSend=>canProbe&&invoicePermission&&!upgradePending&&sampleState=='validated';
  bool get canTrack=>canProbe&&invoicePermission&&!upgradePending&&sampleState=='accepted';
  void readSample(Object? value){sample=value is Map?Map<String,dynamic>.from(value):null;}
  String get sampleLabel=>switch(sampleState){
    'validated'=>'Validated — ready for sandbox submission',
    'submitting'=>'Submission reserved — check provider before retrying',
    'accepted'=>'Accepted by Wafeq (Sandbox)',
    'needs_review'=>'Submission needs review — do not resend',
    'connection_changed'=>'Sample belongs to a different authorization',
    _=>'No saved test invoice',
  };
  bool get invoicePermission=>status?['invoice_permission']==true;
  bool get upgradePending=>const ['pending','exchanging'].contains(status?['upgrade_state']);
  bool get canUpgrade=>canProbe&&!invoicePermission&&!upgradePending;
  bool get canValidate=>canProbe&&invoicePermission&&!upgradePending&&sample==null;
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
  bool get canProbe=>!busy&&configured&&state=='authorized'&&!upgradePending;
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
  bool get canConnect=>!busy&&configured&&status?['provider_setup']?['api_key_ready']!=false&&['not_connected','retry'].contains(state);
  String get label=>busy?'Checking connection':switch(state){
    'authorized'=>!configured?'Authorization saved — setup required':connected?'Connected (Sandbox)':'Authorization saved — API check failed',
    'pending'||'exchanging'=>'Authorization pending',
    'retry'=>'Reconnect required',
    'not_connected'=>configured?'Not connected':'Setup required',
    _=>'Status unavailable',
  };
  Color get statusColor=>connected?const Color(0xFF167548):busy?const Color(0xFF706B76):const Color(0xFF996000);
  void _changed(){if(!_disposed)notifyListeners();}
  Future<void> refresh({bool automatic = false}) async {
    if (busy || _disposed || _polling || (automatic && !awaitingApproval)) return;
    _polling = true;
    if (!automatic) {
      busy = true;
      message = null;
      apiStatus = null;
      checkedAt = null;
      validation = null;
      sample = null;
      sampleMessage = null;
      fixtureResult = null;
      contract = null;
      contractMessage = null;
      erpTest = null;
      erpTestMessage = null;
      _changed();
    }
    try {
      final result = await call(companyId, 'status').timeout(const Duration(seconds: 20));
      if (_disposed) return;
      if (result['environment'] != null && result['environment'] != 'sandbox') {
        throw StateError('Unexpected provider environment');
      }
      status = result;
      _updateWindow(result);
      if (!canReopen || message == _pollError) message = null;
      readSample(result['sample']);
      readContract(result['contract']);
      readErpTest(result['erp_test']);
    } catch (e) {
      if (_disposed) return;
      if (awaitingApproval && !(e is SandboxConnectionFailure && (e.status == 401 || e.status == 403))) {
        message = _pollError;
      } else {
        status = null;
        _updateWindow({});
        message = e is SandboxConnectionFailure ? e.userMessage : 'Unable to verify sandbox connection. Retry.';
      }
    } finally {
      _polling = false;
      if (!automatic) busy = false;
      _changed();
    }
  }

  static const _pollError = 'Approval status unavailable. Check your connection and select Refresh connection.';
  Future<void> probe() async{
    if(!canProbe||_disposed)return;
    busy=true;message=null;apiStatus=null;checkedAt=null;_changed();
    try{
      final result=await call(companyId,'probe');
      if(!_disposed){
        final value=result['api_status'];
        apiStatus=const ['verified','setup_required','rejected','authorization_required','access_denied','unavailable'].contains(value)?value as String:'unavailable';
        checkedAt=apiStatus=='verified'?result['checked_at']?.toString():null;
        if(apiStatus=='setup_required')message='Connection setup is incomplete. Contact your administrator.';
        if(apiStatus=='rejected')message='Check the sandbox key and taxpayer grant in Wafeq. No invoices were submitted.';
      }
    }catch(_){if(!_disposed){apiStatus='unavailable';message='Unable to test API access. Retry.';}}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  Future<void> approveInvoicePermission() => _startApproval(upgrade: true);
  Future<void> connect() => _startApproval(upgrade: false);

  Future<void> _startApproval({required bool upgrade}) async {
    if (_disposed || (upgrade ? !canUpgrade : !canConnect)) return;
    busy = true;
    message = null;
    validation = null;
    _changed();
    try {
      final result = await call(companyId, upgrade ? 'upgrade' : 'start_customer');
      if (_disposed) return;
      final uri = Uri.tryParse(result['authorization_url']?.toString() ?? '');
      if (uri == null || uri.scheme != 'https' || uri.host != 'einvoicing.wafeq.com' ||
          uri.port != 443 || uri.userInfo.isNotEmpty || uri.path != '/sandbox/oauth/authorize' ||
          uri.hasFragment || (result['environment'] != null && result['environment'] != 'sandbox')) {
        throw StateError('Invalid authorization URL');
      }
      status = {...?status, if (upgrade) 'upgrade_state': 'pending' else 'state': 'pending', 'own_attempt': true};
      _updateWindow(result, started: uri);
      _changed();
      await _openApproval();
    } catch (_) {
      if (_disposed) return;
      if (!upgrade) status = null;
      message = 'Could not start approval. Select Refresh connection to check for an existing request.';
    } finally {
      busy = false;
      _changed();
    }
  }
  Future<void> validateSample() async{
    if(!canValidate||_disposed)return;
    busy=true;message=null;validation=null;_changed();
    try{
      final result=await call(companyId,'validate_sample');
      if(!_disposed){validation=result;readSample(result['sample']);}
    }catch(_){if(!_disposed)validation={'validation_status':'unavailable'};}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  Future<void> runSampleOperation(String action) async{
    if(_disposed||!(action=='send_sample'?canSend:action=='track_sample'&&canTrack))return;
    busy=true;sampleMessage=null;_changed();
    try{
      final result=await call(companyId,action);
      if(!_disposed){
        if(result['sample'] is Map)readSample(result['sample']);
        final outcome=result['operation_status'];
        sampleMessage=switch(outcome){
          'accepted'=>'Wafeq accepted the test invoice. Check delivery separately.',
          'tracked'=>'Sandbox delivery status refreshed.',
          'already_reserved'=>'This sample is already reserved or submitted; no new invoice was created.',
          'setup_required'=>'Sandbox API key setup required.',
          'permission_required'=>'Sandbox permission required. Refresh connection.',
          'tracking_unavailable'=>'Delivery status could not be verified. The original submission is preserved.',
          _=>'Review required. Refresh connection and inspect Wafeq before resending.',
        };
        if(action=='track_sample'){
          final reason=switch(result['tracking_reason']){
            'provider_http_error'=>'Wafeq rejected the document lookup',
            'list_http_error'=>'Wafeq rejected the list lookup',
            'identity_mismatch'=>'Provider document identity does not match',
            'duplicate_document_match'=>'Multiple matches for the same document',
            'unexpected_tax_status'=>'Delivery read successfully; provider tax status is inconsistent with sandbox. FTA status remains unverified',
            'delivery_status_missing_or_unknown'=>'Provider did not return a recognized delivery status',
            'document_lookup_failed'=>'Document not found in the provider lookup',
            'unexpected_response'=>'Unexpected provider response format',
            'tax_status_not_returned'=>'Delivery read successfully; FTA status not returned',
            'invalid_provider_json'=>'Provider response could not be decoded',
            'provider_request_failed'=>'Provider request failed or timed out',
            'list_lookup_failed'=>'Fallback lookup failed',
            'authorization_recheck_failed'=>'Company authorization could not be rechecked',
            'status_save_failed'=>'Delivery status could not be saved',
            _=>null,
          };
          final http=result['tracking_http_status'];
          if(reason!=null)sampleMessage='${sampleMessage??''}\n$reason${http is int?' (HTTP $http)':''}.';
          if(result['tracking_reason']=='unexpected_tax_status'&&result['observed_tax_status'] is String)sampleMessage='${sampleMessage??''}\nProvider tax status: ${result['observed_tax_status']}.';
        }
        if(action=='send_sample'&&result['sample'] is! Map&&outcome!='setup_required'&&outcome!='permission_required')sample={...?sample,'status':'needs_review'};
      }
    }catch(_){if(!_disposed){
      if(action=='send_sample')sample={...?sample,'status':'needs_review'};
      sampleMessage='Request result unknown. Refresh connection and inspect Wafeq before taking further action.';
    }}
    finally{if(!_disposed){busy=false;_changed();}}
  }
  @override
  void dispose(){_approvalUrl=null;_disposed=true;super.dispose();}
}

class _ApprovalGuide extends StatefulWidget {
  const _ApprovalGuide(this.controller);
  final WafeqSandboxController controller;

  @override
  State<_ApprovalGuide> createState() => _ApprovalGuideState();
}

class _ApprovalGuideState extends State<_ApprovalGuide> {
  late final Timer _timer;
  bool _atDeadline = false;

  @override
  void initState() {
    super.initState();
    // Only check while the connection panel is visible. Rebuild just this countdown.
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final c = widget.controller;
      if (!c.awaitingApproval) return;
      final expired = c.secondsLeft == 0;
      if ((expired && !_atDeadline) || timer.tick % 5 == 0) {
        unawaited(c.refresh(automatic: true));
      }
      _atDeadline = expired;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final remaining = c.secondsLeft;
    final retry = c.upgradePending ? 'Approve invoice permissions' : 'Connect Wafeq';
    final time = remaining == null ? null
        : '${(remaining ~/ 60).toString().padLeft(2, '0')}:${(remaining % 60).toString().padLeft(2, '0')}';
    final waiting = remaining != 0 && !c.exchanging;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c.exchanging ? 'Finishing approval…' : remaining == 0 ? 'Checking whether approval finished…'
            : time == null ? 'Approval expires 10 minutes after you start' : '$time left to approve',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        if (waiting) ...[
          if (c.status?['own_attempt'] == false)
            const Text('Another administrator started this request. Ask them to finish approval in Wafeq.')
          else ...[
            Text(c.upgradePending
                ? 'Approve invoice permissions in Wafeq for the same test taxpayer.'
                : 'Select a fictional test taxpayer in the Wafeq tab and approve access.'),
            Text(c.canReopen ? 'Closed the tab? Select Reopen Wafeq to continue.'
                : 'Closed the tab? Restore it from your browser history. On Windows, press Ctrl+Shift+T.'),
          ],
          Text('If time runs out, select $retry to start again.'),
        ],
        const Text('InfitBooks checks automatically while this page is open.'),
        if (c.canReopen) ...[
          const SizedBox(height: 10),
          FilledButton.icon(onPressed: c.busy ? null : c.reopen,
              icon: const Icon(Icons.open_in_new), label: const Text('Reopen Wafeq')),
        ],
      ]),
    );
  }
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
        Text('Wafeq sandbox connection',style:Theme.of(context).textTheme.titleLarge),
        WafeqConnectionBadge(controller:controller),
      ]),
      const SizedBox(height:16),
      if(controller.awaitingApproval)_ApprovalGuide(controller)
      else Text(switch(state){
        'authorized'=>controller.status?['upgrade_state']=='retry'?'Invoice approval ended. Select Approve invoice permissions to try again.':'Your sandbox business authorization is recorded.',
        'retry'=>'Approval expired or was unsuccessful. Select Connect Wafeq to try again.',
        null=>'Refresh to check the sandbox connection.',
        _=>controller.configured?'Authorize a fictional sandbox taxpayer.':'Refresh to check setup. An administrator must configure the provider before authorization.',
      }),
      const SizedBox(height:16),
      const Text('Service provider: Wafeq'),
      const SizedBox(height:6),
      const Text('Environment: Sandbox (test only)'),
      if(controller.status?['provider_setup'] is Map)...[
        const SizedBox(height:10),
        if(controller.status?['provider_setup']['callback_ready']==false||
            (controller.status?['provider_setup']['callback_ready']==null&&controller.status?['provider_setup']['hosted_callback_ready']==false))
          const Text('Sandbox callback setup is incomplete. InfitBooks support must configure a hosted callback or the approved local test callback.'),
        if(controller.status?['provider_setup']['oauth_credentials_ready']==false)
          const Text('InfitBooks support must finish the sandbox authorization setup.'),
        if(controller.status?['provider_setup']['api_key_ready']==false)
          const Text('Sandbox API setup is incomplete. Provider tests are not ready.'),
      ],
      if(controller.status!=null&&!controller.configured)
        const Padding(padding:EdgeInsets.only(top:10),child:Text('Contact InfitBooks support to enable the Wafeq sandbox connection.')),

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
        if(state=='authorized'&&!controller.upgradePending)FilledButton.icon(onPressed:controller.canProbe?controller.probe:null,icon:const Icon(Icons.verified_outlined),label:const Text('Test API access')),
        if(controller.canUpgrade)OutlinedButton.icon(onPressed:controller.approveInvoicePermission,icon:const Icon(Icons.lock_open_outlined),label:const Text('Approve invoice permissions')),
        if(state!='authorized'&&!controller.awaitingApproval)FilledButton.icon(onPressed:controller.canConnect?controller.connect:null,icon:const Icon(Icons.link),label:const Text('Connect Wafeq')),
        OutlinedButton.icon(onPressed:controller.busy?null:controller.refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh connection')),
      ]),
      if(controller.busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
      if(controller.message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(controller.message!)),
      const SizedBox(height:16),
      const Text('Sandbox only. Test taxpayer and buyer identities are used. Live setup is separate.'),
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
      const Text('Test data only. Validation saves a separate sandbox sample; submission requires confirmation. No real invoice or FTA report.'),
      const SizedBox(height:12),
      if(!controller.invoicePermission)Text(controller.upgradePending?'Invoice permission approval is pending. Refresh connection after approval.':'Approve invoice permissions in ASP Connection first.'),
      if(controller.invoicePermission&&controller.sample==null)FilledButton.icon(onPressed:controller.canValidate?controller.validateSample:null,icon:const Icon(Icons.fact_check_outlined),label:const Text('Validate sample invoice')),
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
      if(controller.sample!=null)...[
        const SizedBox(height:16),
        Text(controller.sampleLabel,style:const TextStyle(fontWeight:FontWeight.bold)),
        if(controller.sample?['invoice_number']!=null)Text('Saved test invoice: ${controller.sample?['invoice_number']}'),
        if(controller.sample?['document_id']!=null)Text('Wafeq document: ${controller.sample?['document_id']}'),
        if(controller.sample?['submission_status']!=null)Text('Initial submission: ${controller.sample?['submission_status']}'),
        if(controller.sample?['provider_document_status']!=null)Text('Wafeq document status: ${controller.sample?['provider_document_status']}'),
        if(controller.sample?['delivery_status']!=null)Text('Simulated delivery: ${controller.sample?['delivery_status']}'),
        if(controller.sample?['sandbox_tax_response']=='reported')const Text('Tax report: Reported (simulated)',style:TextStyle(color:Color(0xFF167548),fontWeight:FontWeight.w700))
        else if(controller.sample?['tdd_status']!=null)Text('FTA: ${controller.sample?['tdd_status']} (sandbox)')
        else if(controller.sample?['delivery_status']!=null)const Text('FTA status: unverified (sandbox)',style:TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.w700)),
        if(controller.sample?['delivery_status']!=null)const Text('Real FTA reporting is disabled in sandbox.'),
        if(controller.sample?['http_status']!=null)Text('Submission HTTP status: ${controller.sample?['http_status']}'),
        const SizedBox(height:10),
        Wrap(spacing:12,runSpacing:8,children:[
          if(controller.sampleState=='validated')FilledButton.icon(onPressed:controller.canSend?() async{
            final confirmed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:const Text('Submit sandbox invoice?'),content:const Text('Send the saved fictional AED 1,050 test invoice to Wafeq sandbox. No real invoices or FTA reports. Only one submission is allowed for this sample.'),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm sandbox submission'))]));
            if(confirmed==true)await controller.runSampleOperation('send_sample');
          }:null,icon:const Icon(Icons.send_outlined),label:const Text('Submit sandbox invoice')),
          if(controller.sampleState=='accepted')OutlinedButton.icon(onPressed:controller.canTrack?()=>controller.runSampleOperation('track_sample'):null,icon:const Icon(Icons.refresh),label:const Text('Check delivery status')),
        ]),
      ],
      if(controller.sampleMessage!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(controller.sampleMessage!)),
    ])));
  }
}

class WafeqPercentageValidation extends StatelessWidget{
  const WafeqPercentageValidation({super.key,required this.controller});
  final WafeqSandboxController controller;
  String amount(Object? value)=>value is int?'AED ${(value/100).toStringAsFixed(2)}':'—';
  @override
  Widget build(BuildContext context){
    final result=controller.fixtureResult;
    final results=result?['results'];
    final state=result?['fixture_status'];
    return Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Contract billing validation',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('Test a fictional AED 10,000 contract: 30% advance, 40% progress and 30% final. Nothing is submitted or saved as an invoice.'),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:controller.canValidateFixtures?controller.validateFixtures:null,icon:const Icon(Icons.fact_check_outlined),label:const Text('Validate 3 contract test invoices')),
      if(result!=null)...[
        const SizedBox(height:12),
        Text(switch(state){
          'validated'=>'All 3 sandbox checks passed',
          'review_required'=>'One or more checks need review',
          'permission_required'=>'Invoice permission required',
          'setup_required'=>'Sandbox API key setup required',
          _=>'Validation unavailable. Try again.',
        },style:TextStyle(fontWeight:FontWeight.bold,color:state=='validated'?const Color(0xFF167548):const Color(0xFF996000))),
        if(results is List)for(final raw in results)if(raw is Map)...[
          const Divider(height:24),
          Text('${raw['stage']} — ${raw['status']}',style:const TextStyle(fontWeight:FontWeight.bold)),
          if(raw['expected'] is Map)...[
            Text('Local net: ${amount(raw['expected']['net_fils'])} • VAT: ${amount(raw['expected']['vat_fils'])}'),
            Text('Local total: ${amount(raw['expected']['total_fils'])}'),
          ],
          if(raw['route']!=null)Text('Wafeq route: ${raw['route']} • Type: ${raw['document_type']}'),
          if(raw['http_status']!=null)Text('HTTP: ${raw['http_status']}'),
          if(raw['errors'] is List&&(raw['errors'] as List).isNotEmpty)Text('Errors: ${(raw['errors'] as List).join(', ')}'),
          if(raw['warnings'] is List&&(raw['warnings'] as List).isNotEmpty)Text('Warnings: ${(raw['warnings'] as List).join(', ')}'),
        ],
        const SizedBox(height:12),
        const Text('Amounts above are reconciled locally. Wafeq validation does not independently return totals. Provider amount reconciliation remains pending.'),
      ],
      const Divider(height:32),
      Text('Sandbox contract submission',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('One saved fictional contract per company. Send each stage in order. Never sends your actual ERP invoices.'),
      const SizedBox(height:12),
      if(controller.canPrepareContract)FilledButton.icon(onPressed:()=>controller.contractOperation('prepare_contract'),icon:const Icon(Icons.save_outlined),label:const Text('Prepare 3 test invoices')),
      if(controller.contract?['state']=='review_required')const Text('Batch needs review. Do not create replacement invoices.'),
      if(controller.contract==null)const Text('Refresh connection to load the saved test batch.'),
      if(controller.contract?['rows'] is List && (controller.contract!['rows'] as List).length==3 && (controller.contract!['rows'] as List).every((r)=>r is Map&&r['xml_status']=='matched'))
        const Text('All 3 electronic invoice XML checks matched',style:TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF167548))),
      if(controller.contract?['rows'] is List)for(final row in controller.contract!['rows'] as List)if(row is Map)...[
        const Divider(height:24),
        Text('${row['stage']} — ${row['status']}',style:const TextStyle(fontWeight:FontWeight.bold)),
        SelectableText('${row['invoice_number']}'),
        Text('Expected: ${amount(row['total_fils'])} (net ${amount(row['net_fils'])}, VAT ${amount(row['vat_fils'])})'),
        if(row['document_id']!=null)SelectableText('Wafeq document: ${row['document_id']}'),
        if(row['submission_status']!=null)Text('Initial submission: ${row['submission_status']}'),
        if(row['delivery_status']!=null)Text('Simulated delivery: ${row['delivery_status']}'),
        if(row['sandbox_tax_response']!=null)Text('Simulated tax response: ${row['sandbox_tax_response']}'),
        if(row['observed_total_fils']!=null)Text('Wafeq total: ${amount(row['observed_total_fils'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
        Text(switch(row['amount_status']){
          'total_matched'=>row['xml_status']=='matched'?'Grand total and XML verification matched.':'Grand total matches. Net and VAT still need independent evidence.',
          'mismatch'=>'AMOUNT MISMATCH — stop and review.',
          'unavailable'=>'Provider total not available in verified response.',
          _=>'Provider total not checked.',
        }),
        if(row['status']=='accepted')...[
          const SizedBox(height:8),
          Text(switch(row['xml_status']){
            'matched'=>'XML verification: Matched',
            'mismatch'=>'XML verification: Mismatch — review required',
            'unavailable'=>'XML verification: Unavailable',
            _=>'XML verification: Pending',
          },style:TextStyle(fontWeight:FontWeight.bold,color:row['xml_status']=='matched'?const Color(0xFF167548):const Color(0xFF996000))),
          if(row['xml_result'] is Map)...[
            if(row['xml_result']['net_fils']!=null)Text('XML net: ${amount(row['xml_result']['net_fils'])} • VAT: ${amount(row['xml_result']['vat_fils'])} • Total: ${amount(row['xml_result']['total_fils'])}'),
            if(row['xml_result']['reference_count']!=null)Text('Previous invoice references: ${row['xml_result']['reference_count']}'),
            if(row['xml_result']['checks'] is Map)Wrap(spacing:8,runSpacing:4,children:[
              for(final entry in (row['xml_result']['checks'] as Map).entries)
                Chip(avatar:Icon(entry.value==true?Icons.check_circle_outline:Icons.error_outline,size:16,color:entry.value==true?const Color(0xFF167548):const Color(0xFF996000)),label:Text(entry.key.toString().replaceAll('_',' '))),
            ]),
            if(row['xml_result']['line_values'] is Map)Text('XML line: quantity ${row['xml_result']['line_values']['quantity']??'—'} • unit ${row['xml_result']['line_values']['unit']??'—'} • price ${row['xml_result']['line_values']['price']??'—'} • VAT rate ${row['xml_result']['line_values']['vat_percent']??'—'}%'),
            if(row['xml_result']['reason']!=null)Text('Reason: ${row['xml_result']['reason']}'),
            if(row['xml_result']['redirect_host']!=null)SelectableText('Download host needs verification: ${row['xml_result']['redirect_host']}'),
            if(row['xml_sha256']!=null)SelectableText('XML fingerprint: ${row['xml_sha256']}',style:const TextStyle(fontSize:11)),
          ],
        ],
      ],
      const SizedBox(height:12),
      Wrap(spacing:12,runSpacing:8,children:[
        if(controller.canSendContract)FilledButton.icon(onPressed:() async{
          final stage=controller.nextContract;
          final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:Text('Submit ${stage??''} test invoice?'),content:const Text('Send only the saved fictional invoice to Wafeq sandbox. No real invoice or FTA report.'),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm test submission'))]));
          if(ok==true&&stage==controller.nextContract)await controller.contractOperation('send_contract_$stage');
        },icon:const Icon(Icons.send_outlined),label:Text('Submit ${controller.nextContract} test invoice')),
        OutlinedButton.icon(onPressed:controller.canTrackContract?()=>controller.contractOperation('track_contract'):null,icon:const Icon(Icons.refresh),label:const Text('Check contract amounts and delivery')),
        OutlinedButton.icon(onPressed:controller.canVerifyContractXml?()=>controller.contractOperation('verify_contract_xml'):null,icon:const Icon(Icons.fact_check_outlined),label:const Text('Verify electronic invoice XML')),
        OutlinedButton(onPressed:controller.busy?null:controller.refresh,child:const Text('Reload test batch')),
      ]),
      if(controller.busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
      if(controller.contractMessage!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(controller.contractMessage!)),
      const Divider(height:32),
      WafeqGuidedErpTest(controller:controller),

    ])));
  }
}

class WafeqGuidedErpTest extends StatefulWidget{
  const WafeqGuidedErpTest({super.key,required this.controller});
  final WafeqSandboxController controller;
  @override
  State<WafeqGuidedErpTest> createState()=>_WafeqGuidedErpTestState();
}
class _WafeqGuidedErpTestState extends State<WafeqGuidedErpTest>{
  WafeqSandboxController get controller=>widget.controller;
  Timer? _poll;
  int _attempts=0;
  void _syncPolling(){
    if(!controller.erpEvidencePending||_attempts>=4){_poll?.cancel();_poll=null;return;}
    _poll??=Timer.periodic(const Duration(seconds:15),(_){
      if(!mounted||!controller.erpEvidencePending||_attempts>=4){_poll?.cancel();_poll=null;return;}
      if(controller.canTrackErpTest){
        _attempts++;
        unawaited(controller.refreshErpEvidence());
      }
    });
  }
  @override
  void initState(){super.initState();controller.addListener(_syncPolling);_syncPolling();}
  @override
  void didUpdateWidget(covariant WafeqGuidedErpTest oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.controller!=controller){
      oldWidget.controller.removeListener(_syncPolling);_poll?.cancel();_poll=null;_attempts=0;
      controller.addListener(_syncPolling);_syncPolling();
    }
  }
  @override
  void dispose(){controller.removeListener(_syncPolling);_poll?.cancel();super.dispose();}
  String amount(Object? value)=>value is int?'AED ${(value/100).toStringAsFixed(2)}':'—';
  @override
  Widget build(BuildContext context){
    final s=controller.erpTest;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('ERP-generated sandbox test',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('One separate fictional invoice using the same guided draft engine as actual ERP invoices. It does not use real company, customer or invoice details.'),
      const SizedBox(height:8),
      const Text('Taxable: AED 1,234.57 • VAT: AED 61.73 • Total: AED 1,296.30'),
      const SizedBox(height:12),
      if(s==null)
        FilledButton.icon(onPressed:controller.canPrepareErpTest?()=>controller.runErpTest('prepare_erp_test'):null,icon:const Icon(Icons.fact_check_outlined),label:const Text('Validate ERP test invoice'))
      else...[
        Text(switch(s['status']){
          'validated'=>'Validated — ready for sandbox submission',
          'submitting'=>'Submission reserved — do not resend',
          'accepted'=>'Accepted by Wafeq sandbox',
          'connection_changed'=>'Test belongs to another authorization',
          _=>'Review required — do not resend',
        },style:const TextStyle(fontWeight:FontWeight.bold)),
        if(s['invoice_number']!=null)SelectableText('${s['invoice_number']}'),
        if(s['document_id']!=null)SelectableText('Provider document: ${s['document_id']}'),
        if(s['submission_status']!=null)Text('Initial submission: ${s['submission_status']}'),
        if(controller.status?['erp_test_webhook'] is Map)Text('Latest signed sandbox notification: ${controller.status?['erp_test_webhook']['status_hint']??'status changed'} — independently refresh to confirm.'),
        if(s['provider_document_status']!=null)Text('Provider status: ${s['provider_document_status']}'),
        if(s['delivery_status']!=null)Text('Simulated delivery: ${s['delivery_status']}'),
        if(s['sandbox_tax_response']!=null)Text('Simulated tax response: ${s['sandbox_tax_response']}'),
        if(s['observed_total_fils']!=null)Text('Wafeq total: ${amount(s['observed_total_fils'])}'),
        if(s['status']=='accepted')Text(switch(s['amount_status']){
          'total_matched'=>s['xml_status']=='matched'?'Grand total and independent XML checks matched.':'Grand total matched. Independent XML checks still required.',
          'mismatch'=>'AMOUNT MISMATCH — stop and review.',
          _=>'Grand total not independently verified.',
        },style:TextStyle(fontWeight:FontWeight.bold,color:s['amount_status']=='total_matched'?const Color(0xFF167548):const Color(0xFF996000))),
        if(s['status']=='accepted')...[
          Text(switch(s['xml_status']){
            'matched'=>'XML verification: Matched',
            'mismatch'=>'XML verification: Mismatch — stop and review',
            'unavailable'=>'XML verification: Unavailable — retry read only',
            _=>'XML verification: Pending',
          },style:TextStyle(fontWeight:FontWeight.bold,color:s['xml_status']=='matched'?const Color(0xFF167548):const Color(0xFF996000))),
          if(s['xml_result'] is Map)...[
            if(s['xml_result']['net_fils']!=null)Text('XML net: ${amount(s['xml_result']['net_fils'])} • VAT: ${amount(s['xml_result']['vat_fils'])} • Total: ${amount(s['xml_result']['total_fils'])}'),
            if(s['xml_result']['checks'] is Map)Wrap(spacing:8,runSpacing:4,children:[
              for(final entry in (s['xml_result']['checks'] as Map).entries)
                Chip(label:Text('${entry.key}: ${entry.value==true?"PASS":"FAIL"}')),
            ]),
            if(s['xml_result']['reason']!=null)Text('Reason: ${s['xml_result']['reason']}'),
            if(s['xml_result']['redirect_host']!=null)SelectableText('Download host needs verification: ${s['xml_result']['redirect_host']}'),
            if(s['xml_sha256']!=null)SelectableText('XML fingerprint: ${s['xml_sha256']}',style:const TextStyle(fontSize:11)),
          ],
        ],
        const SizedBox(height:8),
        Wrap(spacing:12,runSpacing:8,children:[
          if(s['status']=='validated')FilledButton.icon(onPressed:controller.canSendErpTest?() async{
            final confirmed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:const Text('Submit fictional ERP test invoice?'),content:const Text('Send only the dedicated AED 1,296.30 synthetic invoice to Wafeq sandbox. Actual invoice drafts cannot be sent. This test can be submitted only once.'),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm sandbox submission'))]));
            if(confirmed==true){await controller.runErpTest('send_erp_test');await controller.refreshErpEvidence();}
          }:null,icon:const Icon(Icons.send_outlined),label:const Text('Submit ERP test invoice')),
          if(const ['submitting','needs_review'].contains(s['status']))OutlinedButton.icon(onPressed:controller.canRecoverErpTest?() async{await controller.runErpTest('recover_erp_test');await controller.refreshErpEvidence();}:null,icon:const Icon(Icons.manage_search),label:const Text('Recover original receipt')),
          if(s['status']=='accepted')OutlinedButton.icon(onPressed:controller.canTrackErpTest?controller.refreshErpEvidence:null,icon:const Icon(Icons.refresh),label:const Text('Refresh delivery, total & XML')),
          if(s['status']=='accepted')OutlinedButton.icon(onPressed:controller.canVerifyErpTestXml?()=>controller.runErpTest('verify_erp_test_xml'):null,icon:const Icon(Icons.fact_check_outlined),label:const Text('Verify ERP test XML')),
        ]),
      ],
      const SizedBox(height:8),
      OutlinedButton(onPressed:controller.busy?null:controller.refresh,child:const Text('Reload ERP test status')),
      if(controller.erpTestMessage!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(controller.erpTestMessage!)),
      const SizedBox(height:8),
      if(controller.erpEvidencePending)Text(_attempts<4?'Pending evidence is refreshed automatically while this screen is open.':'Automatic checks paused. Refresh evidence when needed.'),
      const Text('Sandbox only. No real FTA reporting or customer delivery.'),
    ]);
  }
}

