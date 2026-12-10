import 'package:file_saver/file_saver.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'quote_math.dart';
import 'document_archive.dart';
import 'commercial_document_format.dart';

int _f(Object? v)=>(v as num?)?.toInt()??0;
String _m(Object? v)=>quoteMoney(_f(v));
String _s(Map row,String key)=>row[key]?.toString()??'';
Future<pw.Document> _document() async {
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  return pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
}
pw.Widget _header(Map company,String title,String reference,{DocumentAssets assets=const DocumentAssets()}){
  final ink=PdfColor.fromHex('#501425');
  return pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
    pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      if(assets.logo!=null)pw.Padding(padding:const pw.EdgeInsets.only(right:10),child:pw.Image(assets.logo!,width:55,height:55,fit:pw.BoxFit.contain)),
      pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        pw.Text(_s(company,'legal_name'),style:pw.TextStyle(fontSize:15,fontWeight:pw.FontWeight.bold,color:ink)),
        for(final k in ['address','trn','phone','email'])if(_s(company,k).isNotEmpty)pw.Text(k=='trn'?'TRN: ${_s(company,k)}':_s(company,k)),
      ])),
      pw.SizedBox(width:12),
      pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.end,children:[
        pw.Text(title,style:pw.TextStyle(fontSize:15,fontWeight:pw.FontWeight.bold,color:ink)),pw.Text(reference),
      ]),
    ]),pw.Divider(color:ink),
  ]);
}
pw.Widget _table(List<String> headers,List<List<String>> data,Map<int,pw.Alignment> alignments)=>pw.TableHelper.fromTextArray(
  headers:headers,data:data,headerStyle:pw.TextStyle(color:PdfColors.white,fontWeight:pw.FontWeight.bold,fontSize:9),
  headerDecoration:pw.BoxDecoration(color:PdfColor.fromHex('#501425')),cellStyle:const pw.TextStyle(fontSize:9),
  cellAlignments:alignments,cellPadding:const pw.EdgeInsets.all(6),
);
Future<void> _save(pw.Document pdf,String name) async{
  await FileSaver.instance.saveFile(name:name,bytes:await pdf.save(),fileExtension:'pdf',mimeType:MimeType.custom,customMimeType:'application/pdf');
}
Future<void> saveReceiptVoucher(Map<String,dynamic> receipt,List<Map<String,dynamic>> initialLines)=>exportArchivedPdf(receipt,'receipt',receipt['receipt_number'] as String,() async{
  final assets=await DocumentAssets.fromSnapshot(receipt['company_snapshot'] as Map);
  return buildReceiptVoucher(receipt,initialLines,assets:assets);
});

Future<Uint8List> buildReceiptVoucher(Map<String,dynamic> receipt,List<Map<String,dynamic>> initialLines,{DocumentAssets assets=const DocumentAssets()}) async{
  final pdf=await _document();
  final company=receipt['company_snapshot'] as Map;
  final customer=receipt['customer_snapshot'] as Map;
  final number=_s(receipt,'receipt_number');
  final allocated=initialLines.fold<int>(0,(s,l)=>s+_f(l['amount_fils']));
  final amount=_f(receipt['amount_fils']);
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(32),
    header:(_)=>_header(company,'RECEIPT VOUCHER',number,assets:assets),
    footer:(c)=>pw.Text('Page ${c.pageNumber} of ${c.pagesCount}'),
    build:(_)=>[
      pw.Text('Received from: ${_s(customer,'name')}'),
      pw.Text('Date: ${_s(receipt,'received_date')}'),
      pw.Text('Payment method: ${_s(receipt,'method').replaceAll('_',' ')}'),
      if(_s(receipt,'reference').isNotEmpty)pw.Text('Payment reference: ${_s(receipt,'reference')}'),
      pw.SizedBox(height:16),
      pw.Container(padding:const pw.EdgeInsets.all(14),color:PdfColor.fromHex('#F5E9ED'),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        pw.Text('Amount received'),pw.Text('AED ${_m(amount)}',style:pw.TextStyle(fontSize:22,fontWeight:pw.FontWeight.bold)),
        pw.Text(amountWords(amount)),
      ])),
      pw.SizedBox(height:14),
      pw.Text('Allocation at time of receipt',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
      if(initialLines.isEmpty)pw.Text('No invoice allocation at time of receipt.')
      else _table(['Invoice reference','Allocated AED'],[for(final line in initialLines)[_s(line,'invoice_number'),_m(line['amount_fils'])]],{1:pw.Alignment.centerRight}),
      pw.SizedBox(height:10),
      pw.Text('Initially allocated: AED ${_m(allocated)}'),pw.Text('Initial unallocated credit: AED ${_m(amount-allocated)}'),
      if(_s(receipt,'notes').isNotEmpty)pw.Text('Notes: ${_s(receipt,'notes')}'),
      assets.signatureBlock(),pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[pw.Text('Received by'),pw.Text('Authorized signature')]),
    ],
  ));
  return pdf.save();
}
Future<void> saveStatementPdf(Map company,Map customer,String? projectName,String start,String end,Map statement) async{
  final pdf=await _document();
  final assets=await DocumentAssets.fromSnapshot(company);
  var balance=_f(statement['opening_fils']);
  final rows=<List<String>>[[docDate(start),'Opening balance','','',_m(balance)]];
  for(final e in statement['entries'] as List){
    final debit=_f(e['debit_fils']),credit=_f(e['credit_fils']);
    balance+=debit-credit;
    rows.add([docDate(e['entry_date']),'${_s(e,'reference')}\n${_s(e,'description')}',_m(debit),_m(credit),_m(balance)]);
  }
  rows.add([docDate(end),'TOTAL AMOUNT',_m(statement['debit_fils']),_m(statement['credit_fils']),_m(statement['closing_fils'])]);
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(22),maxPages:200,
    header:(_)=>pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      if(assets.logo!=null)pw.Padding(padding:const pw.EdgeInsets.only(right:18),child:pw.Image(assets.logo!,width:125,height:105,fit:pw.BoxFit.contain)),
      pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        pw.Text(_s(company,'legal_name'),style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:12)),
        for(final k in ['address','trn','phone','email'])if(_s(company,k).isNotEmpty)pw.Text(k=='trn'?'TRN: ${_s(company,k)}':_s(company,k)),
      ])),
    ]),
    footer:(c)=>pw.Column(children:[pw.Divider(color:PdfColors.grey600),pw.Text('Page ${c.pageNumber} of ${c.pagesCount}',style:const pw.TextStyle(fontSize:8))]),
    build:(_)=>[
      pw.SizedBox(height:18),pw.Text('STATEMENT OF ACCOUNT',style:pw.TextStyle(fontSize:17,fontWeight:pw.FontWeight.bold)),
      pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.Text(_s(customer,'name')),pw.Text(_s(customer,'address')),if(projectName!=null)pw.Text(projectName)])),pw.Text('Statement Date : ${docDate(end)}')]),
      pw.SizedBox(height:8),pw.Text('Period: ${docDate(start)} to ${docDate(end)}'),
      pw.SizedBox(height:16),pw.TableHelper.fromTextArray(headers:['DATE','DESCRIPTION','INVOICE AMOUNT','RECEIVED AMOUNT','ACCOUNT BALANCE'],data:rows,headerDecoration:const pw.BoxDecoration(color:PdfColors.grey300),headerStyle:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:9),cellStyle:const pw.TextStyle(fontSize:9),border:pw.TableBorder.all(color:PdfColors.grey500,width:.5),cellAlignments:{2:pw.Alignment.centerRight,3:pw.Alignment.centerRight,4:pw.Alignment.centerRight},columnWidths:{0:const pw.FlexColumnWidth(1.2),1:const pw.FlexColumnWidth(3),2:const pw.FlexColumnWidth(1.3),3:const pw.FlexColumnWidth(1.3),4:const pw.FlexColumnWidth(1.3)},cellPadding:const pw.EdgeInsets.all(5)),
      pw.SizedBox(height:10),pw.Text(projectName==null?'Includes unallocated customer credit.':'Only payments allocated to this project are included.'),
      pw.Text('Negative balance represents customer credit.'),
    ],
  ));
  await _save(pdf,'SOA-${_s(customer,'id')}-${start}_$end');
}

Future<void> saveInvoiceCreditPdf(Map<String,dynamic> credit)=>exportArchivedPdf(credit,'credit',_s(credit,'credit_number'),() async{
  final original=credit['invoice_snapshot'] as Map;
  final assets=await DocumentAssets.fromSnapshot(original['company_snapshot'] as Map);
  return buildInvoiceCreditPdf(credit,assets:assets);
});
Future<Uint8List> buildInvoiceCreditPdf(Map<String,dynamic> credit,{DocumentAssets assets=const DocumentAssets()}) async{
  final original=credit['invoice_snapshot'] as Map,company=original['company_snapshot'] as Map,customer=original['customer_snapshot'] as Map,project=original['project_snapshot'] as Map;
  final pdf=await _document();
  final title=original['kind']=='tax_invoice'?'TAX CREDIT NOTE':'INVOICE CREDIT NOTE';
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(30),
    header:(_)=>_header(company,title,_s(credit,'credit_number'),assets:assets),
    footer:(c)=>pw.Text('Page ${c.pageNumber} of ${c.pagesCount}'),
    build:(_)=>[
      pw.Text('Date: ${_s(credit,'credit_date')}'),pw.Text('Customer: ${_s(customer,'name')}'),
      if(_s(customer,'address').isNotEmpty)pw.Text(_s(customer,'address')),
      if(_s(customer,'trn').isNotEmpty)pw.Text('TRN: ${_s(customer,'trn')}'),
      pw.Text('Original invoice: ${_s(original,'invoice_number')}'),pw.Text('Original issue: ${_s(original,'issued_at')}'),
      pw.Text('Supply date: ${_s(original,'supply_date')}'),pw.Text('Project: ${_s(project,'name')}'),
      pw.Text('Quotation: ${_s(original,'quote_number')}'),pw.Text('Supply: ${_s(original,'subject')}'),
      pw.SizedBox(height:12),
      _table(['Original supply value','Corrected value','Reduction AED','VAT reduction AED'],[[_m(credit['net_fils']),'0.00',_m(credit['net_fils']),_m(credit['vat_fils'])]],{0:pw.Alignment.centerRight,1:pw.Alignment.centerRight,2:pw.Alignment.centerRight,3:pw.Alignment.centerRight}),
      pw.SizedBox(height:12),pw.Text('Total credit AED ${_m(credit['total_fils'])}',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
      pw.Text(amountWords(_f(credit['total_fils']))),
      pw.SizedBox(height:12),pw.Text('Reason: ${_s(credit,'reason')}'),
      pw.SizedBox(height:12),pw.Text('Full credit. The original invoice is retained in the ledger.'),
      assets.signatureBlock(),pw.Text('Authorized signature'),
    ],
  ));
  return pdf.save();
}
Future<void> saveReceiptCorrectionPdf(Map<String,dynamic> receipt,Map<String,dynamic> correction)=>exportArchivedPdf(correction,'receipt-correction',_s(correction,'correction_number'),() async{
  final assets=await DocumentAssets.fromSnapshot(receipt['company_snapshot'] as Map);
  return buildReceiptCorrectionPdf(receipt,correction,assets:assets);
});
Future<Uint8List> buildReceiptCorrectionPdf(Map<String,dynamic> receipt,Map<String,dynamic> correction,{DocumentAssets assets=const DocumentAssets()}) async{
  final pdf=await _document(),company=receipt['company_snapshot'] as Map,customer=receipt['customer_snapshot'] as Map;
  final isVoid=correction['kind']=='void';
  final lines=correction['lines'] as List;
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(30),
    header:(_)=>_header(company,isVoid?'RECEIPT REVERSAL':'ALLOCATION CORRECTION',_s(correction,'correction_number'),assets:assets),
    footer:(c)=>pw.Text('Page ${c.pageNumber} of ${c.pagesCount}'),
    build:(_)=>[
      pw.Text('Date: ${_s(correction,'correction_date')}'),
      pw.Text('Customer: ${_s(customer,'name')}'),
      pw.Text('Original voucher: ${_s(receipt,'receipt_number')}'),
      pw.Text('Original received AED ${_m(receipt['amount_fils'])}'),
      pw.Text('Receipt adjustment AED ${_m(correction['delta_fils'])}'),
      pw.SizedBox(height:12),
      if(lines.isNotEmpty)_table(['Invoice reference','Allocation adjustment AED'],[for(final l in lines)[_s(l,'invoice_number'),_m(l['amount_fils'])]],{1:pw.Alignment.centerRight}),
      pw.SizedBox(height:12),pw.Text('Reason: ${_s(correction,'reason')}'),
      pw.Text(isVoid?'Original receipt reversed; not a refund instruction.':'Payment retained. Released allocations become customer credit.'),
      assets.signatureBlock(),pw.Text('Authorized signature'),
    ],
  ));
  return pdf.save();
}
