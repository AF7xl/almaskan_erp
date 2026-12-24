import 'incident_monitor.dart';
import 'operation_recovery.dart';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'customer_journey.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'expense_export.dart';
import 'expense_batch_editor.dart';
import 'record_actions.dart';
import 'private_files.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';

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
  bool loading=true,busy=false,failed=false,ready=false;
  int loadGeneration=0;
  final search=TextEditingController();
  bool unallocatedOnly=false,showCancelled=false;
  @override
  void dispose(){search.dispose();super.dispose();}
  String? message;
  @override
  void initState(){super.initState();load();}
  Future<List<ExpenseRow>> rows(String table,{String? fromDate,String? toDate}) async{
    final out=<ExpenseRow>[];
    for(var offset=0;;offset+=200){
      var q=client.from(table).select().eq('company_id',widget.companyId);
      if(fromDate!=null&&toDate!=null)q=q.gte('expense_date',fromDate).lte('expense_date',toDate);
      final ordered=table=='erp_project_material_costs'?q.order('expense_id').order('project_id'):q.order('id');
      final page=await ordered.range(offset,offset+199);
      out.addAll(page);if(page.length<200)break;
    }
    return out;
  }
  Future<void> load() async{
    if(!mounted)return;
    if(start.compareTo(end)>0){setState((){failed=true;message='Choose a valid date range.';});return;}
    final generation=++loadGeneration;
    final fromDate=start,toDate=end;
    setState((){loading=true;ready=false;message=null;});
    try{
      final company=widget.companyId,user=client.auth.currentUser?.id;
      final data=await recoverRead(()=>Future.wait([rows('erp_expenses',fromDate:fromDate,toDate:toDate),rows('erp_projects'),rows('erp_project_material_costs',fromDate:fromDate,toDate:toDate)]),operation:ErpOperation.expenseLoad,stillActive:()=>mounted&&generation==loadGeneration&&company==widget.companyId&&user==client.auth.currentUser?.id);
      if(!mounted||generation!=loadGeneration)return;
      setState((){
        expenses=data[0];projects=data[1];splits=data[2];loading=false;failed=false;ready=true;
        expenses.sort((a,b)=>b['expense_date'].toString().compareTo(a['expense_date'].toString()));
      });
    }catch(failure, stack){
      reportFailure(ErpOperation.expenseLoad, failure, stack);
      if(mounted&&generation==loadGeneration)setState((){loading=false;failed=true;message='Could not load expenses.';});}
  }
  List<ExpenseRow> get visible=>widget.projectId==null?expenses.where((r)=>r['kind']==kind&&(showCancelled||r['is_void']!=true)).toList():splits.where((r)=>r['project_id']==widget.projectId).toList();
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
  Future<void> quickEntry() async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog:true,builder:(_)=>ExpenseBatchEditor(
        companyId:widget.companyId,kind:kind,projects:projects,projectId:widget.projectId,
      )));
      if(saved==true&&mounted)await load();
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> edit({ExpenseRow? row}) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog:true,builder:(_)=>ExpenseEditor(
        companyId:widget.companyId,kind:row?['kind'] as String? ?? kind,projects:projects,projectId:widget.projectId,row:row,
      )));
      if(saved==true&&mounted)await load();
    }catch(_){if(mounted)setState((){failed=true;message='Could not open expense editor.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> export() async{
    if(busy||loading||failed||!ready)return;
    setState(()=>busy=true);
    try{
      await saveLiveExpenses(context,expenses.where((r)=>r['is_void']!=true).toList(),splits,widget.companyId,start,end,projectId:widget.projectId);

    }catch(failure, stack){
      reportFailure(ErpOperation.reportExport, failure, stack);
      if(mounted)setState((){failed=true;message='Excel export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> cancelExpense(ExpenseRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final reason=await showDialog<String>(context:context,builder:(_)=>const CancelExpenseDialog());
      if(reason==null||!mounted)return;
      await client.from('erp_expenses').update({'is_void':true,'correction_reason':reason}).eq('company_id',widget.companyId).eq('id',row['id'] as String).eq('version',row['version'] as int).eq('is_void',false).select('id').single();
      if(!mounted)return;
      await load();
      if(mounted)actionFeedback(context,'Expense cancelled successfully. Removed from active expenses, allocations and financial totals.');
    }catch(_){
      if(mounted)actionFeedback(context,'We couldn’t confirm cancellation. Refresh the expense list before trying again.');
    }finally{if(mounted)setState(()=>busy=false);}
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
  Widget summary(String label,int value)=>Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:Colors.white,border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(ErpStyle.radius)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(label,style:Theme.of(context).textTheme.bodySmall),const SizedBox(height:8),Text('AED ${_m(value)}',style:Theme.of(context).textTheme.headlineSmall?.copyWith(color:ErpStyle.brand)),
  ]));
  bool get projectMode=>widget.projectId!=null;
  bool get admin=>!projectMode&&kind=='admin';
  ExpenseRow? original(ExpenseRow r)=>expenses.where((e)=>e['id']==(projectMode?r['expense_id']:r['id'])).firstOrNull;
  String remarks(ExpenseRow r)=>projectMode?(r['project_name']?.toString()??''):materialRemarks(r);
  List<String> rowText(ExpenseRow r)=>[
    '${r['expense_date']??''}${r['is_void']==true?' (Cancelled)':''}',
    if(admin)...[r['description']?.toString()??'',r['location']?.toString()??'']
    else...[r['invoice_reference']?.toString()??'',r['supplier']?.toString()??'',remarks(r)],
    for(final k in ['net_fils','vat_fils','gross_fils'])_m(r[k]),
  ];
  Future<void> attachments(ExpenseRow r)=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
    title:const Text('Supporting invoices / receipts'),
    content:SizedBox(width:640,child:SingleChildScrollView(child:PrivateFilesPanel(companyId:widget.companyId,expenseId:r['id'] as String))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  ));
  Future<void> detail(ExpenseRow r) async{
    final editable=original(r);
    final action=await showDialog<String>(context:context,builder:(context)=>AlertDialog(
      title:Text(admin?r['description'].toString():r['supplier'].toString()),
      content:SizedBox(width:680,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('${r['expense_date']}${r['is_void']==true?' (Cancelled)':''} · ${admin?r['location']:r['invoice_reference']}'),
        const SizedBox(height:18),
        for(final v in [('Invoice amount','net_fils'),('VAT','vat_fils'),('Total amount','gross_fils')])Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[Expanded(child:Text(v.$1)),Text('AED ${_m(r[v.$2])}',style:const TextStyle(fontWeight:FontWeight.w700))])),
        if(projectMode)...[const SizedBox(height:12),Text('Recorded material cost AED ${_m(r['cost_fils'])} (net + VAT not marked recoverable).')],
        if(!admin&&!projectMode)...[
          const SizedBox(height:16),Text(remarks(r)),const Divider(),
          for(final a in r['allocations'] as List? ?? [])ListTile(contentPadding:EdgeInsets.zero,title:Text(a['project_name'].toString()),subtitle:Text('Net AED ${_m(a['net_fils'])} · VAT AED ${_m(a['vat_fils'])}'),trailing:Text('AED ${_m(a['gross_fils'])}')),
          if(_f(r['unallocated_net_fils'])>0)Text('Unallocated net AED ${_m(r['unallocated_net_fils'])} · VAT AED ${_m(r['unallocated_vat_fils'])}'),
        ],
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close')),
        if(editable!=null)...[
          OutlinedButton(onPressed:()=>Navigator.pop(context,'history'),child:const Text('History')),
          OutlinedButton.icon(onPressed:()=>Navigator.pop(context,'attachments'),icon:const Icon(Icons.attach_file),label:const Text('Attachments')),
          if(editable['is_void']!=true)...[
            OutlinedButton.icon(onPressed:()=>Navigator.pop(context,'cancel'),icon:const Icon(Icons.delete_outline),label:const Text('Delete / cancel expense')),
            FilledButton(onPressed:()=>Navigator.pop(context,'correct'),child:const Text('Edit expense')),
          ]else const Text('Cancelled · history retained'),
        ],
      ],
    ));
    if(!mounted||editable==null)return;
    if(action=='history'){await history(editable);}
    else if(action=='attachments'){await attachments(editable);}
    else if(action=='correct'){await edit(row:editable);}
    else if(action=='cancel'){await cancelExpense(editable);}
  }
  Widget register(List<ExpenseRow> list)=>LayoutBuilder(builder:(context,c){
    final headers=admin?adminHeaders:materialHeaders;
    if(c.maxWidth<700){
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        for(final r in list)Card(child:InkWell(onTap:busy?null:()=>detail(r),borderRadius:BorderRadius.circular(ErpStyle.radius),child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[Expanded(child:Text((admin?r['description']:r['supplier']).toString(),style:Theme.of(context).textTheme.titleMedium)),const Icon(Icons.chevron_right)]),
          const SizedBox(height:8),Text('${r['expense_date']} · ${admin?r['location']:r['invoice_reference']}'),
          if(!admin)Text(remarks(r)),
          const SizedBox(height:12),Wrap(spacing:24,runSpacing:10,children:[
            for(final pair in [('INV AMT','net_fils'),('VAT','vat_fils'),('TOT AMOUNT','gross_fils')])Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(pair.$1,style:Theme.of(context).textTheme.bodySmall),Text('AED ${_m(r[pair.$2])}',style:const TextStyle(fontWeight:FontWeight.w700))]),
          ]),
        ])))),
      ]);
    }
    return Card(clipBehavior:Clip.antiAlias,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:ConstrainedBox(constraints:BoxConstraints(minWidth:c.maxWidth),child:DataTable(
      columns:[for(var i=0;i<headers.length;i++)DataColumn(label:Text(headers[i]),numeric:i>=headers.length-3),const DataColumn(label:Text(''))],
      rows:[for(final r in list)DataRow(cells:[
        for(var i=0;i<headers.length;i++)DataCell(i>=headers.length-3?Text(rowText(r)[i]):SizedBox(width:i==0?98:i==headers.length-4?230:165,child:Text(rowText(r)[i],maxLines:2,overflow:TextOverflow.ellipsis)),onTap:busy?null:()=>detail(r)),
        DataCell(IconButton(tooltip:'View expense',onPressed:busy?null:()=>detail(r),icon:const Icon(Icons.arrow_forward))),
      ])],
    ))));
  });
  Future<void> preset(String value) async{
    final now=_today();
    final today=DateTime(now.year,now.month,now.day);
    DateTime from,to;
    if(value=='last'){from=DateTime(today.year,today.month-1,1);to=DateTime(today.year,today.month,0);}
    else if(value=='year'){from=DateTime(today.year,1,1);to=today;}
    else {from=DateTime(today.year,today.month,1);to=today;}
    setState((){start=_date(from);end=_date(to);});
    await load();
  }
  @override
  Widget build(BuildContext context){
    if(loading)return const WorkspaceLoadingPanel(title:'Loading expenses');
    if(!ready)return EditorPanel(title:'Expenses unavailable',child:Column(children:[Text(message??'Could not load expenses.'),OutlinedButton(onPressed:load,child:const Text('Retry'))]));
    final query=search.text.trim().toLowerCase();
    final filtered=visible.where((r)=>(!unallocatedOnly||admin||projectMode||_f(r['unallocated_net_fils'])>0)&&rowText(r).join(' ').toLowerCase().contains(query)).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      EditorPanel(title:projectMode?'Project material register':'Expense register',description:'Select a date range. Summary and Excel export cover the full selected period, not the text search.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(!projectMode)...[
          Wrap(spacing:10,runSpacing:8,children:[
            ChoiceChip(label:const Text('Administrative expenses'),selected:kind=='admin',onSelected:busy?null:(_)=>setState((){kind='admin';search.clear();unallocatedOnly=false;})),
            ChoiceChip(label:const Text('Material expenses'),selected:kind=='material',onSelected:busy?null:(_)=>setState((){kind='material';search.clear();unallocatedOnly=false;})),
          ]),
          const SizedBox(height:16),
        ],
        Wrap(spacing:10,runSpacing:10,children:[
          OutlinedButton(onPressed:busy?null:()=>preset('month'),child:const Text('This month')),
          OutlinedButton(onPressed:busy?null:()=>preset('last'),child:const Text('Last month')),
          OutlinedButton(onPressed:busy?null:()=>preset('year'),child:const Text('This year')),
          OutlinedButton(onPressed:busy?null:()=>chooseDate(true),child:Text('From $start')),
          OutlinedButton(onPressed:busy?null:()=>chooseDate(false),child:Text('To $end')),
        ]),
        const SizedBox(height:16),
        Wrap(spacing:10,runSpacing:10,children:[
          FilledButton.icon(onPressed:busy?null:quickEntry,icon:const Icon(Icons.table_rows_outlined),label:const Text('Quick entry')),
          OutlinedButton(onPressed:busy?null:()=>edit(),child:const Text('Detailed entry')),
          OutlinedButton.icon(onPressed:busy||failed?null:export,icon:const Icon(Icons.download),label:const Text('Export period Excel')),
          OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Refresh')),
        ]),
      ])),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800))),
      if(busy)const LinearProgressIndicator(),
      const SizedBox(height:18),
      LayoutBuilder(builder:(context,c){
        final figures=[('Invoice amount (net)',sum('net_fils')),('Actual VAT',sum('vat_fils')),('Total amount',sum('gross_fils')),if(projectMode)('Recorded material cost',sum('cost_fils')),if(!projectMode&&!admin)('Unallocated net',sum('unallocated_net_fils'))];
        final columns=c.maxWidth>=1000?figures.length:c.maxWidth>=480?2:1;
        return Wrap(spacing:12,runSpacing:12,children:[for(final v in figures)SizedBox(width:(c.maxWidth-12*(columns-1))/columns,child:summary(v.$1,v.$2))]);
      }),
      const SizedBox(height:18),
      if(projectMode)const Padding(padding:EdgeInsets.only(bottom:12),child:Text('Only this project allocation is included in the totals; correcting an entry edits the original supplier invoice.')),
      TextField(controller:search,decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:admin?'Search expense or location':'Search supplier, invoice or project'),onChanged:(_)=>setState((){})),
      if(!projectMode)Align(alignment:Alignment.centerLeft,child:FilterChip(label:const Text('Include cancelled expenses'),selected:showCancelled,onSelected:(v)=>setState(()=>showCancelled=v))),
      if(!admin&&!projectMode)Align(alignment:Alignment.centerLeft,child:FilterChip(label:const Text('Unallocated materials only'),selected:unallocatedOnly,onSelected:(v)=>setState(()=>unallocatedOnly=v))),
      const SizedBox(height:12),Text('Showing ${filtered.length} of ${visible.length} expenses',style:Theme.of(context).textTheme.bodySmall),
      const SizedBox(height:8),
      if(filtered.isEmpty)EditorPanel(title:visible.isEmpty?'No expenses in this period':'No matching expenses',child:Text(visible.isEmpty?'Choose another date range or add an expense.':'Try a different search or filter.'))
      else register(filtered),
    ]);
  }
}
typedef ExpenseSaver=Future<void> Function(String id,ExpenseRow payload);
class ExpenseEditor extends StatefulWidget {
  const ExpenseEditor({super.key,required this.companyId,required this.kind,required this.projects,this.projectId,this.row,this.saver});
  final int companyId;
  final String kind;
  final List<ExpenseRow> projects;
  final String? projectId;
  final ExpenseRow? row;
  final ExpenseSaver? saver;
  @override
  State<ExpenseEditor> createState()=>_ExpenseEditorState();
}
class _ExpenseEditorState extends State<ExpenseEditor>{
  late final id=widget.row?['id'] as String? ?? _id();
  late String date=widget.row?['expense_date']?.toString()??_date(_today());
  late final fields={for(final k in ['description','location','supplier','invoice_reference','remarks','supplier_trn'])k:TextEditingController(text:widget.row?[k]?.toString()??'')};
  late final net=TextEditingController(text:_decimal(widget.row?['net_fils']));
  late final vat=TextEditingController(text:_decimal(widget.row?['vat_fils']));
  late final recoverable=TextEditingController(text:_decimal(widget.row?['recoverable_vat_fils']));
  final reason=TextEditingController();
  final allocations=<String,TextEditingController>{};
  bool busy=false,closing=false;
  String? error;
  late final String initial;
  String get signature=>jsonEncode([date,net.text,vat.text,recoverable.text,reason.text,for(final c in fields.values)c.text,for(final e in allocations.entries)[e.key,e.value.text]]);
  bool get dirty=>signature!=initial;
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
    initial=signature;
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
    if(busy||closing)return;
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
      if(widget.saver!=null){
        await widget.saver!(id,{...payload,if(widget.row!=null)'correction_reason':reason.text.trim()});
      }else{
        final client=Supabase.instance.client;
        if(widget.row!=null){
          await client.from('erp_expenses').update({...payload,'correction_reason':reason.text.trim()}).eq('company_id',widget.companyId).eq('id',id).eq('version',widget.row!['version'] as int).select('id').single();
        }else{
          final existing=await client.from('erp_expenses').select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
          if(existing==null)await client.from('erp_expenses').insert({...payload,'id':id,'company_id':widget.companyId,'kind':widget.kind}).select('id').single();
        }
      }
      if(mounted){actionFeedback(context,'Expense saved successfully.');Navigator.pop(context,true);}
    }on PostgrestException catch(e, stack){
      reportFailure(ErpOperation.expenseSave, e, stack);
      if(mounted)setState(()=>error=e.message);}
    catch(failure, stack){
      reportFailure(ErpOperation.expenseSave, failure, stack);
      if(mounted)setState(()=>error='We couldn’t confirm your expense was saved. Try again or refresh the list.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(TextEditingController c,String label,{bool numeric=false,int maxLines=1,Key? key})=>TextField(key:key,controller:c,enabled:!busy,maxLines:maxLines,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label),onChanged:(_)=>setState((){}));
  Future<void> cancel() async{
    if(busy||closing)return;
    if(!dirty){Navigator.pop(context,false);return;}
    setState(()=>closing=true);
    final discard=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:const Text('Discard unsaved changes?'),content:const Text('Changes to this expense have not been saved.'),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))]));
    if(!mounted)return;
    setState(()=>closing=false);
    if(discard==true)Navigator.pop(context,false);
  }
  Widget details()=>EditorPanel(title:material?'Supplier invoice':'Administrative expense',description:material?'Enter the supplier invoice details once, even if costs are shared across projects.':'Record company overhead separately from project material expenses.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:()async{
      final chosen=await showDatePicker(context:context,initialDate:DateTime.parse(date),firstDate:DateTime(2000),lastDate:_today());
      if(chosen!=null&&mounted)setState(()=>date=_date(chosen));
    },icon:const Icon(Icons.calendar_today),label:Text('Date: $date'))),
    const SizedBox(height:18),
    if(material)...[
      field(fields['invoice_reference']!,'Invoice number *',key:const ValueKey('expense-invoice')),
      const SizedBox(height:16),field(fields['supplier']!,'Supplier *',key:const ValueKey('expense-supplier')),
      const SizedBox(height:16),field(fields['remarks']!,'Project / remarks',maxLines:3),
    ]else...[
      field(fields['description']!,'Expense *',key:const ValueKey('expense-description')),
      const SizedBox(height:16),field(fields['location']!,'Where'),
    ],
  ]));
  Widget amounts()=>EditorPanel(title:'Invoice amounts',description:'Use the actual VAT shown on the supplier invoice.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    LayoutBuilder(builder:(context,c){
      final netField=field(net,'Invoice amount AED (excluding VAT)',numeric:true,key:const ValueKey('expense-net'));
      final vatField=field(vat,'Actual VAT AED',numeric:true,key:const ValueKey('expense-vat'));
      if(c.maxWidth<620){return Column(children:[netField,const SizedBox(height:16),vatField]);}
      return Row(children:[Expanded(child:netField),const SizedBox(width:16),Expanded(child:vatField)]);
    }),
    const SizedBox(height:10),
    Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:busy||n==null?null:()=>setState(()=>vat.text=_decimal(roundRatio(BigInt.from(n!)*BigInt.from(5),BigInt.from(100)))),child:const Text('Calculate 5% VAT (if applicable)'))),
  ]));
  Widget evidence()=>EditorPanel(title:'VAT evidence (optional)',description:'Only mark supported VAT after reviewing the supplier tax invoice and recovery eligibility.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(!material)...[
      field(fields['invoice_reference']!,'Supplier invoice reference'),const SizedBox(height:16),
      field(fields['supplier']!,'Supplier name'),const SizedBox(height:16),
    ],
    field(fields['supplier_trn']!,'Supplier TRN'),const SizedBox(height:16),
    field(recoverable,'VAT marked recoverable AED',numeric:true),
    const SizedBox(height:10),const Text('Defaults to zero. This is a review marker, not an automatic VAT recovery decision.'),
  ]));
  void removeAllocation(String key){
    final controller=allocations[key];
    setState(()=>allocations.remove(key));
    WidgetsBinding.instance.addPostFrameCallback((_)=>controller?.dispose());
  }
  void fillAllocation(String key){
    final a=n,d=allocated,c=allocations[key];
    if(a==null||d==null||c==null||d>a)return;
    final current=decimalScaled(c.text.trim().isEmpty?'0':c.text,2)??0;
    setState(()=>c.text=_decimal(a-d+current));
  }
  Widget allocationPanel()=>EditorPanel(title:'Project allocation',description:'Split the net invoice amount. Actual VAT is allocated proportionally on save. Any unused net amount remains unallocated.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(allocations.isEmpty)const Padding(padding:EdgeInsets.only(bottom:12),child:Text('No project allocation yet.')),
    for(final e in allocations.entries)Container(key:ValueKey(e.key),margin:const EdgeInsets.only(bottom:16),padding:const EdgeInsets.all(16),decoration:BoxDecoration(border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(12)),child:LayoutBuilder(builder:(context,c){
      final label=Text(projectName(e.key),style:const TextStyle(fontWeight:FontWeight.w700));
      final input=field(e.value,'Allocated net AED',numeric:true,key:ValueKey('expense-allocation-${e.key}'));
      final actions=Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        OutlinedButton(onPressed:busy?null:()=>fillAllocation(e.key),child:const Text('Fill remaining')),
        IconButton(tooltip:'Remove project allocation',onPressed:busy?null:()=>removeAllocation(e.key),icon:const Icon(Icons.close)),
      ]);
      if(c.maxWidth<680){return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[label,const SizedBox(height:12),input,const SizedBox(height:8),actions]);}
      return Row(children:[Expanded(child:label),const SizedBox(width:12),SizedBox(width:180,child:input),const SizedBox(width:10),actions]);
    })),
    if(widget.projects.any((p)=>!allocations.containsKey(p['id'])))InputDecorator(decoration:const InputDecoration(labelText:'Add project'),child:DropdownButtonHideUnderline(child:DropdownButton<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,
      value:null,isDense:true,isExpanded:true,hint:const Text('Select a project'),items:[
        for(final p in widget.projects.where((p)=>!allocations.containsKey(p['id'])))DropdownMenuItem(value:p['id'] as String,child:Text(projectName(p['id'] as String),overflow:TextOverflow.ellipsis)),
      ],onChanged:busy?null:(value){if(value!=null)setState(()=>allocations[value]=TextEditingController(text:'0.00'));},
    )))else const Text('No additional projects available.'),
  ]));
  Widget summary(){
    final a=n,b=v,c=rec,d=allocated;
    final valid=a!=null&&a>0&&b!=null&&b<=a&&c!=null&&c<=b&&d!=null&&d<=a;
    final gross=a==null||b==null?null:a+b;
    return EditorPanel(title:'Expense summary',description:'Live amounts · AED',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(final pair in [('Invoice net',a),('Actual VAT',b),('VAT marked recoverable',c)])Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(pair.$1,style:Theme.of(context).textTheme.bodySmall),Text(pair.$2==null?'—':'AED ${_m(pair.$2)}',style:Theme.of(context).textTheme.titleMedium)])),
      const SizedBox(height:12),const Divider(),const SizedBox(height:12),
      Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFFE8F2E8),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('TOTAL INCLUDING VAT',style:TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:ErpStyle.brand)),
        const SizedBox(height:8),Text(gross==null?'—':'AED ${_m(gross)}',key:const ValueKey('expense-total'),style:const TextStyle(fontSize:24,fontWeight:FontWeight.w900,color:ErpStyle.brand)),
      ])),
      if(material)...[
        const SizedBox(height:16),Text('Allocated net: ${d==null?'—':'AED ${_m(d)}'}'),
        const SizedBox(height:6),Text('Unallocated net: ${a==null||d==null?'—':'AED ${_m(a-d)}'}',key:const ValueKey('expense-unallocated')),
      ],
      if(!valid)const Padding(padding:EdgeInsets.only(top:12),child:Text('Check invoice amounts, VAT and allocations.',style:TextStyle(color:Colors.red))),
      const SizedBox(height:16),const Text('Supporting invoices and receipts can be attached to the saved entry.',style:TextStyle(fontSize:12,color:ErpStyle.muted)),
    ]));
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:false,onPopInvokedWithResult:(didPop,result){if(!didPop)cancel();},child:DocumentEditorShell(
    title:'${widget.row==null?'New':'Correct'} ${material?'material':'administrative'} expense',subtitle:'Expense register',busy:busy,dirty:dirty,error:error,onCancel:cancel,onSave:save,saveLabel:'Save expense',idleLabel:'Not saved',backLabel:'Back to expenses',
    main:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      details(),const SizedBox(height:20),amounts(),const SizedBox(height:20),
      if(material)...[allocationPanel(),const SizedBox(height:20)],
      evidence(),
      if(widget.row!=null)...[const SizedBox(height:20),EditorPanel(title:'Correction reason',description:'The original record and correction history are retained.',child:field(reason,'Reason (required)',maxLines:3))],
    ]),summary:summary(),
  ));
}

