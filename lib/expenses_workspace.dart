import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'expense_export.dart';
import 'private_files.dart';

int _f(Object? v)=>expenseFils(v);
String _m(Object? v)=>quoteMoney(_f(v));
DateTime _today()=>DateTime.now().toUtc().add(const Duration(hours:4));
String _date(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
String _id(){
  final r=Random.secure(),b=List<int>.generate(16,(_)=>0);
  for(var i=0;i<16;i++){b[i]=r.nextInt(256);}
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
String _decimal(Object? v)=>(_f(v)/100).toStringAsFixed(2);
class ExpensesWorkspace extends StatefulWidget {
  const ExpensesWorkspace({super.key,required this.companyId,this.projectId});
  final int companyId;
  final String? projectId;
  @override
  State<ExpensesWorkspace> createState()=>_ExpensesWorkspaceState();
}
class _ExpensesWorkspaceState extends State<ExpensesWorkspace>{
  final client=Supabase.instance.client;
  List<ExpenseRow> expenses=[],projects=[],splits=[];
  late String kind=widget.projectId==null?'admin':'material';
  late String start=_date(DateTime(_today().year,_today().month,1)),end=_date(_today());
  bool loading=true,busy=false,failed=false;
  String? message;
  @override
  void initState(){super.initState();load();}
  Future<List<ExpenseRow>> rows(String table,{bool dated=false}) async{
    final out=<ExpenseRow>[];
    for(var offset=0;;offset+=200){
      var q=client.from(table).select().eq('company_id',widget.companyId);
      if(dated)q=q.gte('expense_date',start).lte('expense_date',end);
      final ordered=table=='erp_project_material_costs'?q.order('expense_id').order('project_id'):q.order('id');
      final page=await ordered.range(offset,offset+199);
      out.addAll(page);if(page.length<200)break;
    }
    return out;
  }
  Future<void> load() async{
    if(!mounted)return;
    if(start.compareTo(end)>0){setState((){failed=true;message='Choose a valid date range.';});return;}
    setState((){loading=true;message=null;});
    try{
      final data=await Future.wait([rows('erp_expenses',dated:true),rows('erp_projects'),rows('erp_project_material_costs',dated:true)]);
      if(!mounted)return;
      setState((){
        expenses=data[0];projects=data[1];splits=data[2];loading=false;failed=false;
        expenses.sort((a,b)=>b['expense_date'].toString().compareTo(a['expense_date'].toString()));
      });
    }catch(_){if(mounted)setState((){loading=false;failed=true;message='Could not load expenses.';});}
  }
  List<ExpenseRow> get visible=>widget.projectId==null?expenses.where((r)=>r['kind']==kind).toList():splits.where((r)=>r['project_id']==widget.projectId).toList();
  int sum(String key)=>visible.fold(0,(s,r)=>s+_f(r[key]));
  Future<void> chooseDate(bool first) async{
    final d=await showDatePicker(context:context,initialDate:DateTime.parse(first?start:end),firstDate:DateTime(2000),lastDate:_today());
    if(d==null||!mounted)return;
    final value=_date(d);
    if((first&&value.compareTo(end)>0)||(!first&&value.compareTo(start)<0)){
      setState((){failed=true;message='From date must not be after To date.';});return;
    }
    setState((){if(first){start=value;}else{end=value;}});
    await load();
  }
  Future<void> edit({ExpenseRow? row}) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>ExpenseEditor(
        companyId:widget.companyId,kind:row?['kind'] as String? ?? kind,projects:projects,projectId:widget.projectId,row:row,
      ));
      if(saved==true&&mounted)await load();
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> export() async{
    if(busy||loading||failed)return;
    setState(()=>busy=true);
    try{
      await saveLiveExpenses(expenses,splits,widget.companyId,start,end,projectId:widget.projectId);
      if(mounted)setState((){failed=false;message='Excel export requested.';});
    }catch(_){if(mounted)setState((){failed=true;message='Excel export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> history(ExpenseRow row) async{
    try{
      final records=await client.from('erp_expense_history').select('old_version,reason,changed_at,old_record,new_record').eq('company_id',widget.companyId).eq('expense_id',row['id'] as String).order('old_version',ascending:false);
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(context)=>AlertDialog(
        title:const Text('Expense correction history'),
        content:SizedBox(width:540,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          if(records.isEmpty)const Text('No corrections.'),
          for(final r in records)ListTile(title:Text('Version ${r['old_version']} · ${r['reason']}'),subtitle:Text('${r['changed_at']}\nAED ${_m(r['old_record']['gross_fils'])} → AED ${_m(r['new_record']['gross_fils'])}')),
        ]))),
        actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
      ));
    }catch(_){if(mounted)setState((){failed=true;message='Could not load correction history.';});}
  }
  Widget summary(String label,int value)=>Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label),Text('AED ${_m(value)}',style:Theme.of(context).textTheme.titleLarge)])));
  Widget entry(ExpenseRow r){
    final project=widget.projectId!=null,admin=!project&&r['kind']=='admin';
    ExpenseRow? original;
    for(final e in expenses){if(e['id']==(project?r['expense_id']:r['id']))original=e;}
    final editable=original;
    return Card(child:ExpansionTile(
      title:Text(admin?r['description'].toString():r['supplier'].toString()),
      subtitle:Text('${r['expense_date']} · ${admin?r['location']:r['invoice_reference']} · AED ${_m(r['gross_fils'])}'),
      childrenPadding:const EdgeInsets.all(16),
      children:[
        Text('Invoice amount AED ${_m(r['net_fils'])} · VAT AED ${_m(r['vat_fils'])} · Total AED ${_m(r['gross_fils'])}'),
        if(project)Text('Recorded material cost AED ${_m(r['cost_fils'])} (net + VAT not marked recoverable)'),
        if(!admin&&!project)...[
          Text(materialRemarks(r)),
          for(final a in r['allocations'] as List)ListTile(contentPadding:EdgeInsets.zero,title:Text(a['project_name'].toString()),subtitle:Text('Net AED ${_m(a['net_fils'])} · VAT AED ${_m(a['vat_fils'])}'),trailing:Text('AED ${_m(a['gross_fils'])}')),
          if(_f(r['unallocated_net_fils'])>0)Text('Unallocated net AED ${_m(r['unallocated_net_fils'])} · VAT AED ${_m(r['unallocated_vat_fils'])}'),
        ],
        if(editable!=null)Wrap(spacing:8,children:[
          OutlinedButton(onPressed:busy?null:()=>edit(row:editable),child:const Text('Correct entry')),
          OutlinedButton(onPressed:busy?null:()=>history(editable),child:const Text('History')),
          OutlinedButton.icon(onPressed:busy?null:()=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
            title:const Text('Supporting invoices / receipts'),
            content:SizedBox(width:560,child:SingleChildScrollView(child:PrivateFilesPanel(companyId:widget.companyId,expenseId:editable['id'] as String))),
            actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
          )),icon:const Icon(Icons.attach_file),label:const Text('Attachments')),
        ]),
      ],
    ));
  }
  @override
  Widget build(BuildContext context){
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(widget.projectId==null)Wrap(spacing:8,children:[
        ChoiceChip(label:const Text('Administrative expenses'),selected:kind=='admin',onSelected:busy?null:(_)=>setState(()=>kind='admin')),
        ChoiceChip(label:const Text('Material expenses'),selected:kind=='material',onSelected:busy?null:(_)=>setState(()=>kind='material')),
      ]),
      const SizedBox(height:8),
      Wrap(spacing:8,runSpacing:8,children:[
        OutlinedButton(onPressed:busy?null:()=>chooseDate(true),child:Text('From $start')),
        OutlinedButton(onPressed:busy?null:()=>chooseDate(false),child:Text('To $end')),
        FilledButton.icon(onPressed:busy?null:()=>edit(),icon:const Icon(Icons.add),label:const Text('New expense')),
        OutlinedButton.icon(onPressed:busy||failed?null:export,icon:const Icon(Icons.download),label:const Text('Export Excel')),
        IconButton(onPressed:busy?null:load,icon:const Icon(Icons.refresh)),
      ]),
      if(message!=null)Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800)),
      if(busy)const LinearProgressIndicator(),
      const SizedBox(height:12),
      Wrap(spacing:8,runSpacing:8,children:[
        summary('Invoice amount',sum('net_fils')),summary('VAT',sum('vat_fils')),summary('Total amount',sum('gross_fils')),
        if(widget.projectId!=null)summary('Recorded material cost',sum('cost_fils')),
        if(widget.projectId==null&&kind=='material')summary('Unallocated net',sum('unallocated_net_fils')),
      ]),
      if(widget.projectId!=null)const Text('Only this project allocation is included in the totals; correcting an entry edits the original supplier invoice.'),
      if(visible.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('No expenses in this period.')),
      for(final r in visible)entry(r),
    ]);
  }
}
class ExpenseEditor extends StatefulWidget {
  const ExpenseEditor({super.key,required this.companyId,required this.kind,required this.projects,this.projectId,this.row});
  final int companyId;
  final String kind;
  final List<ExpenseRow> projects;
  final String? projectId;
  final ExpenseRow? row;
  @override
  State<ExpenseEditor> createState()=>_ExpenseEditorState();
}
class _ExpenseEditorState extends State<ExpenseEditor>{
  final client=Supabase.instance.client;
  late final id=widget.row?['id'] as String? ?? _id();
  late String date=widget.row?['expense_date']?.toString()??_date(_today());
  late final fields={for(final k in ['description','location','supplier','invoice_reference','remarks','supplier_trn'])k:TextEditingController(text:widget.row?[k]?.toString()??'')};
  late final net=TextEditingController(text:_decimal(widget.row?['net_fils']));
  late final vat=TextEditingController(text:_decimal(widget.row?['vat_fils']));
  late final recoverable=TextEditingController(text:_decimal(widget.row?['recoverable_vat_fils']));
  final reason=TextEditingController();
  final allocations=<String,TextEditingController>{};
  bool busy=false;
  String? error;
  bool get material=>widget.kind=='material';
  int? get n=>decimalScaled(net.text,2);
  int? get v=>decimalScaled(vat.text,2);
  int? get rec=>decimalScaled(recoverable.text,2);
  int? get allocated{
    var total=0;
    for(final c in allocations.values){final a=decimalScaled(c.text.trim().isEmpty?'0':c.text,2);if(a==null)return null;total+=a;}
    return total;
  }
  @override
  void initState(){
    super.initState();
    for(final a in widget.row?['allocation_inputs'] as List? ?? []){
      allocations[a['project_id'] as String]=TextEditingController(text:_decimal(a['net_fils']));
    }
    if(widget.row==null&&widget.projectId!=null)allocations[widget.projectId!]=TextEditingController(text:'0.00');
  }
  @override
  void dispose(){
    for(final c in [...fields.values,net,vat,recoverable,reason,...allocations.values]){c.dispose();}
    super.dispose();
  }
  String projectName(String id){
    for(final p in widget.projects){if(p['id']==id)return '${p['project_number']} · ${p['name']}';}
    return id;
  }
  Future<void> save() async{
    if(busy)return;
    final a=n,b=v,c=rec,d=allocated;
    if(a==null||a<=0||a>1000000000000||b==null||b>a||c==null||c>b||d==null||d>a||
        (material&&(fields['supplier']!.text.trim().isEmpty||fields['invoice_reference']!.text.trim().isEmpty))||
        (!material&&fields['description']!.text.trim().isEmpty)||
        (c>0&&(fields['invoice_reference']!.text.trim().isEmpty||!RegExp(r'^\d{15}$').hasMatch(fields['supplier_trn']!.text.trim())))||
        (widget.row!=null&&reason.text.trim().length<3)){
      setState(()=>error='Check required fields, invoice amounts, VAT evidence and project allocations. Corrections require a reason.');return;
    }
    final inputs=<ExpenseRow>[];
    for(final e in allocations.entries){
      final amount=decimalScaled(e.value.text.trim().isEmpty?'0':e.value.text,2)??0;
      if(amount>0)inputs.add({'project_id':e.key,'net_fils':amount});
    }
    final payload=<String,dynamic>{'expense_date':date,'net_fils':a,'vat_fils':b,'recoverable_vat_fils':c,
      for(final e in fields.entries)e.key:e.value.text.trim(),'allocation_inputs':inputs};
    setState((){busy=true;error=null;});
    try{
      if(widget.row!=null){
        await client.from('erp_expenses').update({...payload,'correction_reason':reason.text.trim()})
          .eq('company_id',widget.companyId).eq('id',id).eq('version',widget.row!['version'] as int).select('id').single();
      }else{
        final existing=await client.from('erp_expenses').select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
        if(existing==null)await client.from('erp_expenses').insert({...payload,'id':id,'company_id':widget.companyId,'kind':widget.kind}).select('id').single();
      }
      if(mounted)Navigator.pop(context,true);
    }on PostgrestException catch(e){if(mounted)setState(()=>error=e.message);}
    catch(_){if(mounted)setState(()=>error='Save not confirmed. Retry or refresh the register.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(TextEditingController c,String label,{bool numeric=false})=>Padding(padding:const EdgeInsets.only(top:10),child:TextField(controller:c,enabled:!busy,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label),onChanged:(_)=>setState((){})));
  @override
  Widget build(BuildContext context){
    final a=n,b=v,d=allocated;
    return PopScope(canPop:!busy,child:AlertDialog(
      title:Text('${widget.row==null?'New':'Correct'} ${material?'material':'administrative'} expense'),
      content:SizedBox(width:640,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        OutlinedButton.icon(onPressed:busy?null:()async{
          final chosen=await showDatePicker(context:context,initialDate:DateTime.parse(date),firstDate:DateTime(2000),lastDate:_today());
          if(chosen!=null&&mounted)setState(()=>date=_date(chosen));
        },icon:const Icon(Icons.calendar_today),label:Text('Date: $date')),
        if(material)...[
          field(fields['invoice_reference']!,'Invoice number'),
          field(fields['supplier']!,'Supplier'),
          field(fields['remarks']!,'Project / remarks'),
        ]else...[
          field(fields['description']!,'Expense'),
          field(fields['location']!,'Where'),
        ],
        field(net,'Invoice amount AED (excluding VAT)',numeric:true),
        field(vat,'Actual VAT on supplier invoice',numeric:true),
        Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:busy||a==null?null:()=>setState(()=>vat.text=(roundRatio(BigInt.from(a)*BigInt.from(5),BigInt.from(100))/100).toStringAsFixed(2)),child:const Text('Calculate 5% VAT (if applicable)'))),
        Text('Total AED ${a==null||b==null?'Invalid':_m(a+b)}',style:Theme.of(context).textTheme.titleLarge),
        ExpansionTile(title:const Text('VAT evidence (optional)'),children:[
          if(!material)field(fields['invoice_reference']!,'Supplier invoice reference'),
          if(!material)field(fields['supplier']!,'Supplier name'),
          field(fields['supplier_trn']!,'Supplier TRN'),
          field(recoverable,'VAT marked recoverable AED',numeric:true),
          const Text('Defaults to zero. Only mark supported VAT after reviewing the supplier tax invoice and eligibility.'),
        ]),
        if(material)...[
          const SizedBox(height:12),Text('Allocate to projects',style:Theme.of(context).textTheme.titleLarge),
          const Text('Split the net amount; actual VAT is allocated proportionally. Leave any unused material amount unallocated.'),
          for(final e in allocations.entries)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[Expanded(child:Text(projectName(e.key))),IconButton(onPressed:busy?null:()=>setState(()=>allocations.remove(e.key)?.dispose()),icon:const Icon(Icons.close))]),
            field(e.value,'Allocated net AED',numeric:true),
            if(allocations.length==1)TextButton(onPressed:busy||a==null?null:()=>setState(()=>e.value.text=_decimal(a)),child:const Text('Allocate full invoice amount')),
          ]))),
          DropdownButton<String>(value:null,isExpanded:true,hint:const Text('Add project'),items:[
            for(final p in widget.projects.where((p)=>!allocations.containsKey(p['id'])))DropdownMenuItem(value:p['id'] as String,child:Text(projectName(p['id'] as String),overflow:TextOverflow.ellipsis)),
          ],onChanged:busy?null:(v){if(v!=null)setState((){allocations[v]=TextEditingController(text:'0.00');});}),
          Text('Allocated net AED ${d==null?'Invalid':_m(d)}'),
          Text('Unallocated net AED ${a==null||d==null?'Invalid':_m(a-d)}'),
        ],
        if(widget.row!=null)field(reason,'Correction reason (required)'),
        if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
      ]))),
      actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:busy?null:save,child:Text(busy?'Saving…':'Save expense'))],
    ));
  }
}
