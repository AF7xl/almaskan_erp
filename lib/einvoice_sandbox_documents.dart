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
  @override
  void initState(){super.initState();if(widget.registerOnly)refresh();}
  @override
  void dispose(){search.dispose();super.dispose();}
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
    'already_prepared'=>'A test copy already exists for this invoice version.',
    'validated'=>'Wafeq validation passed. Review and submit the test copy.',
    'validation_rejected'=>'Wafeq did not pass validation. Review the returned checks.',
    'validation_unavailable'=>'Wafeq validation could not be confirmed. Try validation again.',
    'accepted'=>'Wafeq accepted the test document. Check delivery status.',
    'tracked'=>'Status refreshed from Wafeq Sandbox.',
    'receipt_recovered'=>'Original receipt recovered. No duplicate was sent.',
    'receipt_unconfirmed'||'submission_unconfirmed'=>'Submission outcome not confirmed. Check the original receipt; do not resend.',
    'validation_expired'=>'Validation expired. Validate again before sending.',
    'source_changed'=>'The saved invoice changed. Prepare the current version instead.',
    'unsupported_invoice'=>'This invoice is not an eligible standard-rated tax invoice or its amounts do not reconcile.',
    'permission_required'||'setup_required'=>'Connect and authorize Wafeq Sandbox first.',
    'tracking_unavailable'=>'Provider status not verified. Refresh status again.',
    'already_reserved_or_not_validated'||'already_submitted'=>'The invoice is already reserved, submitted, or needs validation.',
    _=>'Action not confirmed. Refresh the register before retrying.',
  };
  Future<void> run(String action,Map<String,dynamic> fields)async{
    if(busy)return;
    setState((){busy=true;message=null;});
    try{
      final r=await call(action,fields);
      if(!mounted)return;
      setState(()=>message=outcome(r['operation_status']));
      await readDocuments();
    }catch(_){if(mounted)setState((){ready=false;documents=null;message='Request result unavailable. Refresh the register before taking another action. Never resend an uncertain submission.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> prepare(Map<String,dynamic> row)async{
    if(!await confirm('Create sandbox e-invoice?','Copy the reconciled amounts from ${row['invoice_number']} (${amount(row['total_fils'])}) to a test invoice with a fictional buyer and a new sandbox reference. The original financial record will not change.','Create test draft')||!mounted)return;
    await run('sandbox_invoice_prepare',{'invoice_id':row['id'],'confirmed':true});
  }
  Future<void> submit(Map<String,dynamic> row)async{
    if(!await confirm('Send to Wafeq Sandbox?','Submit ${row['invoice_number']} (${amount(row['total_fils'])}) to Wafeq’s actual test API. No live FTA report or real delivery occurs.','Confirm sandbox submission')||!mounted)return;
    await run('sandbox_invoice_submit',{'sandbox_id':row['id'],'confirmed':true});
  }
  Widget document(Map<String,dynamic> row){
    final status=row['status'],allowed=ready&&row['connection_matches']==true&&!busy;
    final codes=[if(row['validation_errors'] is List)...row['validation_errors'] as List,if(row['validation_warnings'] is List)...row['validation_warnings'] as List];
    return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('${row['source_invoice_number']} — ${amount(row['total_fils'])}',style:Theme.of(context).textTheme.titleMedium),
      Text('Sandbox reference: ${row['invoice_number']}'),
      Text('Status: ${label(status)}',style:const TextStyle(fontWeight:FontWeight.bold)),
      if(row['connection_matches']!=true)const Text('This document belongs to a previous authorization. Actions are unavailable.'),
      if(codes.isNotEmpty)Text('Wafeq checks: ${codes.map((x)=>x.toString()).join(', ')}'),
      if(row['document_id']!=null)...[
        SelectableText('Wafeq document: ${row['document_id']}'),
        Text('Provider acknowledgment: ${label(row['submission_status'])}'),
        Text('Simulated delivery: ${label(row['delivery_status'])}'),
        Text('Amount verification: ${label(row['amount_status'])}'),
        if(row['observed_total_fils']!=null)Text('Provider total: ${amount(row['observed_total_fils'])}'),
        const Text('FTA reporting: not sent (Sandbox).'),
      ],
      if(const ['submitting','uncertain'].contains(status))const Text('Submission outcome unknown. Recover the original receipt; do not resend.'),
      const SizedBox(height:8),
      Wrap(spacing:8,runSpacing:8,children:[
        if(const ['draft','invalid','validated'].contains(status))OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_validate',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.fact_check_outlined),label:Text(status=='validated'?'Revalidate':'Validate with Wafeq')),
        if(status=='validated')FilledButton.icon(onPressed:allowed?()=>submit(row):null,icon:const Icon(Icons.send_outlined),label:const Text('Send sandbox e-invoice')),
        if(status=='accepted')OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_track',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.refresh),label:const Text('Check status')),
        if(const ['submitting','uncertain'].contains(status))OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_recover',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.receipt_long_outlined),label:const Text('Recover receipt')),
      ]),
    ])));
  }
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text(widget.registerOnly?'Sandbox submission status':'Outgoing invoices — Sandbox',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:8),
    const Text('Connect Wafeq’s real test environment. Select an issued tax invoice, create an independent copy, validate, submit and track it. No real customer identity or invoice number is sent; only reconciled financial amounts and a test reference leave InfitBooks.'),
    const SizedBox(height:12),
    Wrap(spacing:8,runSpacing:8,children:[
      OutlinedButton.icon(onPressed:busy?null:widget.openConnection,icon:const Icon(Icons.link),label:const Text('ASP connection')),
      if(!widget.registerOnly)FilledButton.icon(onPressed:busy?null:()=>refresh(loadInvoices:true),icon:const Icon(Icons.receipt_long_outlined),label:const Text('Load issued invoices')),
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
