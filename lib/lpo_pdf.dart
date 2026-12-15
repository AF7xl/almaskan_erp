import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'quote_math.dart';

/// Commercial order only, not a tax invoice. The issuing company and all
/// amounts come from the saved immutable order revision.
Future<Uint8List> buildSupplierLpoPdf(Map<String,dynamic> order) async {
  if(order['direction']!='issued'||order['status']!='recorded'){
    throw StateError('Only a recorded supplier order can be exported.');
  }
  final issuer=order['issuer_snapshot'] as Map;
  final items=List<Map<String,dynamic>>.from(order['items'] as List);
  final net=order['net_fils'] as int,vat=order['vat_fils'] as int;
  if(items.isEmpty||items.fold<int>(0,(sum,item)=>sum+(item['amount_fils'] as int))!=net){
    throw StateError('Order amount mismatch.');
  }
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final pdf=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  final brand=PdfColor.fromHex('#651E30');
  pw.Widget pair(String label,String value)=>pw.Padding(padding:const pw.EdgeInsets.only(bottom:5),child:pw.Row(
    crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      pw.SizedBox(width:112,child:pw.Text(label,style:pw.TextStyle(fontWeight:pw.FontWeight.bold))),
      pw.Expanded(child:pw.Text(value)),
    ]));
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(32),maxPages:100,
    footer:(context)=>pw.Column(children:[pw.Divider(),pw.Text('Local purchase order - not a tax invoice | Page ${context.pageNumber} of ${context.pagesCount}',style:const pw.TextStyle(fontSize:8))]),
    build:(_)=>[
      pw.Text(issuer['legal_name']?.toString()??'',style:pw.TextStyle(color:brand,fontSize:18,fontWeight:pw.FontWeight.bold)),
      pw.Text(issuer['address']?.toString()??''),
      if((issuer['trn']?.toString()??'').isNotEmpty)pw.Text('TRN: ${issuer['trn']}'),
      pw.SizedBox(height:18),
      pw.Text('LOCAL PURCHASE ORDER',style:pw.TextStyle(color:brand,fontSize:22,fontWeight:pw.FontWeight.bold)),
      pw.Divider(color:brand),
      pair('Order reference',order['reference'].toString()),
      pair('Revision',order['revision'].toString()),
      pair('Order date',order['order_date'].toString()),
      pair('Supplier',order['counterparty'].toString()),
      pair('Scope',order['description'].toString()),
      pw.SizedBox(height:12),
      pw.TableHelper.fromTextArray(
        headers:['Description','Qty','Unit','Rate (AED)','Amount (AED)'],
        data:[for(final item in items)[item['description'].toString(),item['quantity'].toString(),item['unit'].toString(),item['rate'].toString(),quoteMoney(item['amount_fils'] as int)]],
        headerDecoration:pw.BoxDecoration(color:brand),
        headerStyle:pw.TextStyle(color:PdfColors.white,fontWeight:pw.FontWeight.bold,fontSize:9),
        cellStyle:const pw.TextStyle(fontSize:9),
        columnWidths:{0:const pw.FlexColumnWidth(4),1:const pw.FlexColumnWidth(1),2:const pw.FlexColumnWidth(1),3:const pw.FlexColumnWidth(1.4),4:const pw.FlexColumnWidth(1.6)},
        cellAlignments:{1:pw.Alignment.centerRight,3:pw.Alignment.centerRight,4:pw.Alignment.centerRight},
      ),
      pw.SizedBox(height:16),
      pw.Align(alignment:pw.Alignment.centerRight,child:pw.SizedBox(width:260,child:pw.Column(children:[
        pair('Subtotal','AED ${quoteMoney(net)}'),pair('VAT','AED ${quoteMoney(vat)}'),pw.Divider(),pair('Total','AED ${quoteMoney(net+vat)}'),
      ]))),
      pw.SizedBox(height:20),
      pw.Text('Authorized signature: __________________________'),
    ],
  ));
  return pdf.save();
}
