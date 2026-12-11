import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'report_export.dart';
import 'erp_theme.dart';

const _dubaiOffset=Duration(hours:4);
const _months=['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
String _monthKey(DateTime d)=>'${d.year}-${d.month.toString().padLeft(2,'0')}';

/// Rolling twelve calendar months, through the selected end date, UAE time.
/// Query bounds are UTC and the upper bound is exclusive.
(DateTime,DateTime) monthlySubmissionWindow(String end){
  final d=DateTime.parse(end);
  return (DateTime.utc(d.year,d.month-11,1).subtract(_dubaiOffset),
    DateTime.utc(d.year,d.month,d.day+1).subtract(_dubaiOffset));
}
List<ReportRow> monthlyDocumentCounts(String end,List<ReportRow> quotes,List<ReportRow> invoices){
  final d=DateTime.parse(end),window=monthlySubmissionWindow(end);
  final result=<String,ReportRow>{};
  for(var i=0;i<12;i++){
    final month=DateTime.utc(d.year,d.month-11+i,1);
    final key=_monthKey(month);
    result[key]={'month':key,'quotations':0,'invoices':0};
  }
  void count(List<ReportRow> rows,String field){
    final seen=<String>{};
    for(final r in rows){
      final id=r['id']?.toString();
      final at=DateTime.tryParse(r['issued_at']?.toString()??'')?.toUtc();
      if(id==null||at==null||at.isBefore(window.$1)||!at.isBefore(window.$2)||!seen.add(id))continue;
      final bucket=result[_monthKey(at.add(_dubaiOffset))];
      if(bucket!=null)bucket[field]=(bucket[field] as int)+1;
    }
  }
  count(quotes,'quotations');count(invoices,'invoices');
  return result.values.toList();
}
String _monthLabel(Object? key){
  final d=DateTime.tryParse('${key??''}-01');
  return d==null?'': '${_months[d.month-1]} ${d.year.toString().substring(2)}';
}
class MonthlyDocumentChart extends StatelessWidget{
  const MonthlyDocumentChart({super.key,required this.months,required this.end});
  final List<ReportRow> months;
  final String end;
  static const quoteColor=ErpStyle.brand;
  static const invoiceColor=Color(0xFF14877F);
  static const plotHeight=168.0;
  int count(ReportRow row,String key)=>math.max(0,reportFils(row[key]));
  Widget legend(String label,Color color)=>Row(mainAxisSize:MainAxisSize.min,children:[
    Container(width:11,height:11,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(3))),
    const SizedBox(width:6),Text(label,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600)),
  ]);
  Widget bar(int n,int ceiling,Color color)=>SizedBox(width:25,height:plotHeight+20,child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
    if(n>0)Text('$n',style:TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:color)),
    Container(width:20,height:plotHeight*n/ceiling,decoration:BoxDecoration(
      color:color,borderRadius:const BorderRadius.vertical(top:Radius.circular(4)),
    )),
  ]));
  @override
  Widget build(BuildContext context){
    if(months.isEmpty)return const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('Monthly document counts unavailable.'));
    final quotes=months.fold<int>(0,(s,r)=>s+count(r,'quotations'));
    final invoices=months.fold<int>(0,(s,r)=>s+count(r,'invoices'));
    final peak=months.fold<int>(0,(s,r)=>math.max(s,math.max(count(r,'quotations'),count(r,'invoices'))));
    final step=math.max(1,(peak/4).ceil()),ceiling=step*4;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(spacing:24,runSpacing:12,children:[
        Column(crossAxisAlignment:CrossAxisAlignment.start,children:[legend('Quotations & variations',quoteColor),const SizedBox(height:4),Text('$quotes',style:const TextStyle(fontSize:26,fontWeight:FontWeight.w800,color:quoteColor))]),
        Column(crossAxisAlignment:CrossAxisAlignment.start,children:[legend('Invoices & tax invoices',invoiceColor),const SizedBox(height:4),Text('$invoices',style:const TextStyle(fontSize:26,fontWeight:FontWeight.w800,color:invoiceColor))]),
      ]),
      const SizedBox(height:8),
      Text('${_monthLabel(months.first['month'])} – ${_monthLabel(months.last['month'])} · through $end',style:Theme.of(context).textTheme.bodySmall),
      const SizedBox(height:16),
      LayoutBuilder(builder:(context,c)=>SingleChildScrollView(scrollDirection:Axis.horizontal,child:SizedBox(
        width:math.max(c.maxWidth,months.length*64.0+44),
        child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          SizedBox(width:40,height:plotHeight+20,child:Stack(children:[
            for(var i=0;i<=4;i++)Positioned(top:12+plotHeight*i/4,right:6,child:Text('${ceiling-step*i}',style:const TextStyle(fontSize:10,color:ErpStyle.muted))),
          ])),
          Expanded(child:Column(children:[
            SizedBox(height:plotHeight+20,child:Stack(children:[
              for(var i=0;i<=4;i++)Positioned(top:20+plotHeight*i/4-(i==4?1:0),left:0,right:0,child:const Divider(height:1,thickness:1,color:ErpStyle.line)),
              Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
                for(final r in months)Expanded(child:Tooltip(
                  message:'${_monthLabel(r['month'])}: ${count(r,'quotations')} quotations, ${count(r,'invoices')} invoices',
                  child:Semantics(label:'${_monthLabel(r['month'])}, ${count(r,'quotations')} quotations and ${count(r,'invoices')} invoices',child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                    bar(count(r,'quotations'),ceiling,quoteColor),const SizedBox(width:3),
                    bar(count(r,'invoices'),ceiling,invoiceColor),
                  ])),
                )),
              ]),
            ])),
            const SizedBox(height:8),
            Row(children:[for(final r in months)Expanded(child:Text(_monthLabel(r['month']),textAlign:TextAlign.center,style:const TextStyle(fontSize:11,color:ErpStyle.muted)))]),
          ])),
        ]),
      ))),
      const SizedBox(height:12),
      if(quotes==0&&invoices==0)const Text('No issued documents during this period.'),
      Text('Counts each issued document once, including saved revisions and later cancellations. Drafts excluded. Not a record of actual delivery to customers.',style:Theme.of(context).textTheme.bodySmall),
    ]);
  }
}
