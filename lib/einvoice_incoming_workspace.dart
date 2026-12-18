import 'einvoice_provider.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'wafeq_live_setup.dart';
import 'commercial_document_format.dart';
import 'einvoice_production_panel.dart';
import 'incoming_accounting_panel.dart';

String incomingMoney(Object? v)=>v is int?'AED ${docMoney(v)}':'—';
String incomingStatus(Map row)=>switch(row['status']){
  'pending_review'=>'Needs review',
  'approved_for_accounting_review'=>'Approved for accounting review',
  'excluded'=>'Excluded',
  'vat_reviewed'=>'VAT reviewed — not posted',
  'posted'=>'Posted to expenses',
  _=>'Status unconfirmed',
};
bool incomingVisible(Map r,String filter,String query){
  if(filter!='all'&&r['status']!=filter)return false;
  return '${r['supplier_name']} ${r['supplier_trn']} ${r['invoice_number']}'.toLowerCase().contains(query.trim().toLowerCase());
}
bool incomingAmountsMatch(Map r){
  final n=r['net_fils'],v=r['vat_fils'],t=r['total_fils'];
  return n is int&&v is int&&t is int&&n>0&&n<=1000000000000&&v==(n*5+50)~/100&&t==n+v;
}
class EInvoiceIncomingWorkspace extends StatefulWidget{
  const EInvoiceIncomingWorkspace({super.key,required this.companyId,this.call=callLiveSetup,this.production=callProduction});
  final int companyId;
  final LiveSetupCall call;
  final ProductionCall production;
  @override
  State<EInvoiceIncomingWorkspace> createState()=>_EInvoiceIncomingWorkspaceState();
}
class _EInvoiceIncomingWorkspaceState extends State<EInvoiceIncomingWorkspace>{
  late Future<Map<String,dynamic>> future;
  final search=TextEditingController();
  String filter='all';
  bool busy=false;
  int offset=0;
  String? syncMessage;
  @override
  void initState(){super.initState();load();}
  void load(){future=widget.call(widget.companyId,'list_incoming_workspace');}
  @override
  void didUpdateWidget(covariant EInvoiceIncomingWorkspace oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.call!=widget.call){search.clear();filter='all';busy=false;offset=0;syncMessage=null;load();}
  }
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<void> review(Map r,bool enabled)async{
    final company=widget.companyId;
    final decision=await showDialog<Map<String,String>>(context:context,builder:(_)=>_IncomingDetail(row:r,reviewEnabled:enabled));
    if(!mounted||company!=widget.companyId||decision==null||busy||!enabled||!incomingAmountsMatch(r))return;
    setState(()=>busy=true);
    var message='Review not confirmed. Refresh before retrying.';
    try{
      final result=await widget.production(company,'review_incoming',{'document_id':r['id'],'evidence_sha256':r['evidence_sha256'],...decision});
      if(result['company_id']==company&&result['id']==r['id']&&result['status']==decision['decision']&&result['financial_posted']==false){message='Review saved. No expense or VAT entry posted.';}
    }catch(_){/* no raw provider or personal information exposed */}
    finally{if(mounted&&company==widget.companyId){setState((){busy=false;load();});ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));}}
  }
  Future<void> inboundSetup({bool? auto})async{
    if(busy)return;
    final company=widget.companyId;
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(auto==null?'Authorize inbound invoices':auto?'Enable automatic retrieval':'Stop automatic retrieval'),content:Text(auto==false?'Stop future automatic scans. Existing records stay unchanged.':'Inbound reception is separate from sending and may consume provider credits. Confirm you are authorized to enable this access and accept applicable provider charges. No invoice is sent or paid.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm'))]));
    if(!mounted||company!=widget.companyId||yes!=true||busy)return;
    setState(()=>busy=true);
    var message='Inbound operation unavailable.';
    try{
      final r=await widget.production(company,auto==null?'start_incoming':'set_incoming_auto_sync',{'confirmed':true,'cost_acknowledged':auto!=false,if(auto!=null)'enabled':auto});
      if(!mounted||company!=widget.companyId)return;
      if(r['company_id']==company&&r['environment']=='live'&&r['send_enabled']==false){
        if(auto==null){
          final uri=Uri.tryParse(r['authorization_url']?.toString()??'');
          if(uri!=null&&invoiceProvider.permitsApproval(InvoiceMode.live,uri)&&await launchUrl(uri,mode:LaunchMode.externalApplication))message='Complete inbound approval in $invoiceProviderName, then refresh. Automatic retrieval remains disabled.';
        }else if(r['status']=='configured'&&r['enabled']==auto){message=auto?'Automatic retrieval preference saved. Scheduler activation is still required.':'Automatic retrieval disabled.';}
      }
    }catch(_){/* no provider details */}
    finally{if(mounted&&company==widget.companyId)setState((){busy=false;syncMessage=message;load();});}
  }
  Future<void> sync()async{
    if(busy)return;
    final company=widget.companyId;
    final confirmed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Retrieve supplier invoices'),content:const Text('Read one page of received documents through the connected provider. Inbound access may consume provider credits. This does not create any financial entries.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Retrieve'))]));
    if(!mounted||company!=widget.companyId||confirmed!=true||busy)return;
    setState(()=>busy=true);
    var message='Retrieval not confirmed. Review the inbox before retrying.';
    try{
      final r=await widget.production(company,'sync_incoming_page',{'offset':offset});
      if(!mounted||company!=widget.companyId)return;
      if(r['company_id']==company&&r['environment']=='live'&&r['financial_posted']==false&&r['status']=='page_checked'&&r['next_offset'] is int){
        offset=r['more_possible']==true?r['next_offset'] as int:0;
        message='Received: ${r['received']} · Already received: ${r['duplicates']} · Needs attention: ${r['attention']}. No expenses posted.';
      }
    }catch(_){/* generic message */}
    finally{if(mounted&&company==widget.companyId)setState((){busy=false;syncMessage=message;load();});}
  }
  Widget metric(String label,String value,IconData icon)=>Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon),const SizedBox(height:8),Text(value,style:Theme.of(context).textTheme.headlineSmall),Text(label)])));
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Supplier invoice inbox',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:6),const Text('Review electronic supplier invoices before recording expenses, payables or input VAT.'),
    const SizedBox(height:12),
    Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      SizedBox(width:260,child:TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Search supplier or invoice',prefixIcon:Icon(Icons.search)))),
      OutlinedButton.icon(onPressed:busy?null:()=>setState(load),icon:const Icon(Icons.refresh),label:const Text('Refresh inbox')),
    ]),
    Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:()=>showDialog<void>(context:context,builder:(_)=>SupplierPayablesDialog(companyId:widget.companyId,call:widget.production)),icon:const Icon(Icons.account_balance_wallet_outlined),label:const Text('Supplier payables'))),
    const SizedBox(height:12),
    FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,state){
      if(state.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
      final data=state.data;
      if(state.hasError||data==null||data['company_id']!=widget.companyId||data['environment']!='live'||data['financial_posted']!=false||data['send_enabled']!=false||data['rows'] is! List)return const Text('Incoming invoice inbox unavailable. Refresh to try again.');
      final rows=(data['rows'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId).toList();
      final visible=rows.where((r)=>incomingVisible(r,filter,search.text)).toList();
      final enabled=data['review_enabled']==true;
      final setup=data['incoming_setup'];
      final auto=setup is Map&&setup['auto_sync'] is Map?setup['auto_sync'] as Map:const <String,dynamic>{};
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(data['sync_enabled']!=true)const Text('Live reception is disabled. You need approval to receive supplier invoices.')
        else Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:busy?null:sync,icon:const Icon(Icons.cloud_download_outlined),label:Text(offset==0?'Sync received invoices':'Retrieve next page'))),
        if(setup is Map)Text(switch(setup['state']){'authorized'||'authorized_incoming'=>'Receiving connected','pending'||'exchanging'=>'Waiting for your approval',_=>'Check access to incoming invoices'}),
        if(data['onboarding_enabled']==true)OutlinedButton(onPressed:busy?null:()=>inboundSetup(),child:const Text('Authorize incoming invoices')),
        if(data['auto_sync_available']==true||auto['enabled']==true)SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Automatic supplier invoice retrieval'),subtitle:const Text('Requires your permission to check for new invoices'),value:auto['enabled']==true,onChanged:busy?null:(v)=>inboundSetup(auto:v)),
        if(auto['last_status']!=null)Text('Invoices needing attention  ${auto['last_attention']??0}'),
        if(syncMessage!=null)Text(syncMessage!),
        if(busy)const LinearProgressIndicator(),
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:8,children:[
          metric('Received (shown)',rows.length.toString(),Icons.inbox_outlined),
          metric('Needs review',rows.where((r)=>r['status']=='pending_review').length.toString(),Icons.fact_check_outlined),
          metric('Possible duplicate',rows.where((r)=>r['possible_existing_expense']==true).length.toString(),Icons.warning_amber_outlined),
        ]),
        if(data['truncated']==true)const Text('Latest 50 documents only. Counts refer to displayed records.'),
        const SizedBox(height:12),
        Wrap(spacing:8,children:[for(final item in [('all','All'),('pending_review','Needs review'),('approved_for_accounting_review','Reviewed'),('vat_reviewed','VAT reviewed'),('posted','Posted'),('excluded','Excluded')])ChoiceChip(label:Text(item.$2),selected:filter==item.$1,onSelected:(_)=>setState(()=>filter=item.$1))]),
        const SizedBox(height:10),
        if(visible.isEmpty)Text(rows.isEmpty?'No supplier invoices received yet.':'No invoices match the selected filters.'),
        for(final r in visible)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('${r['supplier_name']??'Unknown supplier'}',style:const TextStyle(fontWeight:FontWeight.bold)),
          Text('${r['invoice_number']??'—'} · ${r['issue_date']??'—'}'),
          Text('Total: ${incomingMoney(r['total_fils'])}',style:Theme.of(context).textTheme.titleMedium),
          Wrap(spacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
            Chip(label:Text(incomingStatus(r))),
            if(r['possible_existing_expense']==true)const Chip(label:Text('Possible existing expense')),
            if(!incomingAmountsMatch(r))const Chip(label:Text('Amount review required')),
            TextButton(onPressed:busy?null:()=>review(r,enabled),child:const Text('View invoice')),
            if(data['accounting_enabled']==true&&const ['approved_for_accounting_review','vat_reviewed'].contains(r['status']))TextButton(onPressed:busy?null:()async{
              final company=widget.companyId;
              await showDialog<void>(context:context,builder:(_)=>IncomingAccountingDialog(companyId:company,row:r,call:widget.production));
              if(mounted&&company==widget.companyId)setState(load);
            },child:Text(r['status']=='vat_reviewed'?'Post expense':'Review input VAT')),
          ]),
        ]))),
      ]);
    }),
  ])));
}
class _IncomingDetail extends StatefulWidget{
  const _IncomingDetail({required this.row,required this.reviewEnabled});
  final Map row;
  final bool reviewEnabled;
  @override
  State<_IncomingDetail> createState()=>_IncomingDetailState();
}
class _IncomingDetailState extends State<_IncomingDetail>{
  final reason=TextEditingController();
  @override
  void dispose(){reason.dispose();super.dispose();}
  @override
  Widget build(BuildContext context){
    final r=widget.row;
    final can=widget.reviewEnabled&&r['status']=='pending_review'&&incomingAmountsMatch(r);
    return AlertDialog(title:Text('Supplier invoice ${r['invoice_number']??''}'),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Supplier: ${r['supplier_name']??'—'}'),Text('TRN: ${r['supplier_trn']??'—'}'),Text('Issue date: ${r['issue_date']??'—'}'),Text('Due date: ${r['due_date']??'Not specified'}'),
      const Divider(),Text('Taxable: ${incomingMoney(r['net_fils'])}'),Text('VAT: ${incomingMoney(r['vat_fils'])}'),Text('Total: ${incomingMoney(r['total_fils'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
      const Divider(),Text(incomingStatus(r)),
      if(r['possible_existing_expense']==true)const Text('Possible duplicate: reconcile the existing expense before proceeding.'),
      const Text('Review does not authorize input VAT recovery, payment or expense posting.'),
      if(can)TextField(controller:reason,maxLength:800,maxLines:2,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Review reason')),
    ]))),actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close')),
      if(can)TextButton(onPressed:reason.text.trim().length<8?null:()=>Navigator.pop(context,{'decision':'excluded','reason':reason.text.trim()}),child:const Text('Exclude')),
      if(can)FilledButton(onPressed:reason.text.trim().length<8||r['possible_existing_expense']==true?null:()=>Navigator.pop(context,{'decision':'approved_for_accounting_review','reason':reason.text.trim()}),child:const Text('Approve for accounting review')),
    ]);
  }
}
