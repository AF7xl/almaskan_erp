import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'payment_pdf.dart';
import 'correction_editor.dart';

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
  String tab='Invoices';
  @override
  void initState(){super.initState();filter=widget.customerId;if(widget.statementOnly)tab='Statements';load();}
  Future<void> load() async{
    if(!mounted)return;
    setState(()=>loading=true);
    try{
      final data=await Future.wait([for(final t in ['erp_customers','erp_projects','erp_invoice_balances','erp_receipt_balances','erp_receipt_batches','erp_receipt_corrections'])_rows(t,widget.companyId)]);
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
        customers=data[0];projects=data[1];invoices=data[2];receipts=data[3];batches=data[4];corrections=data[5];allocations=alloc;
        invoices.sort((a,b)=>b['issued_at'].toString().compareTo(a['issued_at'].toString()));
        receipts.sort((a,b)=>b['received_date'].toString().compareTo(a['received_date'].toString()));
        loading=false;
      });
    }catch(_){if(mounted)setState((){loading=false;failed=true;message='Could not load finance records.';});}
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
      final ok=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>ReceiptEditor(
        companyId:widget.companyId,customers:customers,invoices:invoices,projectId:widget.projectId,
        customerId:receipt?['customer_id'] as String? ?? filter,receipt:receipt,
      ));
      if(ok==true&&mounted){setState((){failed=false;message=receipt==null?'Receipt recorded.':'Credit allocated.';});await load();}
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> voucher(PaymentRow receipt) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final initial=allocations.where((a)=>a['receipt_id']==receipt['id']&&a['batch_id']==receipt['id']&&a['event_kind']=='allocation').toList();
      await saveReceiptVoucher(receipt,initial);
    }catch(_){if(mounted)setState((){failed=true;message='Could not export voucher.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> correctReceipt(PaymentRow r,String kind) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await openCorrectionEditor(context,companyId:widget.companyId,kind:kind,original:r,allocations:activeReceiptAllocations(allocations,r['id'] as String));
      if(saved&&mounted){await load();if(mounted)setState((){failed=false;message='Correction recorded.';});}
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> correctionPdf(PaymentRow receipt,PaymentRow correction) async{
    if(busy)return;
    setState(()=>busy=true);
    try{await saveReceiptCorrectionPdf(receipt,correction);}
    catch(_){if(mounted)setState((){failed=true;message='Correction PDF export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget summary(String label,int value)=>Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label),Text('AED ${_m(value)}',style:Theme.of(context).textTheme.titleLarge)])));
  Widget invoiceCard(PaymentRow r)=>Card(child:ListTile(
    title:Text('${r['invoice_number']} · ${r['subject']}'),
    subtitle:Text('${name(r['customer_id'] as String)} · ${projectName(r['project_id'])}\nTotal AED ${_m(r['total_fils'])} · Received AED ${_m(r['paid_fils'])}'),
    trailing:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[Text(_f(r['credited_fils'])>0?'Credited':_f(r['outstanding_fils'])==0?'Paid':'Outstanding'),Text('AED ${_m(r['outstanding_fils'])}',style:const TextStyle(fontWeight:FontWeight.bold))]),
  ));
  Widget receiptCard(PaymentRow r)=>Card(child:ExpansionTile(
    title:Text('${r['receipt_number']} · AED ${_m(r['amount_fils'])}'),
    subtitle:Text('${name(r['customer_id'] as String)} · ${r['received_date']} · ${paymentMethods[r['method']]??r['method']}'),
    childrenPadding:const EdgeInsets.all(16),
    children:[
      Text('Allocated AED ${_m(r['allocated_fils'])} · Available credit AED ${_m(r['credit_fils'])}'),
      if(r['is_void']==true)const Text('Reversed — original receipt retained.'),
      for(final a in allocations.where((a)=>a['receipt_id']==r['id']))
        ListTile(contentPadding:EdgeInsets.zero,title:Text('${a['invoice_number']} · ${projectName(a['project_id'])}'),subtitle:Text('${a['effective_date']} · ${a['event_kind']}'),trailing:Text('AED ${_m(a['amount_fils'])}')),
      for(final c in corrections.where((c)=>c['receipt_id']==r['id']))ListTile(contentPadding:EdgeInsets.zero,title:Text('${c['correction_number']} · ${c['kind']}'),subtitle:Text(c['reason'].toString()),trailing:IconButton(tooltip:'Correction PDF',onPressed:busy?null:()=>correctionPdf(r,c),icon:const Icon(Icons.picture_as_pdf_outlined))),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:busy?null:()=>voucher(r),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Receipt voucher')),
        if(r['is_void']!=true)...[
          if(_f(r['credit_fils'])>0)FilledButton(onPressed:busy?null:()=>edit(receipt:r),child:const Text('Allocate credit')),
          if(_f(r['allocated_fils'])>0)OutlinedButton(onPressed:busy?null:()=>correctReceipt(r,'unallocate'),child:const Text('Release allocation')),
          OutlinedButton(onPressed:busy?null:()=>correctReceipt(r,'void'),child:const Text('Reverse receipt')),
        ],
      ]),
    ],
  ));
  @override
  Widget build(BuildContext context){
    final inv=shownInvoices,rec=shownReceipts;
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(message!=null)Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800)),
      if(!widget.statementOnly)...[
        Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:8,children:[
          if(widget.customerId==null)SizedBox(width:240,child:DropdownButtonFormField<String>(
            value:filter??'',isExpanded:true,decoration:const InputDecoration(labelText:'Customer'),
            items:[const DropdownMenuItem(value:'',child:Text('All customers')),for(final c in customers)DropdownMenuItem(value:c['id'] as String,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))],
            onChanged:busy?null:(v)=>setState(()=>filter=v==''?null:v),
          )),
          FilledButton.icon(onPressed:busy||customers.isEmpty?null:()=>edit(),icon:const Icon(Icons.add),label:const Text('New receipt')),
          IconButton(onPressed:busy?null:load,icon:const Icon(Icons.refresh),tooltip:'Refresh finance'),
        ]),
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          summary('Billed after credits',inv.fold(0,(s,r)=>s+_f(r['effective_total_fils']))),
          summary('Allocated payments',inv.fold(0,(s,r)=>s+_f(r['paid_fils']))),
          summary('Invoice outstanding',inv.fold(0,(s,r)=>s+_f(r['outstanding_fils']))),
          if(widget.projectId==null)summary('Unallocated customer credit',rec.fold(0,(s,r)=>s+_f(r['credit_fils']))),
        ]),
        const SizedBox(height:12),
        Wrap(spacing:8,children:[for(final t in ['Invoices','Receipts','Statements'])ChoiceChip(label:Text(t),selected:tab==t,onSelected:(_)=>setState(()=>tab=t))]),
        const SizedBox(height:12),
      ],
      if(busy)const LinearProgressIndicator(),
      if(tab=='Invoices')...[
        if(inv.isEmpty)const Text('No issued invoices.'),
        for(final r in inv)invoiceCard(r),
      ]else if(tab=='Receipts')...[
        if(widget.projectId!=null)const Text('Receipts may cover multiple projects. The full receipt and its allocations are shown; project totals include only this project.'),
        if(rec.isEmpty)const Text('No receipts.'),
        for(final r in rec)receiptCard(r),
      ]else StatementPanel(key:ValueKey('${filter??"all"}-${widget.projectId??"all"}'),companyId:widget.companyId,customers:customers,projects:projects,customerId:filter,projectId:widget.projectId),
    ]);
  }
}

class ReceiptEditor extends StatefulWidget{
  const ReceiptEditor({super.key,required this.companyId,required this.customers,required this.invoices,this.customerId,this.projectId,this.receipt});
  final int companyId;
  final List<PaymentRow> customers,invoices;
  final String? customerId,projectId;
  final PaymentRow? receipt;
  @override
  State<ReceiptEditor> createState()=>_ReceiptEditorState();
}
class _ReceiptEditorState extends State<ReceiptEditor>{
  final client=Supabase.instance.client;
  final id=_id();
  final amount=TextEditingController(),reference=TextEditingController(),notes=TextEditingController();
  final allocations=<String,TextEditingController>{};
  late String? customer=widget.customerId;
  String method='cash',receivedDate=_date(_today());
  bool busy=false;
  String? error;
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
    if(busy)return;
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
    setState((){busy=true;error=null;});
    try{
      final table=creditMode?'erp_receipt_batches':'erp_receipts';
      final exists=await client.from(table).select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
      if(exists==null){
        await client.from(table).insert(creditMode?{
          'id':id,'company_id':widget.companyId,'receipt_id':widget.receipt!['id'],'inputs':inputs,
        }:{
          'id':id,'company_id':widget.companyId,'customer_id':customer,'received_date':receivedDate,'amount_fils':a,
          'method':method,'reference':reference.text.trim(),'notes':notes.text.trim(),'initial_inputs':inputs,
        }).select('id').single();
      }
      if(mounted)Navigator.pop(context,true);
    }on PostgrestException catch(e){if(mounted)setState(()=>error=e.message);}
    catch(_){if(mounted)setState(()=>error='Save not confirmed. Retry the same request or close and refresh.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(TextEditingController c,String label,{bool numeric=false})=>Padding(padding:const EdgeInsets.only(top:10),child:TextField(controller:c,enabled:!busy,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label),onChanged:(_)=>setState((){})));
  @override
  Widget build(BuildContext context){
    final a=available,b=allocated;
    return PopScope(canPop:!busy,child:AlertDialog(
      title:Text(creditMode?'Allocate existing credit':'New receipt voucher'),
      content:SizedBox(width:680,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        DropdownButtonFormField<String>(value:customer,isExpanded:true,decoration:const InputDecoration(labelText:'Customer'),
          items:[for(final c in widget.customers)DropdownMenuItem(value:c['id'] as String,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))],
          onChanged:busy||creditMode||widget.customerId!=null?null:(v)=>setState(()=>customer=v)),
        if(!creditMode)...[
          field(amount,'Amount received AED',numeric:true),
          OutlinedButton.icon(onPressed:busy?null:()async{
            final d=await showDatePicker(context:context,initialDate:DateTime.parse(receivedDate),firstDate:DateTime(2000),lastDate:_today());
            if(d!=null&&mounted)setState(()=>receivedDate=_date(d));
          },icon:const Icon(Icons.calendar_today),label:Text('Received: $receivedDate')),
          DropdownButtonFormField<String>(value:method,decoration:const InputDecoration(labelText:'Payment method'),items:paymentMethods.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:busy?null:(v)=>setState(()=>method=v!)),
          field(reference,'Payment reference'),field(notes,'Notes'),
        ]else Text('Available receipt credit: AED ${_m(a)}'),
        const SizedBox(height:14),
        Text('Allocate to invoices',style:Theme.of(context).textTheme.titleLarge),
        const Text('You may leave some or all of a new receipt unallocated.'),
        if(candidates.isEmpty)const Text('No outstanding issued invoices.'),
        for(final i in candidates)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('${i['invoice_number']} · ${i['subject']}'),
          Text('Outstanding AED ${_m(i['outstanding_fils'])}'),
          field(controller(i['id'] as String),'Allocate AED',numeric:true),
        ]))),
        const SizedBox(height:12),
        Text('Total allocated: ${b==null?'Invalid':'AED ${_m(b)}'}'),
        Text('Remaining credit: ${a==null||b==null?'Invalid':'AED ${_m(a-b)}'}'),
        if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
        const Text('Posted receipts and allocations are permanent. Verify the details before saving.'),
      ]))),
      actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:busy?null:save,child:Text(busy?'Saving…':creditMode?'Allocate':'Record receipt'))],
    ));
  }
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
  String start='${_today().year}-01-01',end=_date(_today());
  PaymentRow? statement;
  bool busy=false;
  String? error;
  List<PaymentRow> get matchingProjects=>widget.projects.where((p)=>p['customer_id']==customer).toList();
  void changed(VoidCallback action)=>setState((){action();statement=null;error=null;});
  Future<void> chooseDate(bool first) async{
    final d=await showDatePicker(context:context,initialDate:DateTime.parse(first?start:end),firstDate:DateTime(2000),lastDate:_today());
    if(d!=null&&mounted)changed((){if(first){start=_date(d);}else{end=_date(d);}});
  }
  Future<void> load() async{
    if(busy)return;
    if(customer==null||start.compareTo(end)>0){setState(()=>error='Choose a customer and valid date range.');return;}
    setState((){busy=true;error=null;statement=null;});
    try{
      final r=await client.rpc('erp_statement',params:{'p_company':widget.companyId,'p_customer':customer,'p_project':project,'p_start':start,'p_end':end});
      if(r==null)throw StateError('Unavailable statement');
      if(mounted)setState(()=>statement=Map<String,dynamic>.from(r as Map));
    }catch(_){if(mounted)setState(()=>error='Could not generate statement.');}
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
      await saveStatementPdf(company,c,p,start,end,statement!);
    }catch(_){if(mounted)setState(()=>error='PDF export failed.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget ledger(PaymentRow data){
    final entries=statementRunningBalances(data);
    final balance=_f(data['opening_fils']);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Opening balance AED ${_m(balance)}'),
      for(final r in entries)
        Card(child:ListTile(title:Text('${r['reference']} · ${r['entry_date']}'),subtitle:Text('${r['description']}\nInvoice AED ${_m(r['debit_fils'])} · Received AED ${_m(r['credit_fils'])}'),trailing:Text('AED ${_m(r['running_fils'])}'))),
      Text('Period billed AED ${_m(data['debit_fils'])} · Period received AED ${_m(data['credit_fils'])}'),
      Text('Closing balance AED ${_m(data['closing_fils'])}',style:Theme.of(context).textTheme.titleLarge),
      OutlinedButton.icon(onPressed:busy?null:pdf,icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Download statement PDF')),
    ]);
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Statement of account',style:Theme.of(context).textTheme.titleLarge),
    DropdownButtonFormField<String>(value:customer,isExpanded:true,decoration:const InputDecoration(labelText:'Customer'),items:[for(final c in widget.customers)DropdownMenuItem(value:c['id'] as String,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))],onChanged:busy||widget.customerId!=null?null:(v)=>changed((){customer=v;project=null;})),
    DropdownButtonFormField<String>(value:project??'',isExpanded:true,decoration:const InputDecoration(labelText:'Project'),items:[const DropdownMenuItem(value:'',child:Text('All customer projects')),for(final p in matchingProjects)DropdownMenuItem(value:p['id'] as String,child:Text(p['name'] as String,overflow:TextOverflow.ellipsis))],onChanged:busy||widget.projectId!=null?null:(v)=>changed(()=>project=v==''?null:v)),
    Wrap(spacing:8,children:[OutlinedButton(onPressed:busy?null:()=>chooseDate(true),child:Text('From $start')),OutlinedButton(onPressed:busy?null:()=>chooseDate(false),child:Text('To $end'))]),
    FilledButton(onPressed:busy?null:load,child:const Text('Generate statement')),
    if(busy)const LinearProgressIndicator(),
    if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    if(statement!=null)ledger(statement!),
  ]);
}
