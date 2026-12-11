import 'record_actions.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'expense_export.dart';
import 'quote_math.dart';
import 'erp_theme.dart';

typedef ExpenseBatchSaver=Future<void> Function(List<ExpenseRow> rows);
String _uuid(){
  final r=Random.secure(),b=List<int>.generate(16,(_)=>r.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
String _date(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
String get _today=>_date(DateTime.now().toUtc().add(const Duration(hours:4)));
String? normalizeExpenseDate(String raw){
  final text=raw.trim();
  final iso=RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
  final dmy=RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
  if(iso==null&&dmy==null)return null;
  final y=int.parse(iso?.group(1)??dmy!.group(3)!);
  final m=int.parse(iso?.group(2)??dmy!.group(2)!);
  final d=int.parse(iso?.group(3)??dmy!.group(1)!);
  final date=DateTime.utc(y,m,d);
  if(date.year!=y||date.month!=m||date.day!=d)return null;
  final value=_date(date);
  return value.compareTo('2000-01-01')>=0&&value.compareTo(_today)<=0?value:null;
}

class _Entry{
  _Entry(String date,this.project):date=TextEditingController(text:date);
  final id=_uuid();
  final TextEditingController date;
  final description=TextEditingController(),where=TextEditingController(),invoice=TextEditingController(),supplier=TextEditingController(),remarks=TextEditingController(),net=TextEditingController(),vat=TextEditingController(text:'0');
  String? project;
  bool get empty=>[description,where,invoice,supplier,remarks,net].every((c)=>c.text.trim().isEmpty)&&['','0','0.0','0.00'].contains(vat.text.trim());
  int? get netFils=>decimalScaled(net.text.trim(),2);
  int? get vatFils=>decimalScaled(vat.text.trim(),2);
  int? get gross=>netFils==null||vatFils==null?null:netFils!+vatFils!;
  void dispose(){for(final c in [date,description,where,invoice,supplier,remarks,net,vat]){c.dispose();}}
}

/// A single bulk INSERT is atomic on the server. Stable IDs make an uncertain
/// response recoverable without re-inserting rows or silently ignoring conflicts.
Future<void> insertExpenseBatch(List<ExpenseRow> rows) async{
  if(rows.isEmpty)return;
  final client=Supabase.instance.client;
  final company=rows.first['company_id'] as int;
  final ids=rows.map((r)=>r['id'] as String).toList();
  try{
    final saved=await client.from('erp_expenses').insert(rows).select('id');
    if(saved.length!=rows.length)throw StateError('Unconfirmed save');
  }catch(_){
    List<Map<String,dynamic>> existing;
    try{existing=await client.from('erp_expenses').select('id').eq('company_id',company).inFilter('id',ids);}
    catch(_){throw StateError('Save could not be reconciled');}
    if(existing.length==ids.length&&existing.map((r)=>r['id']).toSet().containsAll(ids))return;
    if(existing.isNotEmpty){throw StateError('Batch could not be reconciled');}
    rethrow;
  }
}
class ExpenseBatchEditor extends StatefulWidget{
  const ExpenseBatchEditor({super.key,required this.companyId,required this.kind,required this.projects,this.projectId,this.saver});
  final int companyId;
  final String kind;
  final List<ExpenseRow> projects;
  final String? projectId;
  final ExpenseBatchSaver? saver;
  @override
  State<ExpenseBatchEditor> createState()=>_ExpenseBatchEditorState();
}
class _ExpenseBatchEditorState extends State<ExpenseBatchEditor>{
  final rows=<_Entry>[];
  final horizontal=ScrollController(),vertical=ScrollController();
  bool busy=false,savedAny=false,closing=false,uncertain=false;
  String? error;
  List<ExpenseRow>? attempted;
  bool get material=>widget.kind=='material';
  bool get dirty=>rows.any((r)=>!r.empty);
  List<_Entry> get active=>rows.where((r)=>!r.empty).toList();
  @override
  void initState(){super.initState();addRows(5);}
  void addRows(int count){
    final date=rows.isEmpty?_today:rows.last.date.text;
    for(var i=0;i<count&&rows.length<100;i++){rows.add(_Entry(date,widget.projectId));}
  }
  @override
  void dispose(){for(final r in rows){r.dispose();}horizontal.dispose();vertical.dispose();super.dispose();}
  bool get locked=>busy||uncertain;
  ExpenseRow? payload(_Entry row){
    final date=normalizeExpenseDate(row.date.text),net=row.netFils,vat=row.vatFils;
    if(date==null||net==null||net<=0||net>1000000000000||vat==null||vat<0||vat>net)return null;
    if(material&&(row.invoice.text.trim().isEmpty||row.supplier.text.trim().isEmpty))return null;
    if(!material&&row.description.text.trim().isEmpty)return null;
    if(material&&row.project!=null&&!widget.projects.any((p)=>p['id']==row.project))return null;
    return {'id':row.id,'company_id':widget.companyId,'kind':widget.kind,'expense_date':date,
      'description':material?'':row.description.text.trim(),'location':material?'':row.where.text.trim(),
      'invoice_reference':material?row.invoice.text.trim():'','supplier':material?row.supplier.text.trim():'',
      'remarks':material?row.remarks.text.trim():'','supplier_trn':'','net_fils':net,'vat_fils':vat,'recoverable_vat_fils':0,
      'allocation_inputs':material&&row.project!=null?[{'project_id':row.project,'net_fils':net}]:[],
    };
  }
  Future<void> save() async{
    if(busy||closing)return;
    final entries=<ExpenseRow>[];
    if(attempted!=null){entries.addAll(attempted!);}
    else{
      final references=<String>{};
      for(var i=0;i<rows.length;i++){
        final row=rows[i];
        if(row.empty)continue;
        final data=payload(row);
        if(data==null){setState(()=>error='Row ${i+1}: check date, required fields, invoice amount and VAT.');return;}
        if(material&&!references.add('${data['supplier'].toString().toLowerCase()}\u0000${data['invoice_reference'].toString().toLowerCase()}')){
          setState(()=>error='Row ${i+1}: duplicate supplier invoice within this batch.');return;
        }
        entries.add(data);
      }
    }
    if(entries.isEmpty){setState(()=>error='Enter at least one expense.');return;}
    setState((){busy=true;error=null;attempted=entries;});
    try{
      await (widget.saver??insertExpenseBatch)(entries);
      if(!mounted)return;
      savedAny=true;actionFeedback(context,'${entries.length} expenses saved successfully.');Navigator.pop(context,true);
    }on PostgrestException catch(e){
      if(mounted)setState((){attempted=null;uncertain=false;error='Nothing saved: ${e.message}';});
    }catch(_){
      if(mounted)setState((){uncertain=true;error='Save not confirmed. Retry the same batch; row IDs are retained to prevent duplicates.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> cancel() async{
    if(busy||closing)return;
    if(!dirty){Navigator.pop(context,savedAny);return;}
    setState(()=>closing=true);
    final discard=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(uncertain?'Save not confirmed':'Discard unsaved rows?'),
      content:Text(uncertain?'The batch may already exist. Return to the register and refresh before entering it again.':'The entered rows have not been saved.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:Text(uncertain?'Return to register':'Discard'))],
    ));
    if(!mounted)return;
    setState(()=>closing=false);
    if(discard==true)Navigator.pop(context,savedAny||uncertain);
  }
  Widget cell(TextEditingController controller,double width,String name,{bool numeric=false,Key? key})=>SizedBox(width:width,child:Padding(padding:const EdgeInsets.all(3),child:TextField(
    key:key,controller:controller,enabled:!locked,maxLines:1,textInputAction:TextInputAction.next,
    keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
    style:const TextStyle(fontSize:13),decoration:InputDecoration(isDense:true,hintText:name,contentPadding:const EdgeInsets.symmetric(horizontal:8,vertical:10)),
    onChanged:(_)=>setState(()=>error=null),
  )));
  Widget header(String label,double width)=>SizedBox(width:width,child:Padding(padding:const EdgeInsets.symmetric(horizontal:8,vertical:12),child:Text(label,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700))));
  Widget projectCell(_Entry row)=>SizedBox(width:220,child:Padding(padding:const EdgeInsets.all(3),child:InputDecorator(
    decoration:const InputDecoration(isDense:true,contentPadding:EdgeInsets.symmetric(horizontal:8,vertical:8)),
    child:DropdownButtonHideUnderline(child:DropdownButton<String>(
      value:row.project??'',isDense:true,isExpanded:true,
      items:[const DropdownMenuItem(value:'',child:Text('Unallocated')),for(final p in widget.projects)DropdownMenuItem(value:p['id'] as String,child:Text('${p['project_number']} · ${p['name']}',overflow:TextOverflow.ellipsis))],
      onChanged:locked?null:(v)=>setState(()=>row.project=v==''?null:v),
    )),
  )));
  Widget entry(_Entry row,int i)=>Container(key:ObjectKey(row),color:i.isEven?Colors.white:const Color(0xFFF9F8FA),child:Row(children:[
    header('${i+1}',40),
    cell(row.date,120,'DD/MM/YYYY',key:ValueKey('batch-date-$i')),
    if(material)...[
      cell(row.invoice,135,'Invoice no.',key:ValueKey('batch-invoice-$i')),
      cell(row.supplier,190,'Supplier',key:ValueKey('batch-supplier-$i')),
      projectCell(row),cell(row.remarks,180,'Remarks'),
    ]else...[
      cell(row.description,260,'Expense',key:ValueKey('batch-description-$i')),
      cell(row.where,220,'Where'),
    ],
    cell(row.net,130,'Net AED',numeric:true,key:ValueKey('batch-net-$i')),
    cell(row.vat,100,'VAT AED',numeric:true,key:ValueKey('batch-vat-$i')),
    SizedBox(width:48,child:Tooltip(message:'Calculate 5% VAT for row ${i+1}',child:TextButton(onPressed:locked||row.netFils==null?null:()=>setState(()=>row.vat.text=(roundRatio(BigInt.from(row.netFils!)*BigInt.from(5),BigInt.from(100))/100).toStringAsFixed(2)),child:const Text('5%',style:TextStyle(fontSize:11))))),
    SizedBox(width:120,child:Padding(padding:const EdgeInsets.all(8),child:Text(row.gross==null?'—':quoteMoney(row.gross!),textAlign:TextAlign.right,style:const TextStyle(fontWeight:FontWeight.w700)))),
    SizedBox(width:44,child:IconButton(tooltip:'Remove row ${i+1}',onPressed:locked?null:(){
      setState(()=>rows.remove(row));WidgetsBinding.instance.addPostFrameCallback((_)=>row.dispose());
    },icon:const Icon(Icons.close,size:17))),
  ]));
  @override
  Widget build(BuildContext context){
    final total=active.fold<int>(0,(sum,r)=>sum+(r.gross??0));
    final width=material?1327.0:1082.0;
    return PopScope(canPop:false,onPopInvokedWithResult:(didPop,result){if(!didPop)cancel();},child:Scaffold(
      appBar:AppBar(leading:IconButton(tooltip:'Back to expenses',onPressed:busy?null:cancel,icon:const Icon(Icons.arrow_back)),title:Text(material?'Material quick entry':'Administrative quick entry')),
      body:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Enter one invoice or expense per row. Tab moves between fields. Blank rows are ignored. VAT is entered as the actual amount.',style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:8),
        if(material)const Text('Select a project to allocate the full net amount, or leave unallocated. Use detailed entry for split invoices.'),
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
          OutlinedButton.icon(onPressed:locked||rows.length>=100?null:()=>setState(()=>addRows(1)),icon:const Icon(Icons.add),label:const Text('Add row')),
          OutlinedButton(onPressed:locked||rows.length>=100?null:()=>setState(()=>addRows(10)),child:const Text('Add 10 rows')),
          Text('${active.length} entries · ${rows.length}/100 rows'),
        ]),
        if(error!=null)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(error!,style:const TextStyle(color:Colors.red))),
        const SizedBox(height:8),
        Expanded(child:Scrollbar(controller:horizontal,thumbVisibility:true,notificationPredicate:(n)=>n.metrics.axis==Axis.horizontal,child:SingleChildScrollView(controller:horizontal,scrollDirection:Axis.horizontal,child:SizedBox(width:width,child:Column(children:[
          Container(color:const Color(0xFFF1F0F3),child:Row(children:[
            header('#',40),header('DATE',120),
            if(material)...[header('INV NO.',135),header('SUPPLIER',190),header('PROJECT',220),header('REMARKS',180)]
            else...[header('EXPENSE',260),header('WHERE',220)],
            header('INV AMT',130),header('VAT',100),header('',48),header('TOTAL AMOUNT',120),header('',44),
          ])),
          Expanded(child:Scrollbar(controller:vertical,thumbVisibility:true,child:ListView.builder(controller:vertical,itemCount:rows.length,itemBuilder:(context,i)=>entry(rows[i],i)))),
        ]))))),
      ])),
      bottomNavigationBar:SafeArea(top:false,child:Container(padding:const EdgeInsets.all(16),decoration:const BoxDecoration(color:Colors.white,border:Border(top:BorderSide(color:ErpStyle.line))),child:Wrap(spacing:12,runSpacing:8,alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
        Text('${active.length} entries · Total AED ${quoteMoney(total)}',style:const TextStyle(fontWeight:FontWeight.w700)),
        Wrap(spacing:8,children:[TextButton(onPressed:busy?null:cancel,child:const Text('Cancel')),FilledButton.icon(onPressed:busy?null:save,icon:const Icon(Icons.save_outlined),label:Text(busy?'Saving…':uncertain?'Retry save':'Save all rows'))]),
      ]))),
    ));
  }
}
