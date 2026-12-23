import 'einvoice_outcome.dart';
import 'einvoice_provider.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'commercial_document_format.dart';
import 'erp_theme.dart';
import 'customer_journey.dart';
import 'wafeq_sandbox_connection.dart';

typedef SandboxDocumentCall=Future<Map<String,dynamic>> Function(int company,String action,Map<String,dynamic> fields);
typedef SandboxInvoiceLoader=Future<List<Map<String,dynamic>>> Function(int company);

Future<Map<String,dynamic>> callSandboxDocument(int company,String action,Map<String,dynamic> fields) async{
  final r=await invoiceProvider.request(InvoiceMode.sandbox,company,action,fields);
  if(r.status!=200||r.data is! Map)throw StateError('Sandbox request unavailable');
  return Map<String,dynamic>.from(r.data as Map);
}

class EInvoiceSandboxDocuments extends StatefulWidget{
  const EInvoiceSandboxDocuments({super.key,required this.companyId,required this.loader,required this.connection,required this.openConnection,this.call=callSandboxDocument,this.registerOnly=false,this.onCreate});
  final VoidCallback? onCreate;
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
  String dashboardFilter='all';
  String documentQuery='';
  String? selectedDocumentId;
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
    }catch(_){if(mounted)setState((){ready=false;documents=null;message='Could not load practice invoices. Refresh the list or contact support.';});}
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

  String? blocked(Map r){
    if(r['_einvoice_removed']==true||r['_einvoice_credited']==true)return 'Removed or credited';
    if(r['kind']!='tax_invoice'||r['billing_mode']!='tax_percent')return 'This invoice type is not yet supported';
    if(r['id'] is! String||r['total_fils'] is! int)return 'Invoice details unavailable';
    return null;
  }
  String? outcome(Object? s)=>switch(s){
    'prepared'||'credit_prepared'||'validated'||'accepted'||'tracked'||'tracking_unavailable'||'tracking_needs_review'||'xml_matched'=>null,
    'already_prepared'=>'Your practice copy is already in the list.',
    'validation_rejected'=>'Check the amounts and business details before trying again.',
    'expected_directory_block'=>'The buyer could not be found. Sending was blocked as expected.',
    'validation_unavailable'=>'We could not check the invoice. Please try again.',
    'credit_original_required'=>'Check the original invoice and confirm delivery before creating a credit note.',
    'receipt_recovered'=>'We found your original submission. No duplicate was sent.',
    'receipt_unconfirmed'||'submission_unconfirmed'||'submission_needs_review'=>'Check the original submission. Do not resend.',
    'validation_expired'||'validation_required'||'validation_changed'=>'Check the invoice again before sending.',
    'source_changed'=>'The original invoice changed. Make a new practice copy.',
    'unsupported_invoice'=>'Choose an issued tax invoice with standard VAT and matching totals.',
    'permission_required'||'setup_required'=>'Open Connection to finish setup.',
    'tracking_required'=>'Check the status before comparing the invoice.',
    'xml_mismatch'||'xml_changed'||'xml_previous_evidence'=>'Check the original amounts and details with support. Do not resend.',
    'xml_unavailable'=>'The invoice details could not be checked. Try again later.',
    'already_reserved_or_not_validated'||'already_submitted'=>'Review the latest status before continuing.',
    _=>'Refresh the list to check what happened. Do not resend.',
  };
  Future<void> run(String action,Map<String,dynamic> fields,{int remaining=3})async{
    if(busy)return;
    _stopChecks();
    setState((){busy=true;message=null;});
    try{
      final r=await call(action,fields);
      if(!mounted)return;
      setState((){
        message=outcome(r['operation_status']);
        if(fields['sandbox_id'] is String)selectedDocumentId=fields['sandbox_id'] as String;
        if(const ['prepared','already_prepared'].contains(r['operation_status'])){
          invoices=null;
          search.clear();
        }
      });
      await readDocuments();
      if(mounted && const ['sandbox_invoice_submit','sandbox_invoice_track','sandbox_invoice_recover'].contains(action)
          && const ['accepted','tracked','tracking_unavailable','receipt_recovered'].contains(r['operation_status'])){
        _scheduleCheck(fields['sandbox_id'],remaining);
      }
    }catch(_){if(mounted)setState((){ready=false;documents=null;message='We could not confirm the result. Refresh the list before continuing. Do not resend.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> prepare(Map<String,dynamic> row)async{
    final selected=scenario;
    if(!await confirm('Create a practice copy?','Use ${row['invoice_number']} for ${amount(row['total_fils'])} with a fictional buyer. The original invoice stays unchanged.','Create test draft')||!mounted)return;
    await run('sandbox_invoice_prepare',{'invoice_id':row['id'],'confirmed':true,if(selected!='delivery')'scenario':selected});
  }
  Future<void> preparePractice()async{
    final selected=scenario;
    if(!await confirm('Try a sample invoice?','Practise with AED 1,000.00 plus AED 50.00 VAT. Your accounts stay unchanged.','Create practice invoice')||!mounted)return;
    await run('sandbox_practice_prepare',{'confirmed':true,'scenario':selected});
  }
  Future<void> submit(Map<String,dynamic> row)async{
    final credit=row['document_kind']=='credit_note';
    final title = credit ? 'Send test credit note?' : 'Send test invoice?';
    if(!await confirm(title,'Send ${row['source_invoice_number']} for ${amount(row['total_fils'])} to $invoiceProviderName Sandbox? This is a test. Nothing goes to the real buyer or the FTA.','Confirm test send')||!mounted)return;
    await run('sandbox_invoice_submit',{'sandbox_id':row['id'],'confirmed':true,'validation_revision':row['revision']});
  }
  Future<void> prepareCredit(Map<String,dynamic> row)async{
    if(!await confirm('Practise a full credit note?','Practise cancelling ${row['source_invoice_number']} for ${amount(row['total_fils'])}. The original invoice stays unchanged.','Create practice credit note')||!mounted)return;
    await run('sandbox_credit_prepare',{'sandbox_id':row['id'],'confirmed':true});
  }
  String scenarioLabel(Object? s)=>switch(s){
    'reporting_only'=>'Report only',
    'directory_unavailable'=>'Buyer unavailable',
    _=>'Standard delivery',
  };
  Widget badge(InvoiceSummary summary) {
    final color = switch (summary.tone) {
      InvoiceTone.neutral => const Color(0xFF42545F),
      InvoiceTone.positive => const Color(0xFF116140),
      InvoiceTone.waiting => const Color(0xFF865400),
      InvoiceTone.attention => const Color(0xFFA42A20),
    };
    return Container(
      padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
      decoration:BoxDecoration(color:color.withValues(alpha:.09),borderRadius:BorderRadius.circular(12)),
      child:Text(summary.title,style:TextStyle(color:color,fontWeight:FontWeight.w700)),
    );
  }

  Widget document(Map<String,dynamic> row){
    final status=row['status'],allowed=ready&&row['connection_matches']==true&&!busy;
    final credit=row['document_kind']=='credit_note';
    final hasCredit=documents?.any((item)=>item['parent_sandbox_id']==row['id'])==true;
    final canPrepareCredit=!credit&&!hasCredit&&status=='accepted'&&row['scenario']=='delivery'&&row['tracking_state']=='verified'&&row['xml_status']=='matched'&&row['amount_status']=='total_matched'&&const ['forwarded','delivered_confirmed'].contains(row['delivery_status']);
    final strictValidation=row['validation_current']==true&&row['validation_contract_version']==2&&row['revision'] is int&&row['scenario']!='directory_unavailable';
    final summary = practiceSummary(row, currentValidation:strictValidation);
    final accepted = status == 'accepted';
    final canCompare = accepted && !credit && row['scenario']=='delivery' &&
        row['tracking_state']=='verified' && row['amount_status']=='total_matched' &&
        !const ['matched','mismatch'].contains(row['xml_status']);
    final comparing = _checkingId!=null && _checkingId==row['id'];
    final current = row['tracking_state']=='verified' || row['tracking_state']=='needs_review' ||
        row['tracking_reason']=='report_pending';
    final title = row['source_kind']=='practice' ? 'Sample invoice' : row['source_invoice_number'] ?? 'Practice invoice';
    return Card(key:ValueKey('practice-${row['id']}'),child:Padding(
      padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:10,runSpacing:6,children:[
        Text('${credit?'Credit note · ':''}$title',style:Theme.of(context).textTheme.titleMedium),
        Text(amount(row['total_fils']),style:Theme.of(context).textTheme.titleMedium),
      ]),
      const SizedBox(height:8),
      Wrap(spacing:10,runSpacing:6,crossAxisAlignment:WrapCrossAlignment.center,children:[
        badge(summary),
        if(row['scenario']!=null && row['scenario']!='delivery') Text(scenarioLabel(row['scenario'])),
        if(accepted && current) Text('Test report · ${reportingLabel(row['tax_observation'])}'),
      ]),
      const SizedBox(height:8),
      Text(summary.hint),
      if(comparing)const Text('Checking again automatically.'),
      if(accepted && current && row['amount_status']=='total_matched')const Text('Amount matches'),
      if(row['xml_status']=='matched' && current)const Text('Invoice details match'),
      if(hasCredit)const Text('A practice credit note is linked to this invoice.'),
      const SizedBox(height:10),
      Wrap(spacing:8,runSpacing:8,children:[
        if(const ['draft','invalid','validated'].contains(status) && !(status=='validated'&&strictValidation))
          FilledButton.icon(onPressed:allowed?()=>run('sandbox_invoice_validate',{'sandbox_id':row['id']}):null,
            icon:const Icon(Icons.fact_check_outlined),label:Text(credit?'Check credit note':'Check invoice')),
        if(status=='validated'&&strictValidation)...[
          FilledButton.icon(onPressed:allowed?()=>submit(row):null,icon:const Icon(Icons.send_outlined),label:Text(credit?'Send test credit note':'Send test invoice')),
          TextButton(onPressed:allowed?()=>run('sandbox_invoice_validate',{'sandbox_id':row['id']}):null,child:const Text('Check again')),
        ],
        if(accepted)OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_track',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.refresh),label:const Text('Check status')),
        if(canCompare)OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_verify_xml',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.verified_outlined),label:const Text('Check invoice details')),
        if(canPrepareCredit)OutlinedButton.icon(onPressed:allowed?()=>prepareCredit(row):null,icon:const Icon(Icons.assignment_return_outlined),label:const Text('Practise credit note')),
        if(const ['submitting','uncertain'].contains(status))OutlinedButton.icon(onPressed:allowed?()=>run('sandbox_invoice_recover',{'sandbox_id':row['id']}):null,icon:const Icon(Icons.receipt_long_outlined),label:const Text('Find original submission')),
      ]),
      ExpansionTile(
        tilePadding:EdgeInsets.zero,
        title:const Text('View details'),
        expandedCrossAxisAlignment:CrossAxisAlignment.start,
        children:[
          Text('Before VAT  ${amount(row['net_fils'])}'),
          Text('VAT  ${amount(row['vat_fils'])}'),
          if(accepted && current) Text(deliveryLabel(row['delivery_status'])),
          if(accepted && current && row['observed_total_fils']!=null) Text('Returned total  ${amount(row['observed_total_fils'])}'),
          if(accepted) Text('Last check  ${checkedTime(row['tracking_checked_at'])}'),
          if(credit) const Text('Detailed comparison is unavailable for practice credit notes.'),
          if(row['invoice_number']!=null)SelectableText('Support reference  ${row['invoice_number']}'),
        ],
      ),
    ])));
  }

  bool matchesDashboard(Map row,String key)=>switch(key){
    'all'=>true,
    'submitted'=>row['status']=='accepted',
    _=>practiceBucket(row).name==key,
  };
  Widget dashboard(List<Map<String,dynamic>> rows){
    final items=[
      ('all','Test documents',Icons.receipt_long_outlined,ErpStyle.brand),
      ('submitted','Submitted',Icons.send_outlined,const Color(0xFF3455A4)),
      ('delivered','Forwarded / delivered',Icons.check_circle_outline,const Color(0xFF167548)),
      ('failed','Failed',Icons.error_outline,const Color(0xFFB42318)),
      ('pending','Processing',Icons.schedule,const Color(0xFF996000)),
      ('review','Needs review',Icons.warning_amber_outlined,const Color(0xFF996000)),
    ];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Invoice overview',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:4),
      Text(truncated?'Latest 100 test documents only.':'Based on saved test records in this company.'),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,c){
        final cols=c.maxWidth>=1080?6:c.maxWidth>=700?3:2;
        final width=(c.maxWidth-(cols-1)*10)/cols;
        return Wrap(spacing:10,runSpacing:10,children:[
          for(final item in items)SizedBox(width:width,child:Semantics(button:true,selected:dashboardFilter==item.$1,child:Material(
            color:Colors.white,
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12),side:BorderSide(color:dashboardFilter==item.$1?item.$4:ErpStyle.line,width:dashboardFilter==item.$1?2:1)),
            child:InkWell(borderRadius:BorderRadius.circular(14),onTap:()=>setState(()=>dashboardFilter=item.$1),
              child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Container(padding:const EdgeInsets.all(8),decoration:BoxDecoration(color:item.$4.withValues(alpha:.09),borderRadius:BorderRadius.circular(8)),child:Icon(item.$3,color:item.$4,size:20)),const SizedBox(height:12),
                Text('${rows.where((row)=>matchesDashboard(row,item.$1)).length}',style:Theme.of(context).textTheme.headlineMedium),
                Text(item.$2,style:const TextStyle(fontWeight:FontWeight.w600)),
              ])))))),
        ]);
      }),
      const SizedBox(height:14),
      distribution(rows),
      const SizedBox(height:8),
      const Text('Submitted includes later outcomes. Forwarded does not mean buyer receipt. No real tax reporting.',style:TextStyle(color:ErpStyle.muted,fontSize:12)),
      const SizedBox(height:12),
      TextFormField(initialValue:documentQuery,onChanged:(value)=>setState(()=>documentQuery=value),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Find a test document')),
      const SizedBox(height:10),
    ]);
  }

  Widget distribution(List<Map<String,dynamic>> rows){
    final groups=[
      (PracticeBucket.delivered,'Forwarded / delivered',const Color(0xFF19815A)),
      (PracticeBucket.pending,'Processing',const Color(0xFF4B78BB)),
      (PracticeBucket.failed,'Failed',const Color(0xFFC43F3F)),
      (PracticeBucket.review,'Needs review',const Color(0xFFC88A28)),
      (PracticeBucket.draft,'Draft',const Color(0xFF94A3B8)),
      (PracticeBucket.reportOnly,'Report only',const Color(0xFF795FA6)),
      (PracticeBucket.viewOnly,'View only',const Color(0xFFCBD5E1)),
    ];
    final counts=groups.map((g)=>rows.where((row)=>practiceBucket(row)==g.$1).length).toList();
    return Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:Colors.white,border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Document status breakdown',style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:12),
      if(rows.isEmpty)const Text('No test documents yet.')
      else ...[
        ClipRRect(borderRadius:BorderRadius.circular(6),child:Row(children:[
          for(var n=0;n<groups.length;n++)if(counts[n]>0)Expanded(flex:counts[n],child:Container(height:12,color:groups[n].$3)),
        ])),
        const SizedBox(height:12),
        Wrap(spacing:14,runSpacing:8,children:[
          for(var n=0;n<groups.length;n++)if(counts[n]>0)Row(mainAxisSize:MainAxisSize.min,children:[
            Container(width:10,height:10,decoration:BoxDecoration(color:groups[n].$3,shape:BoxShape.circle)),
            const SizedBox(width:6),Text('${groups[n].$2} ${counts[n]}',style:const TextStyle(fontSize:12)),
          ]),
        ]),
      ],
    ]));
  }

  InvoiceSummary rowSummary(Map<String,dynamic> row)=>practiceSummary(row,currentValidation:row['validation_current']==true&&row['validation_contract_version']==2&&row['revision'] is int&&row['scenario']!='directory_unavailable');
  String rowTitle(Map row)=>row['source_kind']=='practice'?'Sample invoice':(row['source_invoice_number']??'Practice invoice').toString();
  void chooseDocument(Map<String,dynamic> row)=>setState(()=>selectedDocumentId=selectedDocumentId==row['id']?null:row['id']?.toString());
  Widget register(List<Map<String,dynamic>> rows){
    final selected=rows.where((row)=>row['id']==selectedDocumentId).firstOrNull;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
        Text('Document register',style:Theme.of(context).textTheme.titleMedium),
        Text('${rows.length} documents',style:const TextStyle(color:ErpStyle.muted,fontSize:12)),
      ]),
      const SizedBox(height:8),
      if(rows.isEmpty)Container(padding:const EdgeInsets.all(24),decoration:BoxDecoration(color:ErpStyle.canvas,borderRadius:BorderRadius.circular(12)),child:const Column(children:[
        Icon(Icons.receipt_long_outlined,size:32,color:ErpStyle.muted),SizedBox(height:8),Text('No documents match this view'),
      ]))
      else Container(decoration:BoxDecoration(border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(12),color:Colors.white),clipBehavior:Clip.antiAlias,child:LayoutBuilder(builder:(context,c){
        if(c.maxWidth<620){
          return Column(children:[
          for(final row in rows)...[
            InkWell(onTap:()=>chooseDocument(row),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Row(children:[Expanded(child:Text(rowTitle(row),style:const TextStyle(fontWeight:FontWeight.w700))),Text(amount(row['total_fils'])),const SizedBox(width:8),Icon(selectedDocumentId==row['id']?Icons.expand_less:Icons.expand_more,size:18)]),
              const SizedBox(height:8),Wrap(spacing:6,runSpacing:6,children:[badge(rowSummary(row)),Text(row['document_kind']=='credit_note'?'Credit note':'Invoice',style:const TextStyle(color:ErpStyle.muted))]),
            ]))),
            if(selectedDocumentId==row['id'])document(row),
            const Divider(),
          ],
        ]);
        }
        return Column(children:[
          Container(color:ErpStyle.canvas,padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),child:const Row(children:[
            Expanded(flex:3,child:Text('Document',style:TextStyle(fontWeight:FontWeight.w700,fontSize:12))),
            Expanded(flex:2,child:Text('Total (AED)',style:TextStyle(fontWeight:FontWeight.w700,fontSize:12))),
            Expanded(flex:3,child:Text('Status',style:TextStyle(fontWeight:FontWeight.w700,fontSize:12))),
            SizedBox(width:76,child:Text('Details',style:TextStyle(fontWeight:FontWeight.w700,fontSize:12))),
          ])),
          for(final row in rows)...[
            InkWell(onTap:()=>chooseDocument(row),child:Container(color:selectedDocumentId==row['id']?ErpStyle.cool:null,padding:const EdgeInsets.symmetric(horizontal:16,vertical:12),child:Row(children:[
              Expanded(flex:3,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(rowTitle(row),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700)),
                Text(row['document_kind']=='credit_note'?'Credit note':'Tax invoice',style:const TextStyle(fontSize:12,color:ErpStyle.muted)),
              ])),
              Expanded(flex:2,child:Text(amount(row['total_fils']))),
              Expanded(flex:3,child:Align(alignment:Alignment.centerLeft,child:badge(rowSummary(row)))),
              SizedBox(width:76,child:TextButton(onPressed:()=>chooseDocument(row),child:Text(selectedDocumentId==row['id']?'Close':'View'))),
            ]))),
            if(selectedDocumentId==row['id'])Padding(padding:const EdgeInsets.all(10),child:document(row)),
            const Divider(),
          ],
        ]);
      })),
      if(selected!=null)const SizedBox(height:4),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.registerOnly;
    final base = documents;
    final shown = base?.where((row)=>matchesDashboard(row,dashboardFilter)&&
      '${row['source_invoice_number']??''} ${row['invoice_number']??''} ${row['source_kind']=='practice'?'sample invoice':''}'.toLowerCase().contains(documentQuery.trim().toLowerCase())).toList();
    return Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
        Text(history?'E-invoice dashboard':'Create a test invoice',style:Theme.of(context).textTheme.titleLarge),
        if(history&&ready&&widget.onCreate!=null)FilledButton.icon(onPressed:busy?null:widget.onCreate,icon:const Icon(Icons.add),label:const Text('New test invoice')),
        IconButton(tooltip:'Refresh list',onPressed:busy?null:()=>refresh(),icon:const Icon(Icons.refresh)),
      ]),
      if(base==null&&busy)const WorkspaceLoadingPanel(title:'Loading e-invoices'),
      if(base!=null&&history)dashboard(base),
      if(documents!=null && !ready)...[
        const Text('Connect your test business to start practising.'),
        const SizedBox(height:10),
        Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:busy?null:widget.openConnection,icon:const Icon(Icons.link),label:const Text('Set up connection'))),
      ] else if(!history && ready)...[
        const Text('Choose an invoice, check the details and send a test copy.'),
        const SizedBox(height:14),
        Wrap(spacing:10,runSpacing:10,children:[
          FilledButton.icon(onPressed:busy?null:preparePractice,icon:const Icon(Icons.science_outlined),label:const Text('Try a sample invoice')),
          OutlinedButton.icon(onPressed:busy?null:(){if(invoices==null){refresh(loadInvoices:true);}else{setState((){invoices=null;search.clear();});}},icon:const Icon(Icons.receipt_long_outlined),label:Text(invoices==null?'Use my invoice':'Close invoice list')),
        ]),
        ExpansionTile(tilePadding:EdgeInsets.zero,title:Text('Practice type · ${scenarioLabel(scenario)}'),children:[
          for(final option in ['delivery','reporting_only','directory_unavailable'])
            ListTile(title:Text(scenarioLabel(option)),trailing:option==scenario?const Icon(Icons.check):null,
              onTap:busy?null:()=>setState(()=>scenario=option)),
        ]),
      ],
      if(busy)const LinearProgressIndicator(),
      if(message!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(message!,style:const TextStyle(fontWeight:FontWeight.w600))),
      if(!history&&ready&&invoices!=null)...[
        TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Find invoice number')),
        const SizedBox(height:8),
        if(invoices!.isEmpty)const Text('No issued invoices yet. You can use a sample instead.'),
        for(final row in invoices!.where((r)=>'${r['invoice_number']}'.toLowerCase().contains(search.text.trim().toLowerCase())).take(100))
          Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('${row['invoice_number']} · ${amount(row['total_fils'])}',style:const TextStyle(fontWeight:FontWeight.w700)),
            if(blocked(row)!=null)Text(blocked(row)!)
            else TextButton.icon(onPressed:busy?null:()=>prepare(row),icon:const Icon(Icons.copy),label:const Text('Make practice copy')),
          ])),
      ],
      if(shown!=null)...[
        if(truncated)const Text('Only the latest 100 practice documents are included.'),
        register(shown),
      ],
    ])));
  }
}
