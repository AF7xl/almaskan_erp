import 'incident_monitor.dart';
import 'operation_recovery.dart';
import 'record_actions.dart';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'customer_journey.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'payment_pdf.dart';
import 'outstanding_statement.dart';
import 'correction_editor.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';

typedef PaymentRow=Map<String,dynamic>;
int _f(Object? v)=>(v as num?)?.toInt()??0;
String _m(Object? v)=>quoteMoney(_f(v));
String _date(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
DateTime _today()=>DateTime.now().toUtc().add(const Duration(hours:4));
String _id(){
  final r=Random.secure(),b=List<int>.generate(16,(_)=>0);
  for(var i=0;i<16;i++){b[i]=r.nextInt(256);}
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
Future<List<PaymentRow>> _rows(String table,int companyId) async{
  final list=<PaymentRow>[];
  final client=Supabase.instance.client;
  for(var offset=0;;offset+=200){
    final page=await client.from(table).select().eq('company_id',companyId).order('id').range(offset,offset+199);
    list.addAll(page);if(page.length<200)break;
  }
  return list;
}
List<PaymentRow> statementRunningBalances(PaymentRow statement){
  var running=_f(statement['opening_fils']);
  return [for(final e in statement['entries'] as List)
    {...Map<String,dynamic>.from(e as Map),'running_fils':(running+=_f(e['debit_fils'])-_f(e['credit_fils']))},
  ];
}
/// Removed documents stay in financial totals and statements, but have
/// their own register filter. Hiding a document never cancels its balance.
bool paymentInvoiceVisible(PaymentRow row,String filter){
  if(filter=='removed')return row['_removed']==true;
  if(row['_removed']==true)return false;
  final credit=_f(row['credited_fils']),outstanding=_f(row['outstanding_fils']);
  final fully=credit>0&&_f(row['effective_total_fils'])==0;
  return filter=='all'||(filter=='credited'&&credit>0)||(filter=='outstanding'&&outstanding>0)||(filter=='paid'&&outstanding==0&&!fully);
}
const paymentMethods={'cash':'Cash','bank_transfer':'Bank transfer','cheque':'Cheque','other':'Other'};

class PaymentsWorkspace extends StatefulWidget{
  const PaymentsWorkspace({super.key,required this.companyId,this.projectId,this.customerId,this.statementOnly=false});
  final int companyId;
  final String? projectId,customerId;
  final bool statementOnly;
  @override
  State<PaymentsWorkspace> createState()=>_PaymentsWorkspaceState();
}
class _PaymentsWorkspaceState extends State<PaymentsWorkspace>{
  final client=Supabase.instance.client;
  List<PaymentRow> customers=[],projects=[],invoices=[],receipts=[],allocations=[],batches=[],corrections=[];
  bool loading=true,busy=false,failed=false;
  String? message,filter;
  String tab='Invoices',invoiceFilter='all',receiptFilter='all';
  final search=TextEditingController();
  bool ready=false;
  @override
  void dispose(){search.dispose();super.dispose();}
  @override
  void initState(){super.initState();filter=widget.customerId;if(widget.statementOnly)tab='Statements';load();}
  Future<void> load() async{
    if(!mounted)return;
    setState((){loading=true;ready=false;});
    try{
      final company=widget.companyId,user=client.auth.currentUser?.id;
      final data=await recoverRead(()=>Future.wait([for(final t in ['erp_customers','erp_projects','erp_invoice_balances','erp_receipt_balances','erp_receipt_batches','erp_receipt_corrections'])_rows(t,company)]),operation:ErpOperation.paymentLoad,stillActive:()=>mounted&&widget.companyId==company&&client.auth.currentUser?.id==user);
      final removed=await loadRemovedRecords(widget.companyId,'erp_invoices');
      final alloc=<PaymentRow>[];
      for(final b in data[4]){
        for(final line in b['lines'] as List){
          alloc.add({...Map<String,dynamic>.from(line as Map),'receipt_id':b['receipt_id'],'batch_id':b['id'],'event_kind':'allocation'});
        }
      }
      for(final c in data[5]){
        for(final line in c['lines'] as List){
          alloc.add({...Map<String,dynamic>.from(line as Map),'receipt_id':c['receipt_id'],'batch_id':c['id'],'event_kind':c['kind'],'effective_date':c['correction_date']});
        }
      }
      if(!mounted)return;
      setState((){
        customers=data[0];projects=data[1];invoices=[for(final row in data[2]){...row,'_removed':removed.contains(row['id'])}];receipts=data[3];batches=data[4];corrections=data[5];allocations=alloc;
        invoices.sort((a,b)=>b['issued_at'].toString().compareTo(a['issued_at'].toString()));
        receipts.sort((a,b)=>b['received_date'].toString().compareTo(a['received_date'].toString()));
        loading=false;ready=true;
      });
    }catch(failure, stack){
      reportFailure(ErpOperation.paymentLoad, failure, stack);
      if(mounted)setState((){loading=false;failed=true;message='Could not load finance records.';});}
  }
  String name(String? id){
    for(final c in customers){if(c['id']==id)return c['name'] as String;}
    return 'Customer';
  }
  String projectName(Object? id){
    for(final p in projects){if(p['id']==id)return p['name'] as String;}
    return 'Project';
  }
  List<PaymentRow> get shownInvoices=>invoices.where((r)=>(filter==null||r['customer_id']==filter)&&(widget.projectId==null||r['project_id']==widget.projectId)).toList();
  List<PaymentRow> get shownReceipts=>receipts.where((r)=>(filter==null||r['customer_id']==filter)&&(widget.projectId==null||allocations.any((a)=>a['receipt_id']==r['id']&&a['project_id']==widget.projectId)||(_f(r['credit_fils'])>0))).toList();
  Future<void> edit({PaymentRow? receipt}) async{
    if(busy||customers.isEmpty)return;
    setState(()=>busy=true);
    try{
      final ok=await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog:true,builder:(_)=>ReceiptEditor(
        companyId:widget.companyId,customers:customers,invoices:invoices,projectId:widget.projectId,
        customerId:receipt?['customer_id'] as String? ?? filter,receipt:receipt,projects:projects,
      )));
      if(ok==true&&mounted){setState((){failed=false;message=receipt==null?'Receipt recorded.':'Credit allocated.';});await load();if(mounted)actionFeedback(context,receipt==null?'Receipt recorded successfully.':'Credit allocated successfully.');}
    }catch(_){if(mounted)setState((){failed=true;message='Could not open receipt editor.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> voucher(PaymentRow receipt) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final initial=allocations.where((a)=>a['receipt_id']==receipt['id']&&a['batch_id']==receipt['id']&&a['event_kind']=='allocation').toList();
      await saveReceiptVoucher(context,receipt,initial);
    }catch(failure, stack){
      reportFailure(ErpOperation.reportExport, failure, stack);
      if(mounted)setState((){failed=true;message='Could not export voucher.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> correctReceipt(PaymentRow r,String kind) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await openCorrectionEditor(context,companyId:widget.companyId,kind:kind,original:r,allocations:activeReceiptAllocations(allocations,r['id'] as String));
      if(saved&&mounted){await load();if(mounted){setState((){failed=false;message='Correction recorded.';});actionFeedback(context,'Payment correction recorded successfully.');}}
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> correctionPdf(PaymentRow receipt,PaymentRow correction) async{
    if(busy)return;
    setState(()=>busy=true);
    try{await saveReceiptCorrectionPdf(context,receipt,correction);}
    catch(_){if(mounted)setState((){failed=true;message='Correction PDF export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget summary(String label,int value)=>Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:Colors.white,border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(ErpStyle.radius)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(label,style:Theme.of(context).textTheme.bodySmall),const SizedBox(height:8),Text('AED ${_m(value)}',style:Theme.of(context).textTheme.headlineSmall?.copyWith(color:ErpStyle.brand)),
  ]));
  String invoiceStatus(PaymentRow r)=>r['_removed']==true?(_f(r['outstanding_fils'])>0?'Removed / unpaid':'Removed'):_f(r['credited_fils'])>0?(_f(r['effective_total_fils'])==0?'Fully credited':_f(r['outstanding_fils'])>0?'Partial credit / outstanding':'Partial credit / paid'):_f(r['outstanding_fils'])==0?'Paid':'Outstanding';
  Widget status(String label)=>Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),decoration:BoxDecoration(color:const Color(0xFFE5F1DF),borderRadius:BorderRadius.circular(8)),child:Text(label,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700,color:ErpStyle.brand)));
  Widget invoiceCard(PaymentRow r)=>Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:Text('${r['invoice_number']} · ${r['subject']}',style:Theme.of(context).textTheme.titleMedium)),const SizedBox(width:8),status(invoiceStatus(r))]),
    const SizedBox(height:8),Text('${name(r['customer_id'] as String)} · ${projectName(r['project_id'])}',style:Theme.of(context).textTheme.bodySmall),
    const SizedBox(height:14),Wrap(spacing:24,runSpacing:12,children:[amountInfo('Invoiced',r['effective_total_fils']),amountInfo('Allocated',r['paid_fils']),amountInfo('Outstanding',r['outstanding_fils'])]),
  ])));
  Widget amountInfo(String label,Object? value)=>Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:Theme.of(context).textTheme.bodySmall),const SizedBox(height:5),Text('AED ${_m(value)}',style:const TextStyle(fontWeight:FontWeight.w700))]);
  Widget receiptCard(PaymentRow r)=>Card(child:ExpansionTile(
    title:Text('${r['receipt_number']} · AED ${_m(r['amount_fils'])}',style:Theme.of(context).textTheme.titleMedium),
    subtitle:Text('${name(r['customer_id'] as String)} · ${r['received_date']} · ${paymentMethods[r['method']]??r['method']}'),
    childrenPadding:const EdgeInsets.all(20),
    trailing:status(r['is_void']==true?'Reversed':_f(r['credit_fils'])>0?'Credit available':'Allocated'),
    children:[
      Wrap(spacing:24,runSpacing:12,children:[amountInfo('Allocated',r['allocated_fils']),amountInfo('Available credit',r['credit_fils'])]),
      const SizedBox(height:16),
      if(r['is_void']==true)const Text('Reversed — original receipt retained.'),
      for(final a in allocations.where((a)=>a['receipt_id']==r['id']))
        ListTile(contentPadding:EdgeInsets.zero,title:Text('${a['invoice_number']} · ${projectName(a['project_id'])}'),subtitle:Text('${a['effective_date']} · ${a['event_kind']}'),trailing:Text('AED ${_m(a['amount_fils'])}')),
      for(final c in corrections.where((c)=>c['receipt_id']==r['id']))ListTile(contentPadding:EdgeInsets.zero,title:Text('${c['correction_number']} · ${c['kind']}'),subtitle:Text(c['reason'].toString()),trailing:IconButton(tooltip:'Correction PDF',onPressed:busy?null:()=>correctionPdf(r,c),icon:const Icon(Icons.picture_as_pdf_outlined))),
      const SizedBox(height:12),
      Wrap(spacing:10,runSpacing:10,children:[
        OutlinedButton.icon(onPressed:busy?null:()=>voucher(r),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Receipt voucher')),
        if(r['is_void']!=true)...[
          if(_f(r['credit_fils'])>0)FilledButton(onPressed:busy?null:()=>edit(receipt:r),child:const Text('Allocate credit')),
          if(_f(r['allocated_fils'])>0)OutlinedButton(onPressed:busy?null:()=>correctReceipt(r,'unallocate'),child:const Text('Release allocation')),
          OutlinedButton(onPressed:busy?null:()=>correctReceipt(r,'void'),child:const Text('Reverse receipt')),
        ],
      ]),
    ],
  ));
  Widget invoiceRegister(List<PaymentRow> rows)=>LayoutBuilder(builder:(context,c){
    if(c.maxWidth<750){return Column(children:[for(final r in rows)invoiceCard(r)]);}
    return Card(clipBehavior:Clip.antiAlias,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:ConstrainedBox(constraints:BoxConstraints(minWidth:c.maxWidth),child:DataTable(
      columns:const [DataColumn(label:Text('Invoice')),DataColumn(label:Text('Customer / project')),DataColumn(label:Text('Invoiced'),numeric:true),DataColumn(label:Text('Allocated'),numeric:true),DataColumn(label:Text('Outstanding'),numeric:true),DataColumn(label:Text('Status'))],
      rows:[for(final r in rows)DataRow(cells:[
        DataCell(SizedBox(width:200,child:Text('${r['invoice_number']} · ${r['subject']}',maxLines:2,overflow:TextOverflow.ellipsis))),
        DataCell(SizedBox(width:200,child:Text('${name(r['customer_id'] as String)}\n${projectName(r['project_id'])}',maxLines:2,overflow:TextOverflow.ellipsis))),
        DataCell(Text('AED ${_m(r['effective_total_fils'])}')),DataCell(Text('AED ${_m(r['paid_fils'])}')),DataCell(Text('AED ${_m(r['outstanding_fils'])}')),DataCell(status(invoiceStatus(r))),
      ])],
    ))));
  });
  @override
  Widget build(BuildContext context){
    if(loading)return const WorkspaceLoadingPanel(title:'Loading payments and receivables');
    if(!ready)return EditorPanel(title:'Finance unavailable',child:Column(children:[Text(message??'Could not load finance records.'),OutlinedButton(onPressed:load,child:const Text('Retry'))]));
    final inv=shownInvoices,rec=shownReceipts;
    final removedOutstanding=inv.where((r)=>r['_removed']==true).fold<int>(0,(s,r)=>s+_f(r['outstanding_fils']));
    final query=search.text.trim().toLowerCase();
    final visibleInvoices=inv.where((r)=>paymentInvoiceVisible(r,invoiceFilter)&&'${r['invoice_number']} ${r['subject']} ${name(r['customer_id'] as String)} ${projectName(r['project_id'])}'.toLowerCase().contains(query)).toList();
    final visibleReceipts=rec.where((r)=>(receiptFilter=='all'||(receiptFilter=='credit'&&_f(r['credit_fils'])>0&&r['is_void']!=true)||(receiptFilter=='reversed'&&r['is_void']==true))&&'${r['receipt_number']} ${name(r['customer_id'] as String)} ${r['reference']??''}'.toLowerCase().contains(query)).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(message!=null)Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800)),
      if(!widget.statementOnly)...[
        EditorPanel(title:'Payments & balances',description:'Current balances across the selected customer or project. All amounts include applicable credits and reversals.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:12,children:[
            if(widget.customerId==null)SizedBox(width:260,child:DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,
              value:filter??'',isExpanded:true,decoration:const InputDecoration(labelText:'Customer'),
              items:[const DropdownMenuItem(value:'',child:Text('All customers')),for(final c in customers)DropdownMenuItem(value:c['id'] as String,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))],
              onChanged:busy?null:(v)=>setState(()=>filter=v==''?null:v),
            )),
            Wrap(spacing:8,runSpacing:8,children:[
              OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Refresh')),
              FilledButton.icon(onPressed:busy||customers.isEmpty?null:()=>edit(),icon:const Icon(Icons.add),label:const Text('New receipt')),
            ]),
          ]),
          const SizedBox(height:20),
          LayoutBuilder(builder:(context,c){
            final figures=[('Total invoiced',inv.fold<int>(0,(s,r)=>s+_f(r['effective_total_fils']))),('Allocated payments',inv.fold<int>(0,(s,r)=>s+_f(r['paid_fils']))),('Outstanding invoices',inv.fold<int>(0,(s,r)=>s+_f(r['outstanding_fils']))),if(widget.projectId==null)('Unallocated customer credit',rec.fold<int>(0,(s,r)=>s+_f(r['credit_fils'])))];
            final columns=c.maxWidth>=1000?figures.length:c.maxWidth>=480?2:1;
            return Wrap(spacing:12,runSpacing:12,children:[for(final v in figures)SizedBox(width:(c.maxWidth-12*(columns-1))/columns,child:summary(v.$1,v.$2))]);
          }),
        ])),
        const SizedBox(height:18),
        Wrap(spacing:10,runSpacing:8,children:[for(final t in ['Invoices','Receipts','Statements'])ChoiceChip(showCheckmark:false,label:Text(t),selected:tab==t,onSelected:busy?null:(_)=>setState((){tab=t;search.clear();}))]),
        const SizedBox(height:16),
        if(tab!='Statements')...[
          TextField(controller:search,decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:tab=='Invoices'?'Search invoice, customer or project':'Search receipt, customer or reference'),onChanged:(_)=>setState((){})),
          const SizedBox(height:12),
          Wrap(spacing:8,runSpacing:8,children:[
            for(final e in (tab=='Invoices'?const {'all':'All invoices','outstanding':'Outstanding','paid':'Paid','credited':'Credited','removed':'Removed records'}:const {'all':'All receipts','credit':'Credit available','reversed':'Reversed'}).entries)
              ChoiceChip(label:Text(e.value),selected:(tab=='Invoices'?invoiceFilter:receiptFilter)==e.key,onSelected:(_)=>setState((){if(tab=='Invoices'){invoiceFilter=e.key;}else{receiptFilter=e.key;}})),
          ]),const SizedBox(height:12),
        ],
      ],
      if(busy)const LinearProgressIndicator(),
      if(tab=='Invoices')...[
        if(removedOutstanding>0)Padding(padding:const EdgeInsets.only(bottom:12),child:Text('Removed invoices still have AED ${_m(removedOutstanding)} outstanding. These balances remain in financial totals until cancelled or paid. View Removed records to review them.',style:const TextStyle(color:Color(0xFF996000)))),
        if(visibleInvoices.isEmpty)const EditorPanel(title:'No matching invoices',child:Text('Issued invoices appear here.'))
        else invoiceRegister(visibleInvoices),
      ]else if(tab=='Receipts')...[
        if(widget.projectId!=null)const Padding(padding:EdgeInsets.only(bottom:12),child:Text('Receipts may cover multiple projects. The full receipt and its allocations are shown; project totals include only this project.')),
        if(visibleReceipts.isEmpty)const EditorPanel(title:'No matching receipts',child:Text('Record a receipt to get started.')),
        for(final r in visibleReceipts)receiptCard(r),
      ]else StatementPanel(key:ValueKey('${filter??"all"}-${widget.projectId??"all"}'),companyId:widget.companyId,customers:customers,projects:projects,customerId:filter,projectId:widget.projectId),
    ]);
  }
}

typedef ReceiptSaver=Future<void> Function(String table,PaymentRow payload);
class ReceiptEditor extends StatefulWidget{
  const ReceiptEditor({super.key,required this.companyId,required this.customers,required this.invoices,this.customerId,this.projectId,this.receipt,this.projects=const [],this.saver});
  final int companyId;
  final List<PaymentRow> customers,invoices,projects;
  final String? customerId,projectId;
  final PaymentRow? receipt;
  final ReceiptSaver? saver;
  @override
  State<ReceiptEditor> createState()=>_ReceiptEditorState();
}
class _ReceiptEditorState extends State<ReceiptEditor>{
  final id=_id();
  final amount=TextEditingController(),reference=TextEditingController(),notes=TextEditingController();
  final allocations=<String,TextEditingController>{};
  late String? customer=widget.customerId;
  String method='cash',receivedDate=_date(_today());
  bool busy=false,closing=false,confirming=false;
  String? error;
  late final String initial;
  String get signature=>jsonEncode([customer,amount.text,reference.text,notes.text,method,receivedDate,for(final e in allocations.entries)if(e.value.text.trim().isNotEmpty&&e.value.text.trim()!='0') [e.key,e.value.text]]);
  bool get dirty=>signature!=initial;
  @override
  void initState(){super.initState();initial=signature;}
  bool get creditMode=>widget.receipt!=null;
  int? get available=>creditMode?_f(widget.receipt!['credit_fils']):decimalScaled(amount.text,2);
  List<PaymentRow> get candidates=>widget.invoices.where((i)=>i['customer_id']==customer&&_f(i['outstanding_fils'])>0).toList()..sort((a,b){
    final ap=a['project_id']==widget.projectId?0:1,bp=b['project_id']==widget.projectId?0:1;
    return ap!=bp?ap.compareTo(bp):a['invoice_number'].toString().compareTo(b['invoice_number'].toString());
  });
  TextEditingController controller(String id)=>allocations.putIfAbsent(id,()=>TextEditingController(text:'0'));
  int? get allocated{
    var total=0;
    for(final row in candidates){
      final c=allocations[row['id']];
      final value=decimalScaled(c?.text.trim().isEmpty==true?'0':c?.text??'0',2);
      if(value==null||value>_f(row['outstanding_fils']))return null;
      total+=value;
    }
    return total;
  }
  @override
  void dispose(){amount.dispose();reference.dispose();notes.dispose();for(final c in allocations.values){c.dispose();}super.dispose();}
  Future<void> save() async{
    if(busy||closing||confirming)return;
    final a=available,b=allocated;
    if(customer==null||a==null||a<=0||a>1000000000000||b==null||b>a||(creditMode&&b==0)||(!creditMode&&method!='cash'&&method!='other'&&reference.text.trim().isEmpty)){
      setState(()=>error='Enter valid payment details and allocations within the receipt credit and invoice balances.');return;
    }
    final inputs=<PaymentRow>[];
    for(final i in candidates){
      final text=allocations[i['id']]?.text.trim()??'0';
      final n=decimalScaled(text.isEmpty?'0':text,2)??0;
      if(n>0)inputs.add({'invoice_id':i['id'],'amount_fils':n});
    }
    setState(()=>confirming=true);
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(creditMode?'Confirm allocation':'Confirm receipt'),
      content:Text('Amount: AED ${_m(a)}\nAllocated: AED ${_m(b)}\nRemaining credit: AED ${_m(a-b)}\n\nThis is a permanent financial record.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm'))],
    ));
    if(!mounted)return;
    setState(()=>confirming=false);
    if(ok!=true)return;
    setState((){busy=true;error=null;});
    try{
      final table=creditMode?'erp_receipt_batches':'erp_receipts';
      final payload=creditMode?<String,dynamic>{
        'id':id,'company_id':widget.companyId,'receipt_id':widget.receipt!['id'],'inputs':inputs,
      }:<String,dynamic>{
        'id':id,'company_id':widget.companyId,'customer_id':customer,'received_date':receivedDate,'amount_fils':a,
        'method':method,'reference':reference.text.trim(),'notes':notes.text.trim(),'initial_inputs':inputs,
      };
      if(widget.saver!=null){
        await widget.saver!(table,payload);
      }else{
        final client=Supabase.instance.client;
        final exists=await client.from(table).select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
        if(exists==null){await client.from(table).insert(payload).select('id').single();}
      }
      if(mounted)Navigator.pop(context,true);
    }on PostgrestException catch(e, stack){
      reportFailure(ErpOperation.paymentSave, e, stack);
      if(mounted)setState(()=>error=e.message);}
    catch(failure, stack){
      reportFailure(ErpOperation.paymentSave, failure, stack);
      if(mounted)setState(()=>error='We couldn’t confirm your payment was saved. Try again, or close and refresh to check it.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(TextEditingController c,String label,{bool numeric=false,int maxLines=1,Key? key})=>TextField(key:key,controller:c,enabled:!busy,maxLines:maxLines,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label),onChanged:(_)=>setState((){}));
  Future<void> cancel() async{
    if(busy||closing||confirming)return;
    if(!dirty){Navigator.pop(context,false);return;}
    setState(()=>closing=true);
    final discard=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:const Text('Discard unsaved changes?'),content:const Text('No payment or allocation has been confirmed by this action.'),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))]));
    if(!mounted)return;
    setState(()=>closing=false);
    if(discard==true)Navigator.pop(context,false);
  }
  String projectName(Object? id)=>widget.projects.where((p)=>p['id']==id).firstOrNull?['name']?.toString()??'Project';
  String decimal(int fils)=>'${fils~/100}.${(fils%100).toString().padLeft(2,'0')}';
  void fill(PaymentRow row){
    final a=available,b=allocated;
    if(a==null||b==null||a<b)return;
    final c=controller(row['id'] as String);
    final existing=decimalScaled(c.text,2)??0;
    final n=min(_f(row['outstanding_fils']),a-b+existing);
    setState(()=>c.text=decimal(n));
  }
  Widget details()=>EditorPanel(title:creditMode?'Existing receipt':'Payment details',description:creditMode?'Allocate available credit from the original receipt.':'Enter the actual payment received from the customer.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:customer,isExpanded:true,decoration:const InputDecoration(labelText:'Customer'),items:[for(final c in widget.customers)DropdownMenuItem(value:c['id'] as String,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))],onChanged:busy||creditMode||widget.customerId!=null?null:(v)=>setState(()=>customer=v)),
    if(!creditMode)...[
      const SizedBox(height:18),field(amount,'Amount received AED',numeric:true,key:const ValueKey('receipt-amount')),
      const SizedBox(height:16),
      Wrap(spacing:12,runSpacing:12,crossAxisAlignment:WrapCrossAlignment.center,children:[
        SizedBox(width:260,child:DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:method,isExpanded:true,decoration:const InputDecoration(labelText:'Payment method'),items:paymentMethods.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:busy?null:(v)=>setState(()=>method=v!))),
        OutlinedButton.icon(onPressed:busy?null:()async{
          final d=await showDatePicker(context:context,initialDate:DateTime.parse(receivedDate),firstDate:DateTime(2000),lastDate:_today());
          if(d!=null&&mounted)setState(()=>receivedDate=_date(d));
        },icon:const Icon(Icons.calendar_today),label:Text('Received: $receivedDate')),
      ]),
      const SizedBox(height:16),field(reference,'Payment reference'),const SizedBox(height:16),field(notes,'Notes',maxLines:3),
    ]else...[
      const SizedBox(height:16),Text('Receipt ${widget.receipt!['receipt_number']??''}'),Text('Available credit: AED ${_m(available)}',style:Theme.of(context).textTheme.titleLarge),
    ],
  ]));
  Widget allocationPanel()=>EditorPanel(title:'Allocate to invoices',description:creditMode?'Select how much existing credit to allocate.':'Allocate now or leave some or all of the payment as customer credit.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(customer==null)const Text('Select a customer first.')
    else if(candidates.isEmpty)const Text('No outstanding issued invoices.'),
    for(final i in candidates)Padding(padding:const EdgeInsets.only(bottom:16),child:LayoutBuilder(builder:(context,c){
      final detail=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('${i['invoice_number']} · ${i['subject']}${i['_removed']==true?' (Removed — unpaid)':''}',style:const TextStyle(fontWeight:FontWeight.w700)),
        const SizedBox(height:5),Text(projectName(i['project_id']),style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:5),Text('Outstanding AED ${_m(i['outstanding_fils'])}'),
      ]);
      final entry=field(controller(i['id'] as String),'Allocate AED',numeric:true,key:ValueKey('allocation-${i['id']}'));
      final action=OutlinedButton(onPressed:busy?null:()=>fill(i),child:const Text('Fill available'));
      return Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(10)),child:c.maxWidth>=610?Row(children:[Expanded(child:detail),const SizedBox(width:16),SizedBox(width:160,child:entry),const SizedBox(width:10),action]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[detail,const SizedBox(height:12),entry,const SizedBox(height:10),Align(alignment:Alignment.centerRight,child:action)]));
    })),
  ]));
  Widget summary(){
    final a=available,b=allocated;
    final valid=a!=null&&a>0&&b!=null&&b<=a;
    return EditorPanel(title:'Payment summary',description:'Review amounts before confirming.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(final v in [('Available amount',a),('Allocated amount',b)])Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(v.$1,style:Theme.of(context).textTheme.bodySmall),Text(v.$2==null?'—':'AED ${_m(v.$2)}',style:Theme.of(context).textTheme.titleMedium)])),
      const SizedBox(height:12),const Divider(),const SizedBox(height:12),
      Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFFE8F2E8),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('REMAINING CUSTOMER CREDIT',style:TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:ErpStyle.brand)),
        const SizedBox(height:8),Text(valid?'AED ${_m(a-b)}':'—',key:const ValueKey('receipt-remaining'),style:const TextStyle(fontSize:24,fontWeight:FontWeight.w900,color:ErpStyle.brand)),
      ])),
      if(!valid)const Padding(padding:EdgeInsets.only(top:10),child:Text('Check the amount and allocations.',style:TextStyle(color:Colors.red))),
      const SizedBox(height:16),const Text('Posted receipts and allocations are permanent. Corrections are recorded separately.',style:TextStyle(fontSize:12,color:ErpStyle.muted)),
    ]));
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:false,onPopInvokedWithResult:(didPop,result){if(!didPop)cancel();},child:DocumentEditorShell(
    title:creditMode?'Allocate existing credit':'New receipt voucher',subtitle:'Payments & finance',busy:busy,dirty:dirty,error:error,onCancel:cancel,onSave:save,
    saveLabel:creditMode?'Allocate credit':'Record receipt',idleLabel:'Not posted',backLabel:'Back to finance',
    main:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[details(),const SizedBox(height:20),allocationPanel()]),summary:summary(),
  ));
}

class StatementPanel extends StatefulWidget{
  const StatementPanel({super.key,required this.companyId,required this.customers,required this.projects,this.customerId,this.projectId});
  final int companyId;
  final List<PaymentRow> customers,projects;
  final String? customerId,projectId;
  @override
  State<StatementPanel> createState()=>_StatementPanelState();
}
class _StatementPanelState extends State<StatementPanel>{
  final client=Supabase.instance.client;
  late String? customer=widget.customerId,project=widget.projectId;
  String? statementDate;
  List<StatementRow>? statement;
  bool busy=false;
  String? error;
  List<PaymentRow> get matchingProjects=>widget.projects.where((p)=>p['customer_id']==customer).toList();
  void changed(VoidCallback action)=>setState((){action();statement=null;error=null;});
  Future<void> load() async{
    if(busy)return;
    final selectedCustomer=customer,selectedProject=project;
    if(selectedCustomer==null){setState(()=>error='Choose a customer.');return;}
    setState((){busy=true;error=null;statement=null;});
    try{
      final balances=<PaymentRow>[];
      for(var offset=0;;offset+=200){
        var query=client.from('erp_invoice_balances').select('id,customer_id,project_id,invoice_number,effective_total_fils,paid_fils,outstanding_fils')
          .eq('company_id',widget.companyId).eq('customer_id',selectedCustomer).gt('outstanding_fils',0);
        if(selectedProject!=null)query=query.eq('project_id',selectedProject);
        final page=await query.order('id').range(offset,offset+199);
        balances.addAll(page);
        if(page.length<200)break;
      }
      final rows=outstandingStatementRows(balances,widget.projects,customerId:selectedCustomer,projectId:selectedProject);
      if(mounted)setState((){statement=rows;statementDate=_date(_today());});
    }catch(failure, stack){
      reportFailure(ErpOperation.reportLoad, failure, stack);
      if(mounted)setState(()=>error='Could not generate statement.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> pdf() async{
    if(busy||statement==null)return;
    setState(()=>busy=true);
    try{
      final company=await client.from('erp_company').select().eq('id',widget.companyId).single();
      final c=widget.customers.firstWhere((r)=>r['id']==customer);
      final p=project==null?null:matchingProjects.firstWhere((r)=>r['id']==project)['name'] as String;
      if(!mounted)return;
      final paths=await client.rpc('erp_current_document_assets',params:{'p_company':widget.companyId});
      if(!mounted)return;
      await saveStatementPdf(context,{...company,'document_assets':paths},c,p,statementDate!,statement!);
    }catch(failure, stack){
      reportFailure(ErpOperation.reportExport, failure, stack);
      if(mounted)setState(()=>error='PDF export failed.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget ledger(List<StatementRow> rows){
    final totals=statementTotals(rows);
    DataRow row(StatementRow r,{bool total=false})=>DataRow(cells:[
      DataCell(Text(total?'TOTAL':r['invoice_number'].toString(),style:total?const TextStyle(fontWeight:FontWeight.bold):null)),
      DataCell(SizedBox(width:220,child:Text(total?'':r['project'].toString()))),
      for(final key in ['invoice_fils','received_fils','balance_fils'])DataCell(Text(_m(r[key]),style:total?const TextStyle(fontWeight:FontWeight.bold):null)),
    ]);
    return EditorPanel(title:'Outstanding invoice statement',description:'As of $statementDate · AED',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(rows.isEmpty)const Text('No outstanding invoices.')
      else SingleChildScrollView(scrollDirection:Axis.horizontal,child:DataTable(
        columns:const [DataColumn(label:Text('Invoice no.')),DataColumn(label:Text('Project')),DataColumn(label:Text('Invoice amount'),numeric:true),DataColumn(label:Text('Received amount'),numeric:true),DataColumn(label:Text('Balance'),numeric:true)],
        rows:[for(final r in rows)row(r),row(totals,total:true)],
      )),
      const SizedBox(height:18),Align(alignment:Alignment.centerRight,child:OutlinedButton.icon(onPressed:busy?null:pdf,icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Download statement PDF'))),
    ]));
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    EditorPanel(title:'Generate statement',description:'Select a customer and optional project. Only current outstanding invoices are included.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      LayoutBuilder(builder:(context,c){
        final width=c.maxWidth>=660?(c.maxWidth-16)/2:c.maxWidth;
        return Wrap(spacing:16,runSpacing:16,children:[
          SizedBox(width:width,child:DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:customer,isExpanded:true,decoration:const InputDecoration(labelText:'Customer'),items:[for(final c in widget.customers)DropdownMenuItem(value:c['id'] as String,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))],onChanged:busy||widget.customerId!=null?null:(v)=>changed((){customer=v;project=null;}))),
          SizedBox(width:width,child:DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:project??'',isExpanded:true,decoration:const InputDecoration(labelText:'Project'),items:[const DropdownMenuItem(value:'',child:Text('All customer projects')),for(final p in matchingProjects)DropdownMenuItem(value:p['id'] as String,child:Text(p['name'] as String,overflow:TextOverflow.ellipsis))],onChanged:busy||widget.projectId!=null?null:(v)=>changed(()=>project=v==''?null:v))),
        ]);
      }),
      const SizedBox(height:16),
      Align(alignment:Alignment.centerLeft,child:FilledButton(onPressed:busy?null:load,child:const Text('Generate statement'))),
      if(busy)const LinearProgressIndicator(),
      if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    ])),
    if(statement!=null)...[const SizedBox(height:20),ledger(statement!)],
  ]);
}

