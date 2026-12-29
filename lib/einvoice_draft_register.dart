import 'einvoice_outcome.dart';
import 'einvoice_provider.dart';
import 'package:flutter/material.dart';
import 'wafeq_sandbox_connection.dart';
import 'commercial_document_format.dart';
import 'einvoice_production_panel.dart';

typedef LocalDraftRecheck=Future<Map<String,dynamic>> Function(int companyId,String draftId);
Future<Map<String,dynamic>> recheckLocalDraft(int companyId,String draftId) async {
  final r=await invoiceProvider.request(InvoiceMode.sandbox,companyId,'recheck_local_draft',{'draft_id':draftId});
  if(r.status!=200||r.data is! Map)throw StateError('Local recheck failed');
  return Map<String,dynamic>.from(r.data as Map);
}

typedef LiveDraftCheck=Future<Map<String,dynamic>> Function(int companyId,String draftId);
Future<Map<String,dynamic>> checkLiveDraft(int companyId,String draftId) async {
  final r=await invoiceProvider.request(InvoiceMode.live,companyId,'check_draft',{'draft_id':draftId});
  if(r.status!=200||r.data is! Map){throw StateError('Live readiness unavailable');}
  return Map<String,dynamic>.from(r.data as Map);
}
String localDraftStatus(Map row){
  if(row['source_state']!='version_matches'){return 'Needs attention';}
  return row['local_review_at']!=null?'Reviewed locally':'Review required';
}

/// Historical evidence, never an approval or submission queue.
class EInvoiceDraftRegister extends StatefulWidget {
  const EInvoiceDraftRegister({super.key,required this.companyId,required this.call,this.recheck=recheckLocalDraft,this.liveCheck=checkLiveDraft});
  final int companyId;
  final SandboxConnectionCall call;
  final LocalDraftRecheck recheck;
  final LiveDraftCheck liveCheck;
  @override
  State<EInvoiceDraftRegister> createState()=>_EInvoiceDraftRegisterState();
}
class _EInvoiceDraftRegisterState extends State<EInvoiceDraftRegister> {
  late Future<Map<String,dynamic>> future;
  final search=TextEditingController();
  String filter='All drafts';
  @override
  void initState(){super.initState();future=widget.call(widget.companyId,'list_local_drafts');}
  @override
  void didUpdateWidget(covariant EInvoiceDraftRegister oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.call!=widget.call){
      search.clear();filter='All drafts';future=widget.call(widget.companyId,'list_local_drafts');
    }
  }
  @override
  void dispose(){search.dispose();super.dispose();}
  String text(Object? x)=>x?.toString()??'—';
  String amount(Object? x)=>x is int?'AED ${docMoney(x)}':'—';
  String sourceLabel(Object? x)=>switch(x){
    'version_matches'=>'Source version matches — re-review required',
    'source_changed'=>'Source changed — rebuild and review',
    'removed'=>'Removed — blocked',
    'credited'=>'Credited — blocked',
    'not_eligible'=>'Not eligible — blocked',
    _=>'Source unavailable — blocked',
  };
  void details(Map row)=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
    title:const Text('Saved draft'),
    content:SizedBox(width:520,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Invoice: ${text(row['invoice_number'])}'),
      Text('Customer: ${text(row['buyer_name'])}'),
      Text('Prepared  ${checkedTime(row['prepared_at'])}'),
      Text(switch(row['stage']){
        'advance'=>'Advance payment',
        'progress'=>'Progress payment',
        'final'=>'Final payment',
        _=>'Check the billing stage',
      }),
      if(row['local_review_at']!=null)Text('Reviewed  ${checkedTime(row['local_review_at'])}'),
      const Divider(),
      Text('Taxable: ${amount(row['net_fils'])}'),
      Text('VAT: ${amount(row['vat_fils'])}'),
      Text('Total: ${amount(row['total_fils'])}'),
      const Divider(),
      Text(sourceLabel(row['source_state'])),
      const SizedBox(height:8),
      const SizedBox(height:8),
      if(row['requirements'] is List && (row['requirements'] as List).isNotEmpty)
        for(final code in (row['requirements'] as List).toSet())
          Text(switch(code){
            'production_identity_review'=>'Confirm your company and the buyer’s details.',
            'due_date_review'=>'Check the payment due date.',
            'scope_and_tax_review'=>'Confirm whether e-invoicing applies and check the VAT rate.',
            'prior_credit_einvoice_review'=>'Check earlier credit notes and cancellations.',
            'prior_einvoice_confirmation'=>'Confirm which earlier invoices were sent electronically.',
            'contract_history_review'=>'Compare the contract with earlier invoices.',
            _=>'Review the saved invoice before sending.',
          }),
      const Text('Saving this draft does not send the invoice.'),
      if(row['source_state']=='version_matches'&&row['id'] is String)...[
        const SizedBox(height:12),
        _LocalDraftPreflight(companyId:widget.companyId,draftId:row['id'] as String,call:widget.recheck),
        if(row['local_review_at']!=null)_LiveDraftReadiness(companyId:widget.companyId,draftId:row['id'] as String,call:widget.liveCheck),
        if(row['local_review_at']!=null&&row['invoice_number'] is String&&row['total_fils'] is int)EInvoiceProductionPanel(companyId:widget.companyId,draftId:row['id'] as String,invoiceNumber:row['invoice_number'] as String,totalFils:row['total_fils'] as int),
      ],
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  ));
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Outgoing e-invoice draft register',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:6),
    const Text('Your latest 50 saved drafts. No invoices have been sent from this register.'),
    const SizedBox(height:12),
    Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      SizedBox(width:280,child:TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Search invoice or customer',prefixIcon:Icon(Icons.search)))),
      DropdownButton<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:filter,items:const ['All drafts','Review required','Reviewed locally','Needs attention'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setState(()=>filter=v??'All drafts')),
      OutlinedButton.icon(onPressed:()=>setState(()=>future=widget.call(widget.companyId,'list_local_drafts')),icon:const Icon(Icons.refresh),label:const Text('Refresh draft register')),
    ]),
    const SizedBox(height:12),
    FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,state){
      if(state.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
      final result=state.data;
      if(state.hasError||result==null||result['send_enabled']!=false||result['draft_rows'] is! List)return const Text('Draft register unavailable. Verify company access and refresh.');
      final rows=(result['draft_rows'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId&&r['send_enabled']==false).toList();
      final q=search.text.trim().toLowerCase();
      final visible=rows.where((r)=>'${text(r['invoice_number'])} ${text(r['buyer_name'])}'.toLowerCase().contains(q)&&(filter=='All drafts'||localDraftStatus(r)==filter)).toList();
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:8,runSpacing:8,children:[
          for(final label in const ['Review required','Reviewed locally','Needs attention'])
            Chip(label:Text('$label: ${rows.where((r)=>localDraftStatus(r)==label).length}')),
        ]),
        Text('${visible.length} of ${rows.length} loaded drafts • Sending disabled'),
        if(result['truncated']==true)const Text('Older history exists. This view is limited to the newest 50 drafts.'),
        const SizedBox(height:8),
        if(visible.isEmpty)Text(rows.isEmpty?'No saved local drafts.':'No drafts match your search.')
        else for(final r in visible)Card(child:ListTile(
          title:Text('${text(r['invoice_number'])} • ${amount(r['total_fils'])}'),
          subtitle:Text('${text(r['buyer_name'])}\n${checkedTime(r['prepared_at'])} • ${sourceLabel(r['source_state'])}${r['local_review_at']!=null?' • Local review recorded':''}'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>details(r),
        )),
      ]);
    }),
  ])));
}

class _LocalDraftPreflight extends StatefulWidget {
  const _LocalDraftPreflight({required this.companyId,required this.draftId,required this.call});
  final int companyId;
  final String draftId;
  final LocalDraftRecheck call;
  @override
  State<_LocalDraftPreflight> createState()=>_LocalDraftPreflightState();
}
class _LocalDraftPreflightState extends State<_LocalDraftPreflight>{
  bool busy=false;
  String? message;
  @override
  void initState(){super.initState();run();}
  Future<void> run() async {
    if(busy)return;
    setState((){busy=true;message=null;});
    String result;
    try{
      final r=await widget.call(widget.companyId,widget.draftId);
      result=r['send_enabled']!=false?'Unverified response — blocked.':r['status']=='local_evidence_matches'?'Saved invoice matches the draft. Business, tax and billing checks are still required.':'The saved invoice could not be confirmed. Rebuild and review.';
    }catch(_){result='Local recheck unavailable. Retry before continuing.';}
    if(mounted)setState((){message=result;busy=false;});
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    OutlinedButton.icon(onPressed:busy?null:run,icon:const Icon(Icons.fact_check_outlined),label:const Text('Refresh local checks')),
    if(busy)...[const LinearProgressIndicator(),const Text('Checking current invoice details…')],
    if(message!=null)Text(message!),
  ]);
}

class _LiveDraftReadiness extends StatefulWidget{
  const _LiveDraftReadiness({required this.companyId,required this.draftId,required this.call});
  final int companyId;
  final String draftId;
  final LiveDraftCheck call;
  @override
  State<_LiveDraftReadiness> createState()=>_LiveDraftReadinessState();
}
class _LiveDraftReadinessState extends State<_LiveDraftReadiness>{
  bool busy=false;
  String? message;
  Future<void> run() async{
    if(busy)return;
    setState((){busy=true;message=null;});
    String result;
    try{
      final r=await widget.call(widget.companyId,widget.draftId);
      result=r['send_enabled']!=false?'Unverified response. Sending blocked.':r['status']=='identity_checks_matched'&&r['seller_status']=='matched'&&r['buyer_status']=='reachable'?'Registered seller matches and buyer address is reachable. Check the tax and billing history before sending.':switch(r['reason']){
        'live_setup_required'=>'Connect the company in Live setup first.',
        'local_review_required'=>'Confirm the invoice review first.',
        'local_evidence_changed'=>'Invoice details changed or could not be verified. Review again.',
        'registered_seller_review'||'seller_details_changed'=>'Review the registered company details.',
        'buyer_not_reachable'=>'Buyer is not reachable on Peppol. Review reporting route.',
        'buyer_lookup_unconfirmed'=>'Buyer address lookup unavailable. Retry later.',
        _=>'Live readiness not confirmed. Sending remains disabled.',
      };
    }catch(_){result='Live readiness unavailable. Sending remains disabled.';}
    if(mounted){setState((){message=result;busy=false;});}
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const SizedBox(height:12),
    OutlinedButton.icon(onPressed:busy?null:run,icon:const Icon(Icons.verified_user_outlined),label:const Text('Check live readiness')),
    const Text('Read-only identity and electronic address checks. No invoice is transmitted.'),
    if(busy)const LinearProgressIndicator(),
    if(message!=null)Text(message!),
  ]);
}

