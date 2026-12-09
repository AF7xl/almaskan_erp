import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'report_export.dart';

typedef ReportLoader=Future<ReportRow> Function(int companyId,String start,String end);
Future<ReportRow> loadFinancialReport(int companyId,String start,String end) async{
  final r=await Supabase.instance.client.rpc('erp_financial_report',params:{'p_company':companyId,'p_start':start,'p_end':end});
  if(r==null)throw StateError('Report unavailable');
  return Map<String,dynamic>.from(r as Map);
}
DateTime _today()=>DateTime.now().toUtc().add(const Duration(hours:4));
String _date(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
String _money(Object? v)=>'AED ${quoteMoney(reportFils(v))}';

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
  late String start='${_today().year}-01-01',end=_date(_today());
  ReportRow? data;
  bool loading=true,exporting=false;
  String? error;
  int generation=0;
  String tab='Overview';
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    if(!mounted)return;
    final run=++generation;
    setState((){loading=true;error=null;data=null;});
    try{
      final r=await widget.loader(widget.companyId,start,end);
      if(mounted&&run==generation)setState((){data=r;loading=false;});
    }catch(_){if(mounted&&run==generation)setState((){loading=false;error='Could not load the financial report. Refresh to retry.';});}
  }
  Future<void> choose(bool first) async{
    final d=await showDatePicker(context:context,initialDate:DateTime.parse(first?start:end),firstDate:DateTime(2000),lastDate:_today());
    if(d==null||!mounted)return;
    final a=first?_date(d):start,b=first?end:_date(d);
    if(a.compareTo(b)>0||DateTime.parse(b).difference(DateTime.parse(a)).inDays>731){
      setState(()=>error='Select a valid date range of at most 731 days.');return;
    }
    setState((){start=a;end=b;});
    await load();
  }
  Future<void> export() async{
    if(data==null||exporting)return;
    setState(()=>exporting=true);
    try{await saveFinancialWorkbook(data!,widget.companyName);}
    catch(_){if(mounted)setState(()=>error='Excel export failed.');}
    finally{if(mounted)setState(()=>exporting=false);}
  }
  Widget metrics(ReportRow values,Map<String,String> labels)=>LayoutBuilder(builder:(context,c){
    final columns=c.maxWidth>=840?4:c.maxWidth>=480?2:1;
    return Wrap(spacing:10,runSpacing:10,children:[
      for(final e in labels.entries)SizedBox(width:(c.maxWidth-(columns-1)*10)/columns,
        child:Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(e.value,style:Theme.of(context).textTheme.bodySmall),
          const SizedBox(height:6),Text(_money(values[e.key]),style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.bold,color:const Color(0xFF501425))),
        ])))),
    ]);
  });
  Widget heading(String title,String detail)=>Padding(padding:const EdgeInsets.only(top:18,bottom:8),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(title,style:Theme.of(context).textTheme.titleLarge),Text(detail,style:Theme.of(context).textTheme.bodySmall),
  ]));
  Widget trends(List<ReportRow> rows){
    final maximum=rows.fold<int>(1,(m,r)=>max(m,monthMetrics.keys.fold<int>(0,(s,k)=>max(s,reportFils(r[k]).abs()))));
    const colors=[Color(0xFF853749),Color(0xFF287D72),Color(0xFFB88B50)];
    return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(spacing:12,runSpacing:6,children:[for(var i=0;i<monthMetrics.length;i++)Row(mainAxisSize:MainAxisSize.min,children:[
        Container(width:10,height:10,color:colors[i]),const SizedBox(width:5),Text(monthMetrics.values.elementAt(i)),
      ])]),
      const SizedBox(height:12),
      for(final r in rows)...[
        Text(r['month'].toString().substring(0,7),style:const TextStyle(fontWeight:FontWeight.bold)),
        for(var i=0;i<monthMetrics.length;i++)Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Row(children:[
          Expanded(child:LinearProgressIndicator(value:(reportFils(r[monthMetrics.keys.elementAt(i)]).abs()/maximum).clamp(0.0,1.0).toDouble(),color:colors[i],backgroundColor:Colors.black12,minHeight:9)),
          const SizedBox(width:10),SizedBox(width:120,child:Text(_money(r[monthMetrics.keys.elementAt(i)]),textAlign:TextAlign.right,style:Theme.of(context).textTheme.bodySmall)),
        ])),
        const SizedBox(height:8),
      ],
    ])));
  }
  Widget detailTable(List<ReportRow> rows,Map<String,String> labels,{required bool projects}){
    if(rows.isEmpty)return const Padding(padding:EdgeInsets.all(16),child:Text('No records yet.'));
    return Card(child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:DataTable(
      columns:[DataColumn(label:Text(projects?'Project':'Customer')),for(final e in labels.values)DataColumn(label:Text(e),numeric:true)],
      rows:[for(final r in rows)DataRow(cells:[
        DataCell(Text(projects?'${r['project_number']} · ${r['name']}':r['name'].toString())),
        for(final k in labels.keys)DataCell(Text(_money(r[k]))),
      ])],
    )));
  }
  @override
  Widget build(BuildContext context){
    final r=data;
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    if(r==null)return Column(children:[Text(error??'Report unavailable.'),OutlinedButton(onPressed:load,child:const Text('Retry'))]);
    final current=reportSection(r,'current'),period=reportSection(r,'period');
    final projects=reportRows(r,'projects'),customers=reportRows(r,'customers');
    if(widget.projectId!=null){
      final matches=projects.where((p)=>p['id']==widget.projectId);
      if(matches.isEmpty)return const Text('Project financial summary unavailable.');
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        heading('Project financial summary','Current lifetime amounts; excluding company overhead.'),
        metrics(matches.first,projectMetrics),
        const Text('Billed net less recorded material cost is not final project profit. Labour, overhead, timing and unrecorded costs are not included.'),
        Align(alignment:Alignment.centerRight,child:OutlinedButton(onPressed:load,child:const Text('Refresh summary'))),
      ]);
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(spacing:8,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
        OutlinedButton(onPressed:exporting?null:()=>choose(true),child:Text('From $start')),
        OutlinedButton(onPressed:exporting?null:()=>choose(false),child:Text('To $end')),
        IconButton(onPressed:exporting?null:load,icon:const Icon(Icons.refresh),tooltip:'Refresh report'),
        if(widget.reportMode)FilledButton.icon(onPressed:exporting?null:export,icon:const Icon(Icons.download),label:const Text('Export Excel')),
      ]),
      if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
      if(exporting)const LinearProgressIndicator(),
      if(widget.reportMode)Wrap(spacing:8,children:[
        for(final t in ['Overview','Project analysis','Customer balances','VAT review'])ChoiceChip(label:Text(t),selected:tab==t,onSelected:(_)=>setState(()=>tab=t)),
      ]),
      if(tab=='Overview')...[
        heading('Current financial position','Lifetime totals as of refresh; date range does not change these balances.'),
        Text('${current['ongoing_count']??0} ongoing projects · ${current['project_count']??0} total projects'),
        const SizedBox(height:8),
        metrics(current,currentMetrics),
        if(widget.onNavigate!=null)Wrap(spacing:8,children:[
          OutlinedButton(onPressed:()=>widget.onNavigate!('finance'),child:const Text('View payments')),
          OutlinedButton(onPressed:()=>widget.onNavigate!('projects'),child:const Text('View projects')),
          OutlinedButton(onPressed:()=>widget.onNavigate!('reports'),child:const Text('View reports')),
        ]),
        heading('Selected period','Issued invoice dates, receipt dates and expense dates. Not cash flow or statutory profit.'),
        metrics(period,periodMetrics),
        heading('Monthly movements','Billed net, receipts and recorded cost are distinct measurements. Bar length shows magnitude; negative labels indicate net credits or reversals.'),
        trends(reportRows(r,'months')),
      ]else if(tab=='Project analysis')...[
        heading('Project financial analysis','Current lifetime totals; variation values included in approved contract.'),
        detailTable(projects,projectMetrics,projects:true),
        const Text('Material margin excludes company overhead and other unrecorded costs.'),
      ]else if(tab=='Customer balances')...[
        heading('Customer balances','Current balances, including unallocated credits. No fixed payment terms or ageing assumptions.'),
        detailTable(customers,customerMetrics,projects:false),
      ]else...[
        heading('VAT review','Document-date summary only. Not a VAT return or payable-tax calculation.'),
        metrics(period,vatMetrics),
        const Text('Normal and tax invoice VAT are displayed separately. Verify tax points, eligibility, corrections and supporting documents before submission.'),
      ],
    ]);
  }
}
