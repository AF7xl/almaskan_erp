import 'dart:async';
import 'package:flutter/material.dart';
import 'einvoice_selection.dart';
import 'einvoice_draft_register.dart';
import 'erp_theme.dart';
import 'wafeq_sandbox_connection.dart';
import 'wafeq_live_setup.dart';
import 'einvoice_submission_register.dart';
import 'einvoice_credit_workspace.dart';
import 'einvoice_incoming_workspace.dart';
import 'einvoice_readiness.dart';
import 'commercial_document_format.dart';
import 'einvoice_sandbox_documents.dart';

typedef EInvoiceReadinessLoader=Future<List<Map<String,dynamic>>> Function(int companyId);

// User-session read only. Explicit company scope and database RLS both apply.
// Deliberately does not fetch credentials, documents, expense data or send data to an ASP.
Future<List<Map<String,dynamic>>> loadEInvoiceReadiness(int companyId)=>loadEInvoiceCandidates(companyId);

class EInvoicingWorkspace extends StatefulWidget {
  const EInvoicingWorkspace({super.key,required this.companyId,this.companyName='',this.showDiagnostics=false,this.loader=loadEInvoiceReadiness,this.connectionCall=callSandboxConnection,this.incomingCall=callLiveSetup,this.onOpenCompanySettings,this.sandboxDocumentCall=callSandboxDocument});
  final int companyId;
  final String companyName;
  final bool showDiagnostics;
  final EInvoiceReadinessLoader loader;
  final SandboxConnectionCall connectionCall;
  final LiveSetupCall incomingCall;
  final VoidCallback? onOpenCompanySettings;
  final SandboxDocumentCall sandboxDocumentCall;
  @override
  State<EInvoicingWorkspace> createState()=>_EInvoicingWorkspaceState();
}

class _EInvoicingWorkspaceState extends State<EInvoicingWorkspace>{
  late Future<List<Map<String,dynamic>>> future;
  late WafeqSandboxController connection;
  final search=TextEditingController();
  bool liveMode=false;
  Timer? connectionTimer;
  int tab=10;
  int invoicePage=0;
  static const invoicePageSize=50;
  String filter='all';
  final selectedInvoices=<String>{};
  DateTimeRange? dates;
  void setup(){
    // Load invoice history only when the outgoing tab is opened.
    future=Future.value(<Map<String,dynamic>>[]);
    connection=WafeqSandboxController(companyId:widget.companyId,call:widget.connectionCall);
    connectionTimer?.cancel();
    connectionTimer=null;
  }
  @override
  void initState(){super.initState();setup();}
  @override
  void didUpdateWidget(covariant EInvoicingWorkspace oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.connectionCall!=widget.connectionCall){
      connection.dispose();liveMode=false;tab=10;invoicePage=0;search.clear();filter='all';dates=null;selectedInvoices.clear();setup();
    }else if(oldWidget.loader!=widget.loader){invoicePage=0;selectedInvoices.clear();future=liveMode&&tab==2?widget.loader(widget.companyId):Future.value(<Map<String,dynamic>>[]);}
  }
  @override
  void dispose(){connectionTimer?.cancel();search.dispose();connection.dispose();super.dispose();}
  void refresh()=>setState((){invoicePage=0;selectedInvoices.clear();future=widget.loader(widget.companyId);});
  void selectMode(bool live){
    if(live && const bool.fromEnvironment('ERP_STAGING_SIGNUP_APPROVED'))return;
    if(liveMode==live)return;
    connectionTimer?.cancel();
    setState((){
      liveMode=live;tab=live?7:10;invoicePage=0;selectedInvoices.clear();
      search.clear();filter='all';dates=null;future=Future.value(<Map<String,dynamic>>[]);
    });
  }
  void selectTab(int value){
    if(!widget.showDiagnostics && (value==0 || value==6))return;
    if(!(liveMode?const [7,2,5,8,3,4]:const [9,0,1,6,10]).contains(value))return;
    setState((){tab=value;invoicePage=0;selectedInvoices.clear();if(liveMode&&value==2)future=widget.loader(widget.companyId);});
    connectionTimer?.cancel();
    if(!liveMode&&value!=9&&value!=10){
      unawaited(connection.refresh());
      if(value==1){
        connectionTimer=Timer.periodic(const Duration(seconds:30), (_){
          if(mounted&&!liveMode&&tab==1) unawaited(connection.refresh(automatic:true));
        });
      }
    }
  }
  String invoiceId(EInvoiceReadiness row)=>EInvoiceReadiness.field(row.invoice,'id');
  void changeSelection(EInvoiceReadiness row,bool checked)=>setState((){if(checked&&eInvoiceSelectionBlock(row)==null){selectedInvoices.add(invoiceId(row));}else{selectedInvoices.remove(invoiceId(row));}});
  Widget panel(Widget child)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:child));
  Widget heading(String title,String subtitle)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(title,style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:5),
    Text(subtitle,style:const TextStyle(color:ErpStyle.muted)),
  ]);
  Widget tabButton(int index,String label,IconData icon,String key)=>ChoiceChip(
    key:ValueKey(key),avatar:Icon(icon,size:18),label:Text(label),selected:tab==index,
    onSelected:(_)=>selectTab(index),
  );
  Widget statusPill(String value,Color color)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
    decoration:BoxDecoration(color:color.withValues(alpha:.09),borderRadius:BorderRadius.circular(6)),
    child:Text(value,style:TextStyle(fontSize:12,fontWeight:FontWeight.w700,color:color)),
  );
  String pretty(Object? v){
    final s=v?.toString()??'';
    if(s.isEmpty)return '—';
    return s.split('_').map((p)=>p.isEmpty?p:p[0].toUpperCase()+p.substring(1)).join(' ');
  }
  Color tone(Object? value)=>switch(value){
    'delivered'||'delivered_confirmed'||'reported'||'validated'=>const Color(0xFF167548),
    'failed'||'rejected'=>const Color(0xFFB42318),
    'needs_review'||'attention_required'||'connection_changed'=>const Color(0xFF996000),
    'forwarded'||'sent'||'accepted'=>const Color(0xFF3455A4),
    _=>ErpStyle.muted,
  };
  String dateLabel(Object? value){
    final d=DateTime.tryParse(value?.toString()??'');
    if(d==null)return '—';
    final local=d.toUtc().add(const Duration(hours:4));
    return '${local.year}-${local.month.toString().padLeft(2,'0')}-${local.day.toString().padLeft(2,'0')}';
  }
  String calendarLabel(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  Widget metric(String title,String value,IconData icon,Color color)=>Container(
    padding:const EdgeInsets.all(16),
    decoration:BoxDecoration(color:color.withAlpha(19),border:Border.all(color:color.withAlpha(42)),borderRadius:BorderRadius.circular(ErpStyle.radius)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(width:40,height:40,decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(11)),child:Icon(icon,color:color,size:22)),const SizedBox(height:12),
      Text(value,style:Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height:4),Text(title,style:const TextStyle(color:ErpStyle.muted,fontSize:12)),
    ]),
  );
  Widget metrics(){
    final sample=connection.sample;
    final known=connection.status!=null&&connection.state=='authorized'&&!connection.busy;
    final valid=sample!=null&&const ['validated','submitting','accepted','needs_review'].contains(sample['status']);
    final accepted=sample?['status']=='accepted';
    final delivered=accepted&&sample?['provider_document_status']=='delivered';
    final review=const ['needs_review','connection_changed','submitting'].contains(sample?['status'])||const ['failed','rejected','attention_required'].contains(sample?['delivery_status'])||sample?['provider_document_status']=='failed';
    String count(bool v)=>known?(v?'1':'0'):'—';
    final cards=[
      metric('Saved test invoices',count(valid),Icons.receipt_long_outlined,ErpStyle.brand),
      metric('Validated',count(valid),Icons.fact_check_outlined,const Color(0xFF3455A4)),
      metric('Accepted',count(accepted),Icons.cloud_done_outlined,const Color(0xFF167548)),
      metric('Provider delivered',count(delivered),Icons.local_shipping_outlined,const Color(0xFF167548)),
      metric('Needs review',count(review),Icons.warning_amber_outlined,const Color(0xFF996000)),
    ];
    return LayoutBuilder(builder:(context,c){
      final cols=c.maxWidth>=1000?5:c.maxWidth>=620?3:2;
      final width=(c.maxWidth-(cols-1)*12)/cols;
      return Wrap(spacing:12,runSpacing:12,children:[for(final card in cards)SizedBox(width:width,child:card)]);
    });
  }
  Widget table(List<String> headings,List<DataRow> rows)=>_HorizontalInvoiceTable(headings:headings,rows:rows);

  void sampleDetails(){
    final sample=connection.sample;
    if(sample==null)return;
    showDialog<void>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Sandbox invoice details'),
      content:SizedBox(width:540,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('Synthetic ERP Test Buyer • AED 1,050.00',style:TextStyle(fontWeight:FontWeight.bold)),
        const SizedBox(height:12),
        SelectableText('Invoice: ${sample['invoice_number']}'),
        SelectableText('Wafeq document: ${sample['document_id']??'Not assigned'}'),
        const SizedBox(height:12),
        Text('Initial acknowledgment: ${pretty(sample['submission_status'])}'),
        Text('Latest document status: ${pretty(sample['provider_document_status'])}'),
        Text('Delivery: ${pretty(sample['delivery_status'])}'),
        Text('Tax response: ${sample['sandbox_tax_response']=='reported'?'Reported (simulated)':sample['tdd_status']=='not_reported'?'Not reported':'Unverified'}'),
        const Divider(height:24),
        const Text('Taxable amount: AED 1,000.00'),
        const Text('VAT (5%): AED 50.00'),
        const Text('Total: AED 1,050.00'),
        const SizedBox(height:12),
        const Text('Sandbox only. No real FTA reporting or financial posting.'),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
    ));
  }
  Widget sandboxTable(){
    final s=connection.sample;
    final state=s?['status'];
    final doc=s?['provider_document_status'];
    final tax=s?['sandbox_tax_response']=='reported'?'Reported (simulated)':s?['tdd_status']=='not_reported'?'Not reported':state=='accepted'?'Unverified':'—';
    final initialSubmission = s?['submission_status'];
    final docStatus = doc ?? (state == 'accepted' ? initialSubmission : state);
    return panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      heading(tab==0?'Recent sandbox activity':'Sandbox invoice register','Only the saved test invoice for the selected company.'),
      const SizedBox(height:16),
      if(connection.busy&&s==null)const LinearProgressIndicator()
      else if(connection.status==null)const Text('Connection status unavailable. Refresh to load the register.')
      else if(s==null||s['invoice_number']==null)Text(state=='connection_changed'?'This test invoice belongs to a different provider connection.':'No saved test invoice available.')
      else table(['Invoice no.','Counterparty','Saved date (UAE)','Total','Status','Delivery','Tax report','Actions'],[
        DataRow(cells:[
          DataCell(SizedBox(width:180,child:Text(s['invoice_number'].toString(),maxLines:2,overflow:TextOverflow.ellipsis)),onTap:sampleDetails),
          const DataCell(Text('Synthetic ERP Test Buyer')),
          DataCell(Text(dateLabel(s['validated_at']))),
          const DataCell(Text('1,050.00 AED')),
          DataCell(statusPill(pretty(docStatus),tone(docStatus))),
          DataCell(statusPill(pretty(s['delivery_status']),tone(s['delivery_status']))),
          DataCell(statusPill(tax,s['sandbox_tax_response']=='reported'?const Color(0xFF167548):ErpStyle.muted)),
          DataCell(TextButton(onPressed:sampleDetails,child:const Text('View details'))),
        ]),
      ]),
      if(tab==0)...[
        const SizedBox(height:12),
        Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:()=>selectTab(6),icon:const Icon(Icons.arrow_forward),label:const Text('Open provider tests'))),
      ],
    ]));
  }
  Widget overview()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Wrap(spacing:12,runSpacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
        const Icon(Icons.link,color:ErpStyle.brand,size:26),
        Text('Wafeq ASP',style:Theme.of(context).textTheme.titleLarge),
        WafeqConnectionBadge(controller:connection),
      ]),
      const SizedBox(height:10),
      const Text('Fictional sandbox authorization only.',style:TextStyle(fontWeight:FontWeight.bold)),
      if(connection.state=='authorized')...[
        Text(connection.invoicePermission?'Invoice permissions: Read + write':'Invoice permissions: Read only'),
        Text(connection.apiLabel,style:TextStyle(color:connection.apiVerified?const Color(0xFF167548):ErpStyle.muted,fontWeight:FontWeight.w700)),
      ],
      if(connection.checkedAt!=null)Text('Last connection check (UTC): ${connection.checkedAt}'),
      const SizedBox(height:12),
      Wrap(spacing:10,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:()=>selectTab(1),icon:const Icon(Icons.settings_outlined),label:const Text('Manage connection')),
        OutlinedButton.icon(onPressed:connection.busy?null:connection.refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh status')),
      ]),
      if(connection.message!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(connection.message!)),
    ])),
    const SizedBox(height:12),
    panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      heading('Provider sandbox overview','Use an optional Wafeq sandbox authorization to test fictional invoices. No live documents are included.'),
      const SizedBox(height:12),
      Wrap(spacing:10,runSpacing:8,children:[
        FilledButton.icon(onPressed:()=>selectTab(1),icon:const Icon(Icons.link),label:const Text('Set up sandbox connection')),
        OutlinedButton.icon(onPressed:()=>selectTab(9),icon:const Icon(Icons.school_outlined),label:const Text('Back to practice')),
      ]),
    ])),
    const SizedBox(height:12),
    metrics(),
    const SizedBox(height:12),
    sandboxTable(),
  ]);
  Future<void> pickDates() async{
    final now=DateTime.now();
    final picked=await showDateRangePicker(context:context,firstDate:DateTime(2000),lastDate:DateTime(now.year+10),initialDateRange:dates);
    if(mounted&&picked!=null)setState((){dates=picked;invoicePage=0;selectedInvoices.clear();});
  }
  bool match(EInvoiceReadiness r){
    final q=search.text.trim().toLowerCase();
    if(q.isNotEmpty&&!('${r.number} ${r.buyerName}'.toLowerCase().contains(q)))return false;
    if(filter=='gaps'&&r.gaps.isEmpty||filter=='basic'&&r.gaps.isNotEmpty)return false;
    final range=dates;
    if(range!=null){
      final dt=DateTime.tryParse(r.invoice['issued_at']?.toString()??'');
      if(dt==null)return false;
      final local=dt.toUtc().add(const Duration(hours:4));
      final day=DateTime(local.year,local.month,local.day);
      if(day.isBefore(range.start)||day.isAfter(range.end))return false;
    }
    return true;
  }
  void readinessDetails(EInvoiceReadiness row)=>showEInvoicePreparation(context,[row]);
  Widget readiness()=>panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    heading('Outgoing invoices','Choose an issued tax invoice to check and save as a draft.'),
    const SizedBox(height:12),
    const Align(alignment:Alignment.centerLeft,child:Chip(label:Text('Read-only preparation'))),
    const SizedBox(height:12),
    Wrap(spacing:12,runSpacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
      SizedBox(width:250,child:TextField(controller:search,onChanged:(_)=>setState((){invoicePage=0;selectedInvoices.clear();}),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Invoice no. or customer',labelText:'Search'))),
      SizedBox(width:250,child:DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,key:ValueKey(filter),value:filter,isExpanded:true,decoration:const InputDecoration(labelText:'Readiness status'),items:const [
        DropdownMenuItem(value:'all',child:Text('All statuses',maxLines:1,overflow:TextOverflow.ellipsis)),
        DropdownMenuItem(value:'gaps',child:Text('Data gaps',maxLines:1,overflow:TextOverflow.ellipsis)),
        DropdownMenuItem(value:'basic',child:Text('Basic checks passed',maxLines:1,overflow:TextOverflow.ellipsis)),
      ],onChanged:(v)=>setState((){filter=v??'all';invoicePage=0;selectedInvoices.clear();}))),
      OutlinedButton.icon(onPressed:pickDates,icon:const Icon(Icons.date_range),label:Text(dates==null?'All dates':'${calendarLabel(dates!.start)} – ${calendarLabel(dates!.end)}')),
      TextButton(onPressed:()=>setState((){search.clear();filter='all';dates=null;invoicePage=0;selectedInvoices.clear();}),child:const Text('Reset filters')),
      OutlinedButton.icon(onPressed:refresh,icon:const Icon(Icons.refresh),label:const Text('Refresh checks')),
    ]),
    const SizedBox(height:16),
    FutureBuilder<List<Map<String,dynamic>>>(future:future,builder:(context,state){
      if(state.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
      if(state.hasError)return const Text('Unable to load issued invoices. Verify company access and retry.');
      final rows=(state.data??[]).where((r)=>r['company_id']==widget.companyId&&r['status']=='issued').map(EInvoiceReadiness.new).toList();
      final visible=rows.where(match).toList();
      final pageCount=(visible.length+invoicePageSize-1)~/invoicePageSize;
      final pageIndex=pageCount==0?0:invoicePage.clamp(0,pageCount-1).toInt();
      final pageRows=visible.skip(pageIndex*invoicePageSize).take(invoicePageSize).toList();
      final chosen=pageRows.where((r)=>selectedInvoices.contains(invoiceId(r))&&eInvoiceSelectionBlock(r)==null).toList();
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('${visible.length} of ${rows.length} issued documents • All require scope review',style:const TextStyle(color:ErpStyle.muted)),
        const SizedBox(height:12),
        Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
          Text('${chosen.length} selected',style:const TextStyle(fontWeight:FontWeight.bold)),
          FilledButton.icon(onPressed:chosen.isEmpty?null:()=>showEInvoicePreparation(context,chosen),icon:const Icon(Icons.fact_check_outlined),label:const Text('Review selected invoices')),
          TextButton(onPressed:chosen.isEmpty?null:()=>setState(()=>selectedInvoices.clear()),child:const Text('Clear selection')),
        ]),
        const SizedBox(height:8),
        const Text('Select eligible tax invoices, or open any document for review.',style:TextStyle(color:ErpStyle.muted,fontSize:12)),
        const SizedBox(height:10),
        if(visible.isEmpty)Text(rows.isEmpty?'No issued invoices found for this company.':'No invoices match the filters.')
        else table(['Select','Invoice no.','Customer','Type','Issued date (UAE)','Total','Readiness','Actions'],[
          for(final row in pageRows)DataRow(cells:[
            DataCell(Checkbox(key:ValueKey('select-einvoice-${invoiceId(row)}'),value:selectedInvoices.contains(invoiceId(row))&&eInvoiceSelectionBlock(row)==null,onChanged:eInvoiceSelectionBlock(row)==null?(v)=>changeSelection(row,v==true):null)),
            DataCell(Text(row.number,key:ValueKey('erp-einvoice-number-${invoiceId(row)}')),onTap:()=>readinessDetails(row)),
            DataCell(SizedBox(width:180,child:Text(row.buyerName,maxLines:2,overflow:TextOverflow.ellipsis))),
            DataCell(Text(row.taxInvoice?'Tax invoice':'Invoice')),
            DataCell(Text(dateLabel(row.invoice['issued_at']))),
            DataCell(Text('AED ${docMoney(row.invoice['total_fils'])}')),
            DataCell(statusPill(eInvoiceSelectionBlock(row)??'Basic checks passed',eInvoiceSelectionBlock(row)==null?const Color(0xFF3455A4):const Color(0xFF996000))),
            DataCell(TextButton(onPressed:()=>readinessDetails(row),child:const Text('Review'))),
          ]),
        ]),
        if(pageCount>1)Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
          OutlinedButton(onPressed:pageIndex==0?null:()=>setState((){invoicePage=pageIndex-1;selectedInvoices.clear();}),child:const Text('Previous page')),
          Text('Page ${pageIndex+1} of $pageCount'),
          OutlinedButton(onPressed:pageIndex+1>=pageCount?null:()=>setState((){invoicePage=pageIndex+1;selectedInvoices.clear();}),child:const Text('Next page')),
        ]),
      ]);
    }),
  ]));
  Widget modeSelector()=>panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Row(children:[const Icon(Icons.fact_check_outlined,color:ErpStyle.brand),const SizedBox(width:10),Expanded(child:Text('Electronic invoicing',style:Theme.of(context).textTheme.titleLarge))]),
    const SizedBox(height:12),
    Wrap(spacing:10,runSpacing:8,children:[
      ChoiceChip(key:const ValueKey('einvoice-sandbox-mode'),selected:!liveMode,
        avatar:const Icon(Icons.science_outlined),label:const Text('Sandbox'),onSelected:(_)=>selectMode(false)),
      ChoiceChip(key:const ValueKey('einvoice-live-mode'),selected:liveMode,
        avatar:const Icon(Icons.verified_user_outlined),label:const Text('Live'),onSelected:const bool.fromEnvironment('ERP_STAGING_SIGNUP_APPROVED')?null:(_)=>selectMode(true)),
    ]),
    const SizedBox(height:10),
    if(const bool.fromEnvironment('ERP_STAGING_SIGNUP_APPROVED'))const Text('This private test environment is sandbox-only. Live sending is disabled.'),
    Text(liveMode
        ? 'Live uses your company records. You must confirm each invoice before sending.'
        : 'Practice only. Your accounts stay unchanged. Nothing goes to a real buyer or the FTA.',
        style:const TextStyle(fontWeight:FontWeight.w600)),
  ]));
  @override
  Widget build(BuildContext context)=>ListenableBuilder(listenable:connection,builder:(context,_)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    modeSelector(),
    const SizedBox(height:12),
    panel(Wrap(spacing:8,runSpacing:8,children:[
      if(!liveMode)...[
        tabButton(10,'Dashboard',Icons.dashboard_outlined,'einvoice-sandbox-submissions-tab'),
        tabButton(9,'Create test invoice',Icons.add_circle_outline,'einvoice-sandbox-outgoing-tab'),
        tabButton(1,'Connection',Icons.link,'einvoice-connection-tab'),
        if(widget.showDiagnostics)tabButton(0,'Test overview',Icons.dashboard_outlined,'einvoice-dashboard-tab'),
        if(widget.showDiagnostics)tabButton(6,'Advanced tests',Icons.science_outlined,'einvoice-diagnostics-tab'),
      ]else...[
        tabButton(7,'Live setup',Icons.verified_user_outlined,'einvoice-live-tab'),
        tabButton(2,'Outgoing Invoices',Icons.receipt_long_outlined,'einvoice-outgoing-tab'),
        tabButton(5,'Draft Register',Icons.history_outlined,'einvoice-drafts-tab'),
        tabButton(8,'Submission Status',Icons.track_changes_outlined,'einvoice-submissions-tab'),
        tabButton(3,'Incoming Invoices',Icons.inbox_outlined,'einvoice-incoming-tab'),
        tabButton(4,'Credit Notes',Icons.assignment_return_outlined,'einvoice-credit-tab'),
      ],
    ])),
    const SizedBox(height:12),
    if(!liveMode)...[
      if(tab==9||tab==10)EInvoiceSandboxDocuments(key:ValueKey('sandbox-documents-${widget.companyId}-$tab'),companyId:widget.companyId,loader:widget.loader,connection:connection,openConnection:()=>selectTab(1),call:widget.sandboxDocumentCall,registerOnly:tab==10,onCreate:()=>selectTab(9))
      else if(widget.showDiagnostics&&tab==0)overview()
      else if(tab==1)WafeqSandboxConnection(controller:connection,onContinue:()=>selectTab(9))
      else if(widget.showDiagnostics&&tab==6)...[
        heading('Provider sandbox tests','Requires separate fictional taxpayer authorization. All provider results are sandbox-only.'),
        const SizedBox(height:12),
        if(!connection.configured)panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Provider sandbox is not available yet. Complete the ASP connection before testing.'),
          const SizedBox(height:8),
          Wrap(spacing:8,children:[
            OutlinedButton(onPressed:()=>selectTab(1),child:const Text('Check sandbox setup')),
            FilledButton(onPressed:()=>selectTab(9),child:const Text('Open outgoing invoices')),
          ]),
        ])),
        metrics(),sandboxTable(),WafeqSampleValidation(controller:connection),WafeqPercentageValidation(controller:connection),
      ],
    ]else...[
      if(tab==7)WafeqLiveSetup(key:ValueKey('live-setup-${widget.companyId}'),companyId:widget.companyId,companyName:widget.companyName,call:widget.incomingCall,onOpenCompanySettings:widget.onOpenCompanySettings)
      else if(tab==2)readiness()
      else if(tab==8)EInvoiceSubmissionRegister(key:ValueKey('submission-register-${widget.companyId}'),companyId:widget.companyId)
      else if(tab==5)EInvoiceDraftRegister(key:ValueKey('draft-register-${widget.companyId}'),companyId:widget.companyId,call:widget.connectionCall)
      else if(tab==3)EInvoiceIncomingWorkspace(key:ValueKey('incoming-workspace-${widget.companyId}'),companyId:widget.companyId,call:widget.incomingCall)
      else if(tab==4)EInvoiceCreditWorkspace(key:ValueKey('credit-workspace-${widget.companyId}'),companyId:widget.companyId),
    ],
  ]));
}

class _HorizontalInvoiceTable extends StatefulWidget{
  const _HorizontalInvoiceTable({required this.headings,required this.rows});
  final List<String> headings;
  final List<DataRow> rows;
  @override
  State<_HorizontalInvoiceTable> createState()=>_HorizontalInvoiceTableState();
}
class _HorizontalInvoiceTableState extends State<_HorizontalInvoiceTable>{
  final scroll=ScrollController();
  @override
  void dispose(){scroll.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,c)=>Scrollbar(
    controller:scroll,thumbVisibility:true,
    child:SingleChildScrollView(
      controller:scroll,scrollDirection:Axis.horizontal,
      padding:const EdgeInsets.only(bottom:10),
      child:ConstrainedBox(constraints:BoxConstraints(minWidth:c.maxWidth),child:DataTable(
        headingRowColor:const WidgetStatePropertyAll(ErpStyle.canvas),headingTextStyle:const TextStyle(color:ErpStyle.muted,fontWeight:FontWeight.w700,fontSize:12),
        dataRowMinHeight:64,dataRowMaxHeight:80,columnSpacing:24,horizontalMargin:16,
        columns:[for(final title in widget.headings)DataColumn(label:Text(title))],rows:widget.rows,
      )),
    ),
  ));
}

