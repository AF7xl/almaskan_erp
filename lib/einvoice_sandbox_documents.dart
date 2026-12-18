import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';
import 'wafeq_sandbox_connection.dart';

typedef SandboxDocumentCall=Future<Map<String,dynamic>> Function(int company,String action,Map<String,dynamic> fields);
typedef SandboxInvoiceLoader=Future<List<Map<String,dynamic>>> Function(int company);

Future<Map<String,dynamic>> callSandboxDocument(int company,String action,Map<String,dynamic> fields) async{
  final r=await Supabase.instance.client.functions.invoke('wafeq-sandbox-connect',body:{...fields,'company_id':company,'action':action});
  if(r.status!=200||r.data is! Map)throw StateError('Sandbox request unavailable');
  return Map<String,dynamic>.from(r.data as Map);
}

class EInvoiceSandboxDocuments extends StatefulWidget{
  const EInvoiceSandboxDocuments({super.key,required this.companyId,required this.loader,required this.connection,required this.openConnection,this.call=callSandboxDocument,this.registerOnly=false});
  final int companyId;
  final SandboxInvoiceLoader loader;
  final WafeqSandboxController connection;
  final VoidCallback openConnection;
  final SandboxDocumentCall call;
  final bool registerOnly;
  @override
  State<EInvoiceSandboxDocuments> createState()=>_EInvoiceSandboxDocumentsState();
}
class _EInvoiceSandboxDocumentsState extends State<EInvoiceSandboxDocuments>{
  List<Map<String,dynamic>>? invoices,documents;
  final search=TextEditingController();
  bool busy=false,ready=false,truncated=false;
  String? message;
  String scenario='delivery';
  Timer? _statusCheck;
  String? _checkingId;

  void _stopChecks() {
    _statusCheck?.cancel();
    _statusCheck = null;
    _checkingId = null;
  }

  void _scheduleCheck(Object? id, int remaining) {
    if (id is! String || remaining <= 0 || !ready || documents == null) return;
    final row = documents!.where((r) => r['id'] == id).firstOrNull;
    if (row == null || row['status'] != 'accepted' || row['connection_matches'] != true) return;
    final state = row['tracking_state'];
    final pending = state == null || state == 'not_checked' ||
        const ['not_found', 'report_pending'].contains(row['tracking_reason']) ||
        (state == 'verified' && const ['queued', 'sending', 'sent', 'retrying', 'received_by_ap'].contains(row['delivery_status']));
    if (!pending) return;
    _checkingId = id;
    _statusCheck = Timer(const Duration(seconds: 10), () {
      if (!mounted || busy) return;
      unawaited(run('sandbox_invoice_track', {'sandbox_id': id}, remaining: remaining - 1));
    });
  }
  @override
  void initState(){super.initState();refresh();}
  @override
  void dispose(){_stopChecks();search.dispose();super.dispose();}
  Future<Map<String,dynamic>> call(String action,[Map<String,dynamic> fields=const {}])async{
    final r=await widget.call(widget.companyId,action,fields);
    if(r['environment']!='sandbox'||r['send_enabled']!=false)throw StateError('Unverified environment');
    return r;
  }
  Future<void> readDocuments()async{
    final r=await call('sandbox_invoice_list');
    if(r['operation_status']!='listed'||r['documents'] is! List)throw StateError('Register unavailable');
    if(!mounted)return;
    final rows=(r['documents'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId).map((r)=>Map<String,dynamic>.from(r)).toList();
    setState((){documents=rows;ready=r['connection_ready']==true;truncated=r['truncated']==true;});
  }
  Future<void> refresh({bool loadInvoices=false}) async{
    if(busy)return;
    _stopChecks();
    setState((){busy=true;message=null;});
    try{
      if(loadInvoices){
        final list=await widget.loader(widget.companyId);
        if(!mounted)return;
        setState(()=>invoices=list.where((r)=>r['company_id']==widget.companyId&&r['status']=='issued').toList());
      }
      await readDocuments();
    }catch(_){if(mounted)setState((){ready=false;documents=null;message='Unable to load the sandbox register. Refresh or contact support.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<bool> confirm(String title,String body,String label) async{
    return await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:Text(body),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(label)),
      ]))==true;
  }
  String amount(Object? value)=>value is int?'AED ${docMoney(value)}':'Amount unavailable';
  String label(Object? value)=>value?.toString().replaceAll('_',' ')??'Not yet checked';
  String? blocked(Map r){
    if(r['_einvoice_removed']==true||r['_einvoice_credited']==true)return 'Removed or credited';
    if(r['kind']!='tax_invoice'||r['billing_mode']!='tax_percent')return 'This invoice type is not yet supported';
    if(r['id'] is! String||r['total_fils'] is! int)return 'Invoice details unavailable';
    return null;
  }
  String outcome(Object? s)=>switch(s){
    'prepared'=>'Sandbox draft created. Validate with Wafeq next.',
    'credit_prepared'=>'Full cancellation practice credit note created. Validate with Wafeq next.',
    'credit_original_required'=>'A delivered, reconciled and uncredited sandbox invoice is required. Check its status and generated XML first.',
    'already_prepared'=>'A test copy already exists for this practice scenario.',
    'validated'=>'Wafeq validation passed. Review and submit the test copy.',
    'validation_rejected'=>'Wafeq did not pass validation. Review the returned checks.',
    'expected_directory_block'=>'Practice check passed: Wafeq reported that the buyer directory is unavailable. Sending is blocked.',
    'validation_unavailable'=>'Wafeq validation could not be confirmed. Try validation again.',
    'accepted'=>'Wafeq accepted the test document. Check delivery status.',
    'submission_needs_review'=>'Wafeq recorded the submission, but the result is not the expected route. Check status; do not resend.',
    'tracked'=>'Status refreshed from Wafeq Sandbox.',
    'receipt_recovered'=>'Original receipt recovered. No duplicate was sent.',
    'receipt_unconfirmed'||'submission_unconfirmed'=>'Submission outcome not confirmed. Check the original receipt; do not resend.',
    'validation_expired'=>'Validation expired. Validate again before sending.',
    'validation_required'||'validation_changed'=>'Validation needs to be refreshed. Review and validate again.',
    'source_changed'=>'The saved invoice changed. Prepare the current version instead.',
    'unsupported_invoice'=>'This invoice is not an eligible standard-rated tax invoice or its amounts do not reconcile.',
    'permission_required'||'setup_required'=>'Connect and authorize Wafeq Sandbox first.',
    'tracking_unavailable'=>'Submission saved. See the latest check on the document below.',
    'tracking_needs_review'=>'The returned provider status or amount needs review. Do not resend.',
    'tracking_required'=>'Check the provider status and amount before verifying the XML.',
    'xml_matched'=>'The generated XML matched the expected invoice identity, VAT and amounts.',
    'xml_mismatch'=>'The generated XML did not match the expected invoice. Review the result.',
    'xml_previous_evidence'=>'Previous XML evidence is retained.',
    'xml_changed'=>'The returned XML changed. The original evidence is retained; contact support.',
    'xml_unavailable'=>'The generated XML could not be verified. No compliance result is assumed.',
    'already_reserved_or_not_validated'||'already_submitted'=>'The invoice is already reserved, submitted, or needs validation.',
    _=>'Action not confirmed. Refresh the register before retrying.',
  };
  Future<void> run(String action,Map<String,dynamic> fields,{int remaining=3})async{
    if(busy)return;
    _stopChecks();
    setState((){busy=true;message=null;});
    try{
      final r=await call(action,fields);
      if(!mounted)return;
      setState(()=>message=outcome(r['operation_status']));
      await readDocuments();
      if(mounted && const ['sandbox_invoice_submit','sandbox_invoice_track','sandbox_invoice_recover'].contains(action)
          && const ['accepted','tracked','tracking_unavailable','receipt_recovered'].contains(r['operation_status'])){
        _scheduleCheck(fields['sandbox_id'],remaining);
      }
    }catch(_){if(mounted)setState((){ready=false;documents=null;message='Request result unavailable. Refresh the register before taking another action. Never resend an uncertain submission.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> prepare(Map<String,dynamic> row)async{
    final selected=scenario;
    if(!await confirm('Create sandbox e-invoice?','Copy the reconciled amounts from ${row['invoice_number']} (${amount(row['total_fils'])}) into a separate fictional test invoice. Practice scenario: ${scenarioLabel(selected)}. The original financial record will not change.','Create test draft')||!mounted)return;
    await run('sandbox_invoice_prepare',{'invoice_id':row['id'],'confirmed':true,if(selected!='delivery')'scenario':selected});
  }
  Future<void> preparePractice()async{
    final selected=scenario;
    if(!await confirm('Create fictional practice invoice?','Practise with a fictional AED 1,000.00 invoice plus AED 50.00 VAT. Scenario: ${scenarioLabel(selected)}. No ERP invoice or accounting entry will be created.','Create practice invoice')||!mounted)return;
    await run('sandbox_practice_prepare',{'confirmed':true,'scenario':selected});
  }
  Future<void> submit(Map<String,dynamic> row)async{
    final credit=row['document_kind']=='credit_note';
    if(!await confirm('Send to Wafeq Sandbox?','Submit ${credit?'the full test credit note':'the test invoice'} ${row['invoice_number']} (${amount(row['total_fils'])}) to Wafeq’s actual test API. No live FTA report or real delivery occurs.','Confirm sandbox submission')||!mounted)return;
    await run('sandbox_invoice_submit',{'sandbox_id':row['id'],'confirmed':true,'validation_revision':row['revision']});
  }
  Future<void> prepareCredit(Map<String,dynamic> row)async{
    if(!await confirm('Practise a full credit note?','Create a separate, full cancellation credit note for test invoice ${row['invoice_number']} (${amount(row['total_fils'])}). This does not reverse or modify the actual ERP invoice.','Create practice credit note')||!mounted)return;
    await run('sandbox_credit_prepare',{'sandbox_id':row['id'],'confirmed':true});
  }
  String scenarioLabel(Object? s)=>switch(s){
    'reporting_only'=>'Buyer not on Peppol — simulated reporting only',
    'directory_unavailable'=>'Buyer directory unavailable — validation blocked',
    _=>'Normal simulated delivery',
  };
  String trackingGuide(Map<String,dynamic> row) {
    final reason = row['tracking_reason'];
    if (row['connection_matches'] != true) return 'Check the original company connection in ASP connection.';
    if (row['xml_status'] == 'mismatch') return 'The generated XML differs from the test invoice. Review it before continuing.';
    if (row['tracking_state'] == 'needs_review' || row['tracking_state'] == 'unavailable') {
      return switch (reason) {
        'permission' => 'Wafeq denied access. Open ASP connection and check the permissions for this test taxpayer.',
        'rate_limit' => 'Wafeq has paused status requests. Wait a minute before checking again.',
        'network' => 'InfitBooks could not reach Wafeq. Check your connection and try Check status again.',
        'not_found' => 'The document is not visible in Wafeq yet. Check again shortly.',
        'missing_identity' => 'Wafeq returned an incomplete document reference. Check the sandbox reference in Wafeq.',
        'identity_conflict' || 'duplicate_match' => 'The document details do not uniquely match the saved invoice. Review the reference in Wafeq.',
        'currency_conflict' || 'amount_conflict' || 'amount_mismatch' => 'The returned currency or total does not match. Compare the amounts with Wafeq.',
        'missing_amount' => 'Wafeq has not returned a usable AED total. Check again shortly.',
        'report_pending' => 'Wafeq is processing the simulated tax report.',
        'report_problem' => 'Review the simulated tax response in Wafeq.',
        'delivery_problem' || 'route_conflict' || 'document_problem' => 'Review the delivery result and selected practice scenario in Wafeq.',
        'missing_delivery' || 'missing_report' || 'invalid_response' => 'Wafeq returned incomplete status details. Check again or contact support.',
        _ => 'The last check could not verify the result. Select Check status to try again.',
      };
    }
    return switch (row['delivery_status']) {
      'forwarded' => 'The test provider forwarded the invoice. Receipt by the buyer is unconfirmed.',
      'delivered_confirmed' => 'Simulated delivery confirmed. This does not indicate buyer approval.',
      'sent' || 'received_by_ap' => 'Awaiting the simulated buyer’s response. Delivery is still in progress.',
      'not_applicable' => 'Reporting-only practice. No buyer delivery is expected.',
      _ => 'Wafeq has the submission. Delivery is still in progress.',
    };
  }

  Widget document(Map<String,dynamic> row){
    final status=row['status'],allowed=ready&&row['connection_matches']==true&&!busy;
    final credit=row['document_kind']=='credit_note';
    final hasCredit=documents?.any((item)=>item['parent_sandbox_id']==row['id'])==true;
    final canPrepareCredit=!credit&&!hasCredit&&status=='accepted'&&row['scenario']=='delivery'&&row['tracking_state']=='verified'&&row['xml_status']=='matched'&&row['amount_status']=='total_matched'&&const ['forwarded','delivered_confirmed'].contains(row['delivery_status']);
    final strictValidation=row['validation_contract_version']==2&&row['revision'] is int&&row['scenario']!='directory_unavailable';
    final codes=[if(row['validation_errors'] is List)...row['validation_errors'] as List,if(row['validation_warnings'] is List)...row['validation_warnings'] as List];
    return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('${credit?'Practice credit note for ':''}${row['source_invoice_number']} — ${amount(row['total_fils'])}',style:Theme.of(context).textTheme.titleMedium),
      Text('Sandbox reference: ${row['invoice_number']}'),
      Text('Practice: ${scenarioLabel(row['scenario'])}'),
      Text('Net: ${amount(row['net_fils'])} · VAT: ${amount(row['vat_fils'])} · Total: ${amount(row['total_fils'])}'),
      Text('Status: ${status=='accepted'?'Submission recorded':label(status)}',style:const TextStyle(fontWeight:FontWeight.bold)),
      if(status=='validated'&&!strictValidation)const Text('Refresh validation before sending this test copy.'),
      if(row['connection_matches']!=true)const Text('This document belongs to a previous authorization. Actions are unavailable.'),
      if(codes.isNotEmpty)Text('Wafeq checks: ${codes.map((x)=>x.toString()).join(', ')}'),
      if(row['document_id']!=null)...[
        const SizedBox(height:8),
        Text(trackingGuide(row),style:const TextStyle(fontWeight:FontWeight.w600)),
        if(_checkingId!=null&&_checkingId==row['id'])
          const Text('Checking again automatically. No need to resend.')
        else if(row['tracking_state']=='unavailable'||row['tracking_state']=='needs_review')
          const Text('Do not resend this invoice.'),
        const SizedBox(height:8),
        SelectableText('Wafeq document: ${row['document_id']}'),
        Text('Provider acknowledgment: ${label(row['submission_status'])}'),
        if(row['tracking_state']=='unavailable'&&row['tracking_reason']!='report_pending')
          const Text('Last known results may be out of date.')
        else if(row['tracking_state']=='verified'&&row['amount_status']=='total_matched'&&row['xml_status']=='not_checked'&&!credit&&row['scenario']=='delivery')
          const Text('Next, select Verify generated XML to compare the invoice details.'),
        if(row['delivery_status']!=null)Text('Simulated delivery: ${label(row['delivery_status'])}'),
        if(row['tax_observation'] is String && (row['tax_observation'] as String).startsWith('simulated_'))
          Text('Simulated tax report: ${label(row['tax_observation']).substring(10)}'),
        Text('Amount verification: ${label(row['amount_status'])}'),
        if(row['observed_total_fils']!=null)Text('Provider total: ${amount(row['observed_total_fils'])}'),
        if(row['tracking_reason']!='report_pending')
          Text('Status check: ${label(row['tracking_state'])}'),
        if(row['tracking_checked_at']!=null)Text('Last check (UTC): ${row['tracking_checked_at']}'),
        if(!credit&&row['scenario']!='reporting_only')Text('XML reconciliation: ${label(row['xml_status'])}'),
        if(credit)const Text('Credit note XML reconciliation is not yet available. This is practice only.'),
        if(hasCredit)const Text('A linked practice credit note exists.'),
        if(row['xml_status']=='mismatch'||row['tracking_state']=='needs_review')const Text('Review required. Provider results do not establish a correct e-invoice.',style:TextStyle(fontWeight:FontWeight.bold)),
        const Text('FTA reporting: not sent (Sandbox).'),
      ],
      if(const ['submitting','uncertain'].contains(status))const Text('Submission outcome unknown. Recover the original receipt; do not resend.'),
      const SizedBox(height:8),
      Wrap(spacing:8,runSpacing:8,children:[
        if(const ['draft','invalid','validated'].contains(status))OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_validate',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.fact_check_outlined),label:Text(status=='validated'?'Revalidate':'Validate with Wafeq')),
        if(status=='validated'&&strictValidation)FilledButton.icon(onPressed:allowed?()=>submit(row):null,icon:const Icon(Icons.send_outlined),label:Text(credit?'Send sandbox credit note':'Send sandbox e-invoice')),
        if(status=='accepted')OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_track',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.refresh),label:const Text('Check status')),
        if(!credit&&status=='accepted'&&row['scenario']!='reporting_only'&&row['tracking_state']=='verified'&&row['amount_status']=='total_matched')OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_verify_xml',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.verified_outlined),label:const Text('Verify generated XML')),
        if(canPrepareCredit)OutlinedButton.icon(onPressed:allowed?()=>prepareCredit(row):null,icon:const Icon(Icons.assignment_return_outlined),label:const Text('Practise credit note')),
        if(const ['submitting','uncertain'].contains(status))OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_recover',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.receipt_long_outlined),label:const Text('Recover receipt')),
      ]),
    ])));
  }
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text(widget.registerOnly?'Sandbox submission status':'Outgoing invoices — Sandbox',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:8),
    const Text('Try a fictional invoice, or create an independent test copy of an issued tax invoice. Validate, submit and track in Wafeq Sandbox without creating a financial entry or sending real customer identities.'),
    const SizedBox(height:12),
    if(!widget.registerOnly)...[
      DropdownButtonFormField<String>(value:scenario,isExpanded:true,decoration:const InputDecoration(labelText:'Practice scenario'),items:const [
        DropdownMenuItem(value:'delivery',child:Text('Normal simulated delivery')),
        DropdownMenuItem(value:'reporting_only',child:Text('Buyer not on Peppol')),
        DropdownMenuItem(value:'directory_unavailable',child:Text('Buyer directory unavailable')),
      ],onChanged:busy?null:(value){if(value!=null)setState(()=>scenario=value);}),
      const SizedBox(height:12),
    ],
    Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton.icon(onPressed:busy?null:widget.openConnection,icon:const Icon(Icons.link),label:const Text('ASP connection')),
      if(!widget.registerOnly)...[
        FilledButton.icon(onPressed:busy||!ready?null:preparePractice,icon:const Icon(Icons.science_outlined),label:const Text('Try a practice invoice')),
        OutlinedButton.icon(onPressed:busy?null:()=>refresh(loadInvoices:true),icon:const Icon(Icons.receipt_long_outlined),label:const Text('Load issued invoices')),
      ],
      OutlinedButton.icon(onPressed:busy?null:()=>refresh(),icon:const Icon(Icons.refresh),label:const Text('Refresh sandbox register')),
    ]),
    const SizedBox(height:8),
    if(busy)const LinearProgressIndicator(),
    if(message!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(message!,style:const TextStyle(fontWeight:FontWeight.w600))),
    if(documents!=null&&!ready)const Text('Wafeq sandbox connection or invoice permission is required before preparing a test draft.'),
    if(!widget.registerOnly&&invoices!=null)...[
      const SizedBox(height:12),
      TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Find invoice number')),
      const SizedBox(height:8),
      if(invoices!.isEmpty)const Text('No issued invoices available. Create a tax invoice in your accounting workspace first.'),
      for(final row in invoices!.where((r)=>'${r['invoice_number']}'.toLowerCase().contains(search.text.trim().toLowerCase())).take(100))
        Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('${row['invoice_number']} — ${amount(row['total_fils'])}',style:const TextStyle(fontWeight:FontWeight.w700)),
          if(blocked(row)!=null)Text(blocked(row)!),
          if(blocked(row)==null)TextButton.icon(onPressed:!busy&&ready?()=>prepare(row):null,icon:const Icon(Icons.add),label:const Text('Prepare sandbox e-invoice')),
        ]))),
    ],
    if(documents!=null)...[
      const Divider(height:28),
      Text('Sandbox documents',style:Theme.of(context).textTheme.titleMedium),
      if(truncated)const Text('Showing the latest 100 sandbox documents. Older records remain stored.'),
      if(documents!.isEmpty)const Text('No sandbox documents prepared yet.'),
      for(final row in documents!)document(row),
    ],
  ])));
}
