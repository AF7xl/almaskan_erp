import 'incident_monitor.dart';
import 'operation_recovery.dart';
import 'package:flutter/material.dart';
import 'customer_journey.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'report_export.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';
import 'monthly_document_chart.dart';
import 'record_actions.dart';

typedef ReportLoader=Future<ReportRow> Function(int companyId,String start,String end);
Future<ReportRow> loadFinancialReport(int companyId,String start,String end) async{
  final r=await Supabase.instance.client.rpc('erp_financial_report',params:{'p_company':companyId,'p_start':start,'p_end':end});
  if(r==null)throw StateError('Report unavailable');
  final report=Map<String,dynamic>.from(r as Map);
  final balances=<ReportRow>[];
  for(var offset=0;;offset+=200){
    final page=await Supabase.instance.client.from('erp_invoice_balances')
      .select('id,customer_id,project_id,invoice_number,kind,issued_at,effective_total_fils,paid_fils,outstanding_fils')
      .eq('company_id',companyId).gt('outstanding_fils',0).order('id').range(offset,offset+199);
    balances.addAll(page);
    if(page.length<200)break;
  }
  return {...report,'unpaid_invoices':unpaidInvoiceRows(report,balances)};
}
DateTime _today()=>DateTime.now().toUtc().add(const Duration(hours:4));
String _date(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
String _money(Object? v)=>'AED ${quoteMoney(reportFils(v))}';

Future<ReportRow> loadDashboardReport(int companyId,String start,String end) async{
  final client=Supabase.instance.client;
  Future<List<ReportRow>> all(String table,String columns) async{
    final result=<ReportRow>[];
    for(var offset=0;;offset+=200){
      final page=await client.from(table).select(columns).eq('company_id',companyId).order('id').range(offset,offset+199);
      result.addAll(page);
      if(page.length<200)break;
    }
    return result;
  }
  final removed=await Future.wait([for(final table in ['erp_projects','erp_customers','erp_quotes','erp_invoices'])loadRemovedRecords(companyId,table)]);
  final projectRows=await all('erp_projects','id,customer_id');
  final inactiveProjects=<Object?>{...removed[0],for(final p in projectRows)if(removed[1].contains(p['customer_id']))p['id']};
  bool activeDocument(ReportRow row,String table)=>!inactiveProjects.contains(row['project_id'])&&!removed[table=='erp_quotes'?2:3].contains(row['id'])&&row['status']!='cancelled';
  Future<List<ReportRow>> recentDocuments(String table,String columns) async{
    final result=<ReportRow>[];
    for(var offset=0;;offset+=200){
      final page=await client.from(table).select(columns).eq('company_id',companyId).not('issued_at','is',null)
        .order('issued_at',ascending:false).order('id').range(offset,offset+199);
      result.addAll(page.where((r)=>activeDocument(r,table)));
      if(result.length>=2||page.length<200)return result.take(2).toList();
    }
  }
  final window=monthlySubmissionWindow(end);
  Future<List<ReportRow>> submissions(String table) async{
    final result=<ReportRow>[];
    for(var offset=0;;offset+=200){
      final page=await client.from(table).select('id,project_id,status,issued_at').eq('company_id',companyId)
        .gte('issued_at',window.$1.toIso8601String()).lt('issued_at',window.$2.toIso8601String())
        .order('id').range(offset,offset+199);
      result.addAll(page.where((r)=>activeDocument(r,table)));
      if(page.length<200)break;
    }
    return result;
  }
  final report=await loadFinancialReport(companyId,start,end);
  final lists=await Future.wait([
    all('erp_invoice_balances','id,outstanding_fils'),
    all('erp_expenses','id,kind,unallocated_net_fils,is_void'),
    recentDocuments('erp_quotes','id,project_id,status,quote_number,subject,issued_at'),
    recentDocuments('erp_invoices','id,project_id,status,invoice_number,subject,issued_at,kind'),
    client.from('erp_receipts').select('id,receipt_number,amount_fils,created_at').eq('company_id',companyId).order('created_at',ascending:false).limit(2),
    client.from('erp_expenses').select('id,kind,description,supplier,gross_fils,created_at').eq('company_id',companyId).eq('is_void',false).order('created_at',ascending:false).limit(2),
    all('erp_variations_without_lpo','id,project_id,project_name,quote_number,subject,total_fils'),
    submissions('erp_quotes'),
    submissions('erp_invoices'),
  ]);
  final activity=<ReportRow>[
    for(final q in lists[2]){'title':'Quotation issued','detail':'${q['quote_number']} · ${q['subject']}','at':q['issued_at']},
    for(final i in lists[3]){'title':i['kind']=='tax_invoice'?'Tax invoice issued':'Invoice issued','detail':'${i['invoice_number']} · ${i['subject']}','at':i['issued_at']},
    for(final r in lists[4]){'title':'Receipt recorded','detail':'${r['receipt_number']} · ${_money(r['amount_fils'])}','at':r['created_at']},
    for(final e in lists[5]){'title':e['kind']=='material'?'Material expense added':'Admin expense added','detail':'${e['kind']=='material'?e['supplier']:e['description']} · ${_money(e['gross_fils'])}','at':e['created_at']},
  ]..sort((a,b)=>b['at'].toString().compareTo(a['at'].toString()));
  return {...report,'monthly_submissions':monthlyDocumentCounts(end,lists[7],lists[8]),'missing_variation_lpos':lists[6].where((r)=>activeDocument(r,'erp_quotes')).toList(),'attention':{
    'unpaid_invoices':lists[0].where((i)=>reportFils(i['outstanding_fils'])>0).length,
    'unallocated_expenses':lists[1].where((e)=>e['kind']=='material'&&e['is_void']!=true&&reportFils(e['unallocated_net_fils'])>0).length,
  },'activity':activity.take(2).toList()};
}

class FinancialWorkspace extends StatefulWidget{
  const FinancialWorkspace({super.key,required this.companyId,required this.companyName,this.reportMode=false,this.projectId,this.loader=loadFinancialReport,this.onNavigate});
  final int companyId;
  final String companyName;
  final bool reportMode;
  final String? projectId;
  final ReportLoader loader;
  final ValueChanged<String>? onNavigate;
  @override
  State<FinancialWorkspace> createState()=>_FinancialWorkspaceState();
}
class _FinancialWorkspaceState extends State<FinancialWorkspace>{
  late String start=widget.reportMode?'${_today().year}-01-01':_date(DateTime(_today().year,_today().month,1)),end=_date(_today());
  ReportRow? data;
  bool loading=true,exporting=false;
  String? error;
  int generation=0;
  String tab='Summary';
  late String selectedRange=widget.reportMode?'this_year':'this_month';
  final search=TextEditingController();
  @override
  void dispose(){search.dispose();super.dispose();}
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    if(!mounted)return;
    final run=++generation;
    setState((){loading=true;error=null;data=null;});
    try{
      final company=widget.companyId,from=start,to=end;
      final r=await recoverRead(()=>widget.loader(company,from,to),operation:ErpOperation.reportLoad,stillActive:()=>mounted&&run==generation&&widget.companyId==company);
      if(mounted&&run==generation)setState((){data=r;loading=false;});
    }catch(failure, stack){
      reportFailure(ErpOperation.reportLoad, failure, stack);
      if(mounted&&run==generation)setState((){loading=false;error='Could not load the financial report. Refresh to retry.';});}
  }
  Future<void> selectRange(String preset) async{
    final now=_today();
    final today=DateTime(now.year,now.month,now.day);
    DateTime from,to;
    if(preset=='custom'){
      final range=await showDateRangePicker(
        context:context,firstDate:DateTime(2000),lastDate:today,
        initialDateRange:DateTimeRange(start:DateTime.parse(start),end:DateTime.parse(end)),
      );
      if(range==null||!mounted)return;
      from=range.start;to=range.end;
    }else if(preset=='last_month'){
      from=DateTime(today.year,today.month-1,1);
      to=DateTime(today.year,today.month,0);
    }else if(preset=='this_year'){
      from=DateTime(today.year,1,1);to=today;
    }else{
      from=DateTime(today.year,today.month,1);to=today;
    }
    if(!mounted)return;
    if(to.difference(from).inDays>731){
      setState(()=>error='Select a date range of at most 731 days.');return;
    }
    setState((){start=_date(from);end=_date(to);selectedRange=preset;});
    await load();
  }
  Future<void> export() async{
    if(data==null||exporting)return;
    setState(()=>exporting=true);
    try{await saveFinancialWorkbook(context,data!,widget.companyName);}
    catch(failure, stack){
      reportFailure(ErpOperation.reportExport, failure, stack);
      if(mounted)setState(()=>error='Excel export failed.');}
    finally{if(mounted)setState(()=>exporting=false);}
  }
  Widget rangeSelector()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Wrap(spacing:8,runSpacing:8,children:[
      for(final e in const {'this_month':'This month','last_month':'Last month','this_year':'This year','custom':'Custom dates'}.entries)
        ChoiceChip(showCheckmark:false,label:Text(e.value),selected:selectedRange==e.key,onSelected:exporting?null:(_)=>selectRange(e.key)),
    ]),
    const SizedBox(height:10),
    Row(children:[const Icon(Icons.calendar_today_outlined,size:16,color:ErpStyle.muted),const SizedBox(width:8),Expanded(child:Text('$start to $end',key:const ValueKey('dashboard-period'),style:Theme.of(context).textTheme.bodySmall))]),
  ]);
  Widget pair(Widget first,Widget second,{double breakpoint=780})=>LayoutBuilder(builder:(context,c){
    if(c.maxWidth<breakpoint){return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[first,const SizedBox(height:16),second]);}
    return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:first),const SizedBox(width:16),Expanded(child:second)]);
  });
  Widget summaryCards(List<(String,String,IconData)> figures)=>LayoutBuilder(builder:(context,c){
    final columns=c.maxWidth>=750?figures.length:c.maxWidth>=440?2:1;
    const tones=[ErpStyle.navy,ErpStyle.brand,Color(0xFF9A651B)];
    const surfaces=[ErpStyle.cool,ErpStyle.mint,Color(0xFFFAEED9)];
    return Wrap(spacing:12,runSpacing:12,children:[
      for(var i=0;i<figures.length;i++)SizedBox(width:(c.maxWidth-(columns-1)*12)/columns,child:Container(
        padding:const EdgeInsets.all(16),
        decoration:BoxDecoration(color:surfaces[i%surfaces.length],borderRadius:BorderRadius.circular(ErpStyle.radius)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Container(width:40,height:40,decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(11)),
            child:Icon(figures[i].$3,color:tones[i%tones.length],size:21)),
          const SizedBox(height:14),
          Text(figures[i].$1,style:Theme.of(context).textTheme.bodySmall?.copyWith(color:ErpStyle.ink,fontWeight:FontWeight.w600)),
          const SizedBox(height:7),FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
            child:Text(figures[i].$2,style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w800,color:ErpStyle.ink))),
        ]),
      )),
    ]);
  });
  Widget valuesTable(List<(String,String)> figures)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    for(var i=0;i<figures.length;i++)...[
      Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Expanded(child:Text(figures[i].$1)),const SizedBox(width:12),Flexible(child:Text(figures[i].$2,textAlign:TextAlign.right,style:const TextStyle(fontWeight:FontWeight.w700))),
      ])),
      if(i<figures.length-1)const Divider(),
    ],
  ]);
  Widget detailTable(List<ReportRow> rows,List<(String,String,bool)> columns){
    if(rows.isEmpty)return const Padding(padding:EdgeInsets.symmetric(vertical:16),child:Text('No matching records.'));
    return LayoutBuilder(builder:(context,c)=>SingleChildScrollView(scrollDirection:Axis.horizontal,child:ConstrainedBox(
      constraints:BoxConstraints(minWidth:c.maxWidth),child:DataTable(
        columns:[for(final col in columns)DataColumn(label:Text(col.$2),numeric:col.$3)],
        rows:[for(final r in rows)DataRow(cells:[
          for(final col in columns)DataCell(col.$3?Text(_money(r[col.$1])):ConstrainedBox(constraints:const BoxConstraints(maxWidth:230),child:Text((r[col.$1]?.toString()??'').replaceAll('_',' '),maxLines:2,overflow:TextOverflow.ellipsis))),
        ])],
      ),
    )));
  }
  Widget attentionLine(String title,int count,VoidCallback? action)=>ListTile(
    contentPadding:EdgeInsets.zero,title:Text(title),
    leading:Icon(count==0?Icons.check_circle_outline:Icons.info_outline,color:count==0?Colors.teal:ErpStyle.brand),
    trailing:Row(mainAxisSize:MainAxisSize.min,children:[
      Text('$count',style:const TextStyle(fontWeight:FontWeight.w700,fontSize:16)),
      if(action!=null)...[const SizedBox(width:8),const Icon(Icons.chevron_right,size:18)],
    ]),
    onTap:action,
  );
  Future<void> showMissingLpos(List<ReportRow> rows) async{
    final open=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Variations without LPO'),
      content:SizedBox(width:680,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(rows.isEmpty)const Text('No outstanding variation LPOs.'),
        for(final r in rows)ListTile(contentPadding:EdgeInsets.zero,title:Text('${r['quote_number']} · ${r['subject']}'),subtitle:Text('${r['project_name']} · ${_money(r['total_fils'])}')),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Close')),
        if(widget.onNavigate!=null)FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Open projects'))],
    ));
    if(open==true&&mounted)widget.onNavigate?.call('projects');
  }
  Widget dashboard(ReportRow r,ReportRow current,ReportRow period){
    final attention=reportSection(r,'attention'),activity=reportRows(r,'activity').take(2).toList(),missingLpos=reportRows(r,'missing_variation_lpos');
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      EditorPanel(title:'Period overview',description:'Invoices, payments and expenses for your selected period.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[Expanded(child:rangeSelector()),const SizedBox(width:8),IconButton(onPressed:load,icon:const Icon(Icons.refresh),tooltip:'Refresh dashboard')]),
        if(error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(error!,style:const TextStyle(color:Colors.red))),
        const SizedBox(height:20),
        summaryCards([
          ('Total invoiced',_money(period['billed_gross_fils']),Icons.description_outlined),
          ('Payments received',_money(period['received_fils']),Icons.payments_outlined),
          ('Total expenses',_money(period['expense_gross_fils']),Icons.receipt_long_outlined),
        ]),
        const SizedBox(height:12),Text('Invoice and expense amounts include VAT. Applicable credits and reversals are included.',style:Theme.of(context).textTheme.bodySmall),
      ])),
      const SizedBox(height:18),
      EditorPanel(title:'Current position',description:'All dates · ${current['project_count']??0} active projects',child:summaryCards([
        ('Ongoing projects','${current['ongoing_count']??0}',Icons.folder_open_outlined),
        ('Outstanding payments',_money(current['outstanding_fils']),Icons.account_balance_wallet_outlined),
      ])),
      const SizedBox(height:18),
      EditorPanel(title:'Monthly document activity',description:'Number of quotations and invoices by month.',child:MonthlyDocumentChart(
        months:reportRows(r,'monthly_submissions'),end:end,
      )),
      const SizedBox(height:18),
      pair(
        EditorPanel(title:'Need attention',description:'Current items requiring follow-up · all dates',child:Column(children:[
          attentionLine('Variations without LPO',missingLpos.length,()=>showMissingLpos(missingLpos)),
          const Divider(),
          attentionLine('Unpaid invoices',reportFils(attention['unpaid_invoices']),widget.onNavigate==null?null:()=>widget.onNavigate!('finance')),
          const Divider(),
          attentionLine('Material purchases not fully allocated',reportFils(attention['unallocated_expenses']),widget.onNavigate==null?null:()=>widget.onNavigate!('expenses')),
        ])),
        EditorPanel(title:'Recent activity',description:'Latest updates across your company',child:Column(children:[
          if(activity.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:18),child:Text('No activity yet. Add a project to get started.')),
          for(var i=0;i<activity.length;i++)...[
            ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.history,color:ErpStyle.muted),title:Text(activity[i]['title'].toString()),subtitle:Text('${activity[i]['detail']}\n${activityDate(activity[i]['at'])}')),
            if(i<activity.length-1)const Divider(),
          ],
        ])),
      ),
      if(widget.onNavigate!=null)...[
        const SizedBox(height:18),
        EditorPanel(title:'Quick access',child:Wrap(spacing:10,runSpacing:10,children:[
          OutlinedButton.icon(onPressed:()=>widget.onNavigate!('projects'),icon:const Icon(Icons.folder_open),label:const Text('Manage projects')),
          OutlinedButton.icon(onPressed:()=>widget.onNavigate!('finance'),icon:const Icon(Icons.payments_outlined),label:const Text('Manage payments')),
          OutlinedButton.icon(onPressed:()=>widget.onNavigate!('expenses'),icon:const Icon(Icons.receipt_long_outlined),label:const Text('Manage expenses')),
        ])),
      ],
    ]);
  }
  String activityDate(Object? value){
    final d=DateTime.tryParse(value?.toString()??'');
    return d==null?'':_date(d.toUtc().add(const Duration(hours:4)));
  }
  List<ReportRow> filteredRows(List<ReportRow> rows){
    final query=search.text.trim().toLowerCase();
    return rows.where((r)=>['name','project_number','customer','status'].map((key)=>r[key]??'').join(' ').toLowerCase().contains(query)).toList();
  }
  Widget searchableTable(String title,String description,List<ReportRow> rows,List<(String,String,bool)> columns){
    final filtered=filteredRows(rows);
    return EditorPanel(title:title,description:description,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      TextField(controller:search,decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:tab=='Projects'?'Search project or customer':'Search customer',suffixIcon:search.text.isEmpty?null:IconButton(tooltip:'Clear report search',onPressed:()=>setState(()=>search.clear()),icon:const Icon(Icons.close))),onChanged:(_)=>setState((){})),
      const SizedBox(height:12),Text('Showing ${filtered.length} of ${rows.length}',style:Theme.of(context).textTheme.bodySmall),const SizedBox(height:10),
      detailTable(filtered,columns),
    ]));
  }
  Widget unpaidInvoices(ReportRow report){
    if(!report.containsKey('unpaid_invoices'))return const EditorPanel(title:'Unpaid invoices',child:Text('Invoice balances unavailable. Refresh to retry.'));
    final all=reportRows(report,'unpaid_invoices');
    final q=search.text.trim().toLowerCase();
    final rows=all.where((r)=>['customer','project','project_number','invoice_number'].map((k)=>r[k]??'').join(' ').toLowerCase().contains(q)).toList();
    int outstanding(List<ReportRow> list)=>list.fold<int>(0,(sum,r)=>sum+reportFils(r['outstanding_fils']));
    final groups=<String,List<ReportRow>>{};
    for(final r in rows){
      groups.putIfAbsent(r['customer_id'].toString(),()=>[]).add(r);
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      EditorPanel(title:'Unpaid invoices',description:'Current outstanding balances · all dates · includes partial payments and tax invoices.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        summaryCards([
          ('Unpaid invoice count','${all.length}',Icons.description_outlined),
          ('Total outstanding',_money(outstanding(all)),Icons.account_balance_wallet_outlined),
        ]),
        const SizedBox(height:16),
        TextField(controller:search,onChanged:(_)=>setState((){}),decoration:InputDecoration(
          prefixIcon:const Icon(Icons.search),labelText:'Search customer, project or invoice number',
          suffixIcon:search.text.isEmpty?null:IconButton(tooltip:'Clear report search',onPressed:()=>setState(()=>search.clear()),icon:const Icon(Icons.close)),
        )),
        const SizedBox(height:10),
        Text('Showing ${rows.length} of ${all.length} invoices · ${_money(outstanding(rows))} outstanding',style:Theme.of(context).textTheme.bodySmall),
        if(rows.isEmpty)const Padding(padding:EdgeInsets.only(top:16),child:Text('No matching unpaid invoices.')),
      ])),
      for(final group in groups.values)...[
        const SizedBox(height:16),
        EditorPanel(title:group.first['customer'].toString(),description:'${group.length} unpaid invoices · ${_money(outstanding(group))} outstanding',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          for(final project in groupByProject(group))...[
            Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Wrap(spacing:12,runSpacing:4,crossAxisAlignment:WrapCrossAlignment.center,children:[
              Text('${project.first['project_number']} · ${project.first['project']}',style:const TextStyle(fontWeight:FontWeight.w700)),
              Text(_money(outstanding(project)),style:const TextStyle(color:ErpStyle.brand,fontWeight:FontWeight.w700)),
            ])),
            detailTable(project,[
              ('invoice_number','Invoice no.',false),('invoice_date','Date',false),('kind','Type',false),
              ('effective_total_fils','Invoice amount',true),('paid_fils','Paid',true),('outstanding_fils','Outstanding',true),
            ]),
            const Divider(),
          ],
        ])),
      ],
      const SizedBox(height:10),
      const Text('Paid amounts are allocated receipts only. Unallocated customer credit is not deducted from individual invoices.',style:TextStyle(fontSize:12,color:ErpStyle.muted)),
    ]);
  }
  @override
  Widget build(BuildContext context){
    final r=data;
    if(loading)return const WorkspaceLoadingPanel(title:'Loading financial overview');
    if(r==null)return EditorPanel(title:'Report unavailable',child:Column(children:[Text(error??'Could not load report.'),const SizedBox(height:12),OutlinedButton(onPressed:load,child:const Text('Retry'))]));
    final current=reportSection(r,'current'),period=reportSection(r,'period');
    final projects=reportRows(r,'projects'),customers=reportRows(r,'customers');
    if(widget.projectId!=null){
      final matches=projects.where((p)=>p['id']==widget.projectId);
      if(matches.isEmpty)return const Text('Project financial summary unavailable.');
      final p=matches.first;
      return EditorPanel(title:'Project summary',description:'Current totals for this project · all dates',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        valuesTable([
          ('Contract value (excl. VAT)',_money(p['contract_net_fils'])),
          ('Invoiced (incl. VAT)',_money(p['billed_gross_fils'])),
          ('Payments allocated',_money(p['allocated_fils'])),
          ('Outstanding payments',_money(p['outstanding_fils'])),
          ('Material costs',_money(p['material_cost_fils'])),
          ('Remaining to invoice (excl. VAT)',_money(p['unbilled_net_fils'])),
        ]),
        const SizedBox(height:12),Align(alignment:Alignment.centerRight,child:OutlinedButton(onPressed:load,child:const Text('Refresh summary'))),
      ]));
    }
    if(!widget.reportMode)return dashboard(r,current,period);
    final periodTab=tab=='Summary'||tab=='Expenses'||tab=='VAT';
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      EditorPanel(title:'Financial reports',description:'Choose a report. Excel includes the full company report and is not restricted by text search.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:8,runSpacing:8,children:[
          for(final t in ['Summary','Projects','Customers','Unpaid Invoices','Expenses','VAT'])ChoiceChip(showCheckmark:false,label:Text(t),selected:tab==t,onSelected:exporting?null:(_)=>setState((){tab=t;search.clear();})),
        ]),
        const SizedBox(height:16),
        if(periodTab)rangeSelector()else const Text('Current balances · all dates'),
        const SizedBox(height:16),
        Wrap(spacing:10,runSpacing:10,crossAxisAlignment:WrapCrossAlignment.center,children:[
          OutlinedButton.icon(onPressed:exporting?null:load,icon:const Icon(Icons.refresh),label:const Text('Refresh report')),
          FilledButton.icon(onPressed:exporting?null:export,icon:const Icon(Icons.download),label:const Text('Export full Excel')),
        ]),
        if(!periodTab)...[const SizedBox(height:8),Text('Excel reporting period: $start to $end',style:Theme.of(context).textTheme.bodySmall)],
        if(error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(error!,style:const TextStyle(color:Colors.red))),
        if(exporting)const LinearProgressIndicator(),
      ])),
      const SizedBox(height:18),
      if(tab=='Summary')...[
        pair(
          EditorPanel(title:'Current position',description:'All dates',child:valuesTable([
            ('Total projects','${current['project_count']??0}'),
            ('Ongoing projects','${current['ongoing_count']??0}'),
            ('Approved contract value (excl. VAT)',_money(current['contract_net_fils'])),
            ('Outstanding payments',_money(current['outstanding_fils'])),
            ('Customer credit not yet allocated',_money(current['credit_fils'])),
          ])),
          EditorPanel(title:'Period summary',description:'$start to $end',child:valuesTable([
            ('Total invoiced (incl. VAT)',_money(period['billed_gross_fils'])),
            ('Payments received',_money(period['received_fils'])),
            ('Total expense invoices (incl. VAT)',_money(period['expense_gross_fils'])),
          ])),
        ),
        const SizedBox(height:10),Text('Amounts include applicable credits and reversals.',style:Theme.of(context).textTheme.bodySmall),
      ]else if(tab=='Projects')...[
        searchableTable('Project report','All dates · Includes retained financial balances of removed projects. Material costs exclude company overhead.',projects,[
          ('project_number','Project no.',false),('name','Project',false),('customer','Customer',false),('status','Status',false),
          ('contract_net_fils','Contract excl. VAT',true),('billed_gross_fils','Invoiced incl. VAT',true),
          ('allocated_fils','Received / allocated',true),('material_cost_fils','Material costs',true),('outstanding_fils','Outstanding',true),
        ]),
      ]else if(tab=='Customers')...[
        searchableTable('Customer report','All dates · Includes retained financial balances and unallocated customer credit.',customers,[
          ('name','Customer',false),('billed_gross_fils','Invoiced incl. VAT',true),
          ('received_fils','Received',true),('invoice_outstanding_fils','Unpaid invoices',true),('account_balance_fils','Account balance',true),
        ]),
      ]else if(tab=='Unpaid Invoices')...[
        unpaidInvoices(r),
      ]else if(tab=='Expenses')...[
        pair(
          EditorPanel(title:'Expense report',description:'Selected period. Recorded cost excludes VAT marked recoverable.',child:valuesTable([
            ('Admin costs',_money(period['admin_cost_fils'])),('Material costs',_money(period['material_purchase_cost_fils'])),
            ('Total recorded costs',_money(reportFils(period['admin_cost_fils'])+reportFils(period['material_purchase_cost_fils']))),
            ('Total expense invoices (incl. VAT)',_money(period['expense_gross_fils'])),
          ])),
          EditorPanel(title:'Monthly expenses',description:'Recorded costs for the selected period.',child:detailTable(reportRows(r,'months'),[('month','Month',false),('expense_cost_fils','Recorded costs',true)])),
        ),
        if(widget.onNavigate!=null)...[const SizedBox(height:12),Align(alignment:Alignment.centerRight,child:OutlinedButton(onPressed:()=>widget.onNavigate!('expenses'),child:const Text('Open expense register')))],
      ]else...[
        EditorPanel(title:'VAT summary',description:'Selected period · Review only, not a VAT return.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          valuesTable([
            ('VAT on normal invoices',_money(period['invoice_vat_fils'])),('VAT on tax invoices',_money(period['tax_invoice_vat_fils'])),
            ('VAT on purchases',_money(period['purchase_vat_fils'])),('VAT marked recoverable',_money(period['marked_recoverable_vat_fils'])),
          ]),
          const SizedBox(height:12),Text('Confirm tax points and recovery eligibility before filing.',style:Theme.of(context).textTheme.bodySmall),
        ])),
      ],
    ]);
  }
}
