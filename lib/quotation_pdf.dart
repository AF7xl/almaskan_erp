import 'document_archive.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'quote_math.dart';

Future<void> saveQuotationPdf(Map<String,dynamic> quote)=>exportArchivedPdf(quote,'quote',quote['quote_number'] as String,() async {
  final assets=await DocumentAssets.fromSnapshot(quote['company_snapshot'] as Map);
  return buildQuotationPdf(quote,assets:assets);
});

Future<Uint8List> buildQuotationPdf(Map<String,dynamic> quote,{DocumentAssets assets=const DocumentAssets()}) async {
  final company=Map<String,dynamic>.from(quote['company_snapshot'] as Map);
  final customer=Map<String,dynamic>.from(quote['customer_snapshot'] as Map);
  final project=Map<String,dynamic>.from(quote['project_snapshot'] as Map);
  final lines=(quote['lines'] as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final pdf=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  final number=quote['quote_number'] as String;
  final issued=DateTime.parse(quote['issued_at'] as String).toUtc().add(const Duration(hours:4));
  final date='${issued.day.toString().padLeft(2,'0')}/${issued.month.toString().padLeft(2,'0')}/${issued.year}';
  String field(Map<String,dynamic> row,String key)=>row[key]?.toString()??'';
  String money(String key)=>quoteMoney((quote[key] as num).toInt());
  final ink=PdfColor.fromHex('#501425');
  final title=quote['kind']=='variation'?'VARIATION QUOTATION':'QUOTATION';
  pw.Widget line(String label,String value)=>pw.Padding(padding:const pw.EdgeInsets.only(bottom:4),child:pw.Row(
    crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.SizedBox(width:75,child:pw.Text(label)),pw.Expanded(child:pw.Text(value))]));
  pw.Widget totalRow(String label,String value,{bool strong=false})=>pw.Padding(padding:const pw.EdgeInsets.symmetric(vertical:4),child:pw.Row(
    mainAxisAlignment:pw.MainAxisAlignment.end,children:[
      pw.SizedBox(width:150,child:pw.Text(label,style:pw.TextStyle(fontWeight:strong?pw.FontWeight.bold:pw.FontWeight.normal))),
      pw.SizedBox(width:105,child:pw.Text(value,textAlign:pw.TextAlign.right,style:pw.TextStyle(fontWeight:strong?pw.FontWeight.bold:pw.FontWeight.normal))),
    ]));
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(30),maxPages:100,
    header:(context)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
      pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        if(assets.logo!=null)pw.Padding(padding:const pw.EdgeInsets.only(right:10),child:pw.Image(assets.logo!,width:55,height:55,fit:pw.BoxFit.contain)),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          pw.Text(field(company,'legal_name'),style:pw.TextStyle(fontSize:15,fontWeight:pw.FontWeight.bold,color:ink)),
          for(final key in ['address','trn','phone','email'])if(field(company,key).isNotEmpty)pw.Text(key=='trn'?'TRN: ${field(company,key)}':field(company,key)),
        ])),
        pw.SizedBox(width:12),
        pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.end,children:[
          pw.Text(title,style:pw.TextStyle(fontWeight:pw.FontWeight.bold,color:ink,fontSize:15)),
          pw.Text(number),pw.Text(date),
        ]),
      ]),
      pw.Divider(color:ink),
    ]),
    footer:(context)=>pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[pw.Text(number),pw.Text('Page ${context.pageNumber} of ${context.pagesCount}')]),
    build:(context)=>[
      pw.SizedBox(height:10),
      line('To:',field(customer,'name')),
      if(field(customer,'address').isNotEmpty)line('Address:',field(customer,'address')),
      if(field(customer,'trn').isNotEmpty)line('TRN:',field(customer,'trn')),
      if(field(quote,'attention').isNotEmpty)line('Kind att:',field(quote,'attention')),
      line('Project:',field(project,'name')),
      line('Subject:',field(quote,'subject')),
      if(field(quote,'introduction').isNotEmpty)pw.Text(field(quote,'introduction')),
      pw.SizedBox(height:12),
      pw.TableHelper.fromTextArray(
        headers:['#','Description','Qty','Unit','Rate','Amount'],
        data:[for(final row in lines)[row['line_no'].toString(),row['description'].toString(),row['quantity'].toString(),row['unit'].toString(),quoteMoney(((row['rate'] as num)*100).round()),quoteMoney((row['gross_fils'] as num).toInt())]],
        headerStyle:pw.TextStyle(color:PdfColors.white,fontWeight:pw.FontWeight.bold,fontSize:9),
        headerDecoration:pw.BoxDecoration(color:ink),cellStyle:const pw.TextStyle(fontSize:9),
        columnWidths:{0:const pw.FixedColumnWidth(22),1:const pw.FlexColumnWidth(4.5),2:const pw.FlexColumnWidth(1),3:const pw.FlexColumnWidth(0.8),4:const pw.FlexColumnWidth(1.3),5:const pw.FlexColumnWidth(1.5)},
        cellAlignments:{0:pw.Alignment.center,2:pw.Alignment.centerRight,3:pw.Alignment.center,4:pw.Alignment.centerRight,5:pw.Alignment.centerRight},
        cellPadding:const pw.EdgeInsets.all(6),
      ),
      pw.SizedBox(height:8),
      totalRow('Subtotal',money('subtotal_fils')),
      if((quote['discount_fils'] as num)>0)totalRow('Discount',money('discount_fils')),
      totalRow('Taxable amount',money('net_fils')),
      totalRow('VAT (5%)',money('vat_fils')),
      pw.Divider(color:ink),totalRow('TOTAL (AED)',money('total_fils'),strong:true),
      pw.Text('Total in words: ${amountWords((quote['total_fils'] as num).toInt())}',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
      if(field(quote,'notes').isNotEmpty)...[pw.SizedBox(height:12),pw.Text('Notes',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),pw.Text(field(quote,'notes'))],
      if(field(quote,'terms').isNotEmpty)...[pw.SizedBox(height:12),pw.Text('Terms & Conditions',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),pw.Text(field(quote,'terms'))],
      assets.signatureBlock(),pw.Text('Authorized signature',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
    ]));
  return pdf.save();
}
