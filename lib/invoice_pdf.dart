import 'document_archive.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'quote_math.dart';

Future<void> saveInvoicePdf(Map<String,dynamic> row)=>exportArchivedPdf(row,'invoice',row['invoice_number'] as String,() async{
  final assets=await DocumentAssets.fromSnapshot(row['company_snapshot'] as Map);
  return buildInvoicePdf(row,assets:assets);
});

Future<Uint8List> buildInvoicePdf(Map<String,dynamic> row,{DocumentAssets assets=const DocumentAssets()}) async{
  final company=Map<String,dynamic>.from(row['company_snapshot'] as Map);
  final customer=Map<String,dynamic>.from(row['customer_snapshot'] as Map);
  final project=Map<String,dynamic>.from(row['project_snapshot'] as Map);
  final lines=row['lines'] as List;
  final number=row['invoice_number'] as String;
  final tax=row['kind']=='tax_invoice';
  final issued=DateTime.parse(row['issued_at'] as String).toUtc().add(const Duration(hours:4));
  final date='${issued.day.toString().padLeft(2,'0')}/${issued.month.toString().padLeft(2,'0')}/${issued.year}';
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final pdf=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  final ink=PdfColor.fromHex('#501425');
  String value(Map r,String k)=>r[k]?.toString()??'';
  String money(Object? v)=>quoteMoney((v as num).toInt());
  pw.Widget total(String label,String amount)=>pw.Row(mainAxisAlignment:pw.MainAxisAlignment.end,children:[pw.SizedBox(width:140,child:pw.Text(label)),pw.SizedBox(width:105,child:pw.Text(amount,textAlign:pw.TextAlign.right))]);
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(30),maxPages:100,
    header:(_)=>pw.Column(children:[
      pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        if(assets.logo!=null)pw.Padding(padding:const pw.EdgeInsets.only(right:10),child:pw.Image(assets.logo!,width:55,height:55,fit:pw.BoxFit.contain)),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          pw.Text(value(company,'legal_name'),style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:15,color:ink)),
          for(final k in ['address','trn','phone','email'])if(value(company,k).isNotEmpty)pw.Text(k=='trn'?'TRN: ${value(company,k)}':value(company,k)),
        ])),
        pw.SizedBox(width:12),pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.end,children:[
          pw.Text(tax?'TAX INVOICE':'INVOICE',style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:15,color:ink)),
          pw.Text(number),pw.Text(date),
        ]),
      ]),pw.Divider(color:ink),
    ]),
    footer:(c)=>pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[pw.Text(number),pw.Text('Page ${c.pageNumber} of ${c.pagesCount}')]),
    build:(_)=>[
      pw.Text('To: ${value(customer,'name')}'),
      if(value(customer,'address').isNotEmpty)pw.Text(value(customer,'address')),
      if(value(customer,'trn').isNotEmpty)pw.Text('TRN: ${value(customer,'trn')}'),
      pw.Text('Project: ${value(project,'name')}'),
      pw.Text('P.O. / QTN No.: ${[value(project,'lpo_number'),value(row,'quote_number')].where((s)=>s.isNotEmpty).join(' / ')}'),
      pw.Text('Supply date: ${value(row,'supply_date')}'),
      pw.SizedBox(height:8),pw.Text('Subject: ${value(row,'subject')}',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
      pw.SizedBox(height:12),
      pw.TableHelper.fromTextArray(
        headers:['#','Description','Qty / unit','Work %','Rate','Net AED','VAT 5%'],
        data:[for(final l in lines)if((l['charge_fils'] as num)>0||l['work_percent']!=null)[l['line_no'].toString(),l['description'].toString(),'${l['quantity']} ${l['unit']}',l['work_percent']==null?'—':'${l['work_percent']}%${l['billing_mode']=='display'?'*':''}',quoteMoney(((l['rate'] as num)*100).round()),money(l['charge_fils']),money(l['line_vat_fils'])]],
        headerStyle:pw.TextStyle(color:PdfColors.white,fontSize:9,fontWeight:pw.FontWeight.bold),headerDecoration:pw.BoxDecoration(color:ink),
        cellStyle:const pw.TextStyle(fontSize:9),
        columnWidths:{0:const pw.FixedColumnWidth(20),1:const pw.FlexColumnWidth(4),2:const pw.FlexColumnWidth(1.3),3:const pw.FlexColumnWidth(1),4:const pw.FlexColumnWidth(1.2),5:const pw.FlexColumnWidth(1.5),6:const pw.FlexColumnWidth(1.2)},
        cellAlignments:{2:pw.Alignment.centerRight,3:pw.Alignment.center,4:pw.Alignment.centerRight,5:pw.Alignment.centerRight,6:pw.Alignment.centerRight},
        cellPadding:const pw.EdgeInsets.all(5),
      ),
      if(lines.any((l)=>l['billing_mode']=='display'))pw.Text('* Work percentage is informational only; the charge is entered separately.',style:const pw.TextStyle(fontSize:9)),
      if(row['billing_mode']=='installment')pw.Text('Installment: ${row['installment_percent']}% of approved quotation value.'),
      pw.Text('Amounts represent current billing only, after applicable discounts and prior billing. VAT is rounded per billed line.'),
      pw.SizedBox(height:12),
      total('Total taxable amount',money(row['net_fils'])),
      total('VAT (5%)',money(row['vat_fils'])),
      pw.Divider(color:ink),total('TOTAL (AED)',money(row['total_fils'])),
      pw.Text('Total in words: ${amountWords((row['total_fils'] as num).toInt())}'),
      if(value(row,'notes').isNotEmpty)...[pw.SizedBox(height:12),pw.Text('Notes: ${value(row,'notes')}')],
      pw.SizedBox(height:12),pw.Text('Bank details',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
      for(final entry in const {'bank_account_name':'Account name','bank_name':'Bank','bank_account_number':'Account no.','iban':'IBAN','bank_branch':'Branch'}.entries)
        if(value(company,entry.key).isNotEmpty)pw.Text('${entry.value}: ${value(company,entry.key)}'),
      assets.signatureBlock(),pw.Text('Authorized signature'),
    ],
  ));
  return pdf.save();
}
