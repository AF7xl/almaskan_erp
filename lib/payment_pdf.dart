import 'package:flutter/material.dart';
import 'pdf_export_dialog.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'quote_math.dart';
import 'document_archive.dart';
import 'commercial_document_format.dart';
import 'outstanding_statement.dart';

int _f(Object? v)=>(v as num?)?.toInt()??0;
String _m(Object? v)=>quoteMoney(_f(v));
String _s(Map row,String key)=>row[key]?.toString()??'';
Future<pw.Document> _document() async {
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  return pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
}
pw.Widget _header(Map company,String title,String reference,{DocumentAssets assets=const DocumentAssets()}){
  final ink=documentPdfRed;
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
  headerDecoration:pw.BoxDecoration(color:documentPdfRed),cellStyle:const pw.TextStyle(fontSize:9),
  cellAlignments:alignments,cellPadding:const pw.EdgeInsets.all(6),
);
Future<void> saveReceiptVoucher(BuildContext context,Map<String,dynamic> receipt,List<Map<String,dynamic>> initialLines)=>exportArchivedPdf(context,receipt,'receipt',receipt['receipt_number'] as String,() async{
  final assets=await DocumentAssets.fromSnapshot(receipt['company_snapshot'] as Map);
  return buildReceiptVoucher(receipt,initialLines,assets:assets);
},allowUpdatedLayout:true);

final _receiptInk=PdfColor.fromHex('#252A32');
final _receiptMuted=PdfColor.fromHex('#68717B');
final _receiptLine=PdfColor.fromHex('#DFE3E8');
final _receiptTint=PdfColor.fromHex('#FAF1F1');

pw.Widget _receiptLabel(String text)=>pw.Text(text,style:pw.TextStyle(fontSize:9,fontWeight:pw.FontWeight.bold,color:_receiptMuted,letterSpacing:.6));
pw.Widget _receiptHeader(Map company,String number,DocumentAssets assets)=>pw.Column(
  crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
    pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        if(assets.logo!=null)...[
          pw.Image(assets.logo!,width:112,height:78,fit:pw.BoxFit.contain),
          pw.SizedBox(height:8),
        ],
        pw.Text(_s(company,'legal_name'),style:pw.TextStyle(fontSize:12,fontWeight:pw.FontWeight.bold,color:_receiptInk)),
        pw.SizedBox(height:5),
        for(final k in ['address','trn','phone','email'])if(_s(company,k).trim().isNotEmpty)
          pw.Padding(padding:const pw.EdgeInsets.only(bottom:2),child:pw.Text(k=='trn'?'TRN: ${_s(company,k)}':_s(company,k),style:pw.TextStyle(fontSize:9,color:_receiptMuted,lineSpacing:1))),
      ])),
      pw.SizedBox(width:24),
      pw.SizedBox(width:180,child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.end,children:[
        pw.Text('RECEIPT',style:pw.TextStyle(fontSize:25,fontWeight:pw.FontWeight.bold,color:documentPdfRed)),
        pw.Text('VOUCHER',style:pw.TextStyle(fontSize:25,fontWeight:pw.FontWeight.bold,color:_receiptInk)),
        pw.SizedBox(height:12),
        _receiptLabel('RECEIPT NO.'),
        pw.SizedBox(height:4),
        pw.Text(number,style:pw.TextStyle(fontSize:12,fontWeight:pw.FontWeight.bold,color:_receiptInk),textAlign:pw.TextAlign.right),
      ])),
    ]),
    pw.SizedBox(height:20),
    pw.Container(height:2,color:documentPdfRed),
  ],
);
pw.Widget _receiptMeta(String label,String value)=>pw.Padding(
  padding:const pw.EdgeInsets.only(bottom:9),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    _receiptLabel(label),pw.SizedBox(height:3),
    pw.Text(value,style:pw.TextStyle(fontSize:11,color:_receiptInk,lineSpacing:2)),
  ]),
);
String _receiptMethod(String value)=>switch(value){
  'cash'=>'Cash','bank_transfer'=>'Bank transfer','cheque'=>'Cheque','other'=>'Other',
  _=>value.replaceAll('_',' '),
};
pw.Widget _receiptTotal(String label,int fils,{bool strong=false})=>pw.Padding(
  padding:const pw.EdgeInsets.symmetric(vertical:5),child:pw.Row(children:[
    pw.Expanded(child:pw.Text(label,style:pw.TextStyle(fontSize:10,color:_receiptMuted))),
    pw.SizedBox(width:12),
    pw.Text('AED ${_m(fils)}',style:pw.TextStyle(fontSize:11,fontWeight:strong?pw.FontWeight.bold:pw.FontWeight.normal,color:strong?documentPdfRed:_receiptInk)),
  ]),
);

Future<Uint8List> buildReceiptVoucher(Map<String,dynamic> receipt,List<Map<String,dynamic>> initialLines,{DocumentAssets assets=const DocumentAssets()}) async{
  final pdf=await _document();
  final company=receipt['company_snapshot'] as Map;
  final customer=receipt['customer_snapshot'] as Map;
  final number=_s(receipt,'receipt_number');
  final allocated=initialLines.fold<int>(0,(s,l)=>s+_f(l['amount_fils']));
  final amount=_f(receipt['amount_fils']);
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.fromLTRB(38,36,38,32),maxPages:200,
    header:(c)=>c.pageNumber==1?_receiptHeader(company,number,assets):pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
      pw.Text('RECEIPT VOUCHER  |  $number',style:pw.TextStyle(fontSize:10,fontWeight:pw.FontWeight.bold,color:_receiptInk)),
      pw.Divider(color:_receiptLine),pw.SizedBox(height:8),
    ]),
    footer:(c)=>pw.Column(children:[
      pw.Divider(color:_receiptLine),
      pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
        pw.Text(number,style:pw.TextStyle(fontSize:8,color:_receiptMuted)),
        pw.Text('Page ${c.pageNumber} of ${c.pagesCount}',style:pw.TextStyle(fontSize:8,color:_receiptMuted)),
      ]),
    ]),
    build:(_)=>[
      pw.SizedBox(height:23),
      pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          _receiptLabel('RECEIVED FROM'),
          pw.SizedBox(height:7),
          pw.Text(_s(customer,'name'),style:pw.TextStyle(fontSize:15,fontWeight:pw.FontWeight.bold,color:_receiptInk,lineSpacing:2)),
          if(_s(customer,'address').trim().isNotEmpty)pw.Padding(padding:const pw.EdgeInsets.only(top:5),child:pw.Text(_s(customer,'address'),style:pw.TextStyle(fontSize:10,color:_receiptMuted,lineSpacing:2))),
          if(_s(customer,'trn').trim().isNotEmpty)pw.Padding(padding:const pw.EdgeInsets.only(top:4),child:pw.Text('TRN: ${_s(customer,'trn')}',style:pw.TextStyle(fontSize:10,color:_receiptMuted))),
        ])),
        pw.SizedBox(width:28),
        pw.SizedBox(width:180,child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          _receiptMeta('RECEIPT DATE',commercialDate(receipt['received_date'])),
          _receiptMeta('PAYMENT METHOD',_receiptMethod(_s(receipt,'method'))),
          if(_s(receipt,'reference').trim().isNotEmpty)_receiptMeta('PAYMENT REFERENCE',_s(receipt,'reference')),
        ])),
      ]),
      pw.SizedBox(height:19),
      pw.Container(
        decoration:pw.BoxDecoration(color:_receiptTint,borderRadius:pw.BorderRadius.circular(8),border:pw.Border.all(color:PdfColor.fromHex('#EAD4D5'),width:.7)),
        padding:const pw.EdgeInsets.symmetric(horizontal:20,vertical:17),
        child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
          _receiptLabel('TOTAL AMOUNT RECEIVED'),
          pw.SizedBox(height:8),
          pw.Text('AED ${_m(amount)}',style:pw.TextStyle(fontSize:30,fontWeight:pw.FontWeight.bold,color:documentPdfRed)),
          pw.SizedBox(height:8),
          pw.Text(amountWords(amount),style:pw.TextStyle(fontSize:11,color:_receiptInk,lineSpacing:3)),
        ]),
      ),
      pw.SizedBox(height:26),
      pw.Text('Payment allocation',style:pw.TextStyle(fontSize:14,fontWeight:pw.FontWeight.bold,color:_receiptInk)),
      pw.SizedBox(height:4),
      pw.Text('At the time of receipt',style:pw.TextStyle(fontSize:9,color:_receiptMuted)),
      pw.SizedBox(height:11),
      if(initialLines.isEmpty)
        pw.Container(padding:const pw.EdgeInsets.all(12),decoration:pw.BoxDecoration(border:pw.Border.all(color:_receiptLine)),child:pw.Text('No invoice allocation at time of receipt.',style:pw.TextStyle(fontSize:10,color:_receiptMuted)))
      else pw.TableHelper.fromTextArray(
        headers:['Invoice number','Allocated amount (AED)'],
        data:[for(final line in initialLines)[_s(line,'invoice_number'),_m(line['amount_fils'])]],
        columnWidths:{0:const pw.FlexColumnWidth(2),1:const pw.FlexColumnWidth(1)},
        headerDecoration:pw.BoxDecoration(color:documentPdfRed),
        headerStyle:pw.TextStyle(fontSize:10,fontWeight:pw.FontWeight.bold,color:PdfColors.white),
        headerAlignments:{0:pw.Alignment.centerLeft,1:pw.Alignment.centerRight},
        cellStyle:pw.TextStyle(fontSize:11,color:_receiptInk),
        cellAlignments:{0:pw.Alignment.centerLeft,1:pw.Alignment.centerRight},
        cellPadding:const pw.EdgeInsets.symmetric(horizontal:12,vertical:10),
        border:pw.TableBorder(horizontalInside:pw.BorderSide(color:_receiptLine,width:.6),bottom:pw.BorderSide(color:_receiptLine,width:.6)),
      ),
      pw.SizedBox(height:12),
      pw.Align(alignment:pw.Alignment.centerRight,child:pw.SizedBox(width:320,child:pw.Column(children:[
        _receiptTotal('Initially allocated',allocated),
        _receiptTotal('Initial unallocated credit',amount-allocated,strong:true),
      ]))),
      if(_s(receipt,'notes').trim().isNotEmpty)...[
        pw.SizedBox(height:18),_receiptLabel('NOTES'),pw.SizedBox(height:6),
        pw.Text(_s(receipt,'notes'),style:pw.TextStyle(fontSize:10,color:_receiptInk,lineSpacing:3)),
      ],
      pw.SizedBox(height:25),
      pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.end,children:[
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          pw.SizedBox(height:45),pw.Container(height:.7,color:_receiptLine),pw.SizedBox(height:8),
          pw.Text('Received by',style:pw.TextStyle(fontSize:10,color:_receiptMuted)),
        ])),
        pw.SizedBox(width:55),
        pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          assets.signatureBlock(compact:true),pw.SizedBox(height:5),
          pw.Container(height:.7,color:_receiptLine),pw.SizedBox(height:8),
          pw.Text('Authorized signature',style:pw.TextStyle(fontSize:10,color:_receiptMuted)),
        ])),
      ]),
    ],
  ));
  return pdf.save();
}
Future<void> saveStatementPdf(BuildContext context,Map company,Map customer,String? projectName,String date,List<StatementRow> statement) async{
  final assets=await DocumentAssets.fromSnapshot(company);
  final bytes=await buildOutstandingStatementPdf(company,customer,projectName,date,statement,assets:assets);
  if(!context.mounted)return;
  await showPdfExport(context,'SOA-${_s(customer,'name')}-$date',bytes);
}

Future<Uint8List> buildOutstandingStatementPdf(Map company,Map customer,String? projectName,String date,List<StatementRow> statement,{DocumentAssets assets=const DocumentAssets()}) async{
  final pdf=await _document();
  final totals=statementTotals(statement);
  final rows=<List<String>>[
    for(final r in statement)[_s(r,'invoice_number'),_s(r,'project'),_m(r['invoice_fils']),_m(r['received_fils']),_m(r['balance_fils'])],
    ['TOTAL','',_m(totals['invoice_fils']),_m(totals['received_fils']),_m(totals['balance_fils'])],
  ];
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(22),maxPages:200,
    header:(_)=>pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      if(assets.logo!=null)pw.Padding(padding:const pw.EdgeInsets.only(right:18),child:pw.Image(assets.logo!,width:85,height:70,fit:pw.BoxFit.contain)),
      pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        pw.Text(_s(company,'legal_name'),style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:12)),
        for(final k in ['address','trn','phone','email'])if(_s(company,k).isNotEmpty)pw.Text(k=='trn'?'TRN: ${_s(company,k)}':_s(company,k)),
      ])),
    ]),
    footer:(c)=>pw.Column(children:[pw.Divider(color:PdfColors.grey600),pw.Text('Page ${c.pageNumber} of ${c.pagesCount}',style:const pw.TextStyle(fontSize:8))]),
    build:(_)=>[
      pw.SizedBox(height:14),pw.Text('STATEMENT OF ACCOUNT',style:pw.TextStyle(fontSize:17,fontWeight:pw.FontWeight.bold)),
      pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.Text(_s(customer,'name')),pw.Text(_s(customer,'address')),if(projectName!=null)pw.Text(projectName)])),pw.Text('Statement Date : ${docDate(date)}')]),
      pw.SizedBox(height:12),
      pw.TableHelper.fromTextArray(headers:['INV NO.','PROJECT','INVOICE AMOUNT','RECEIVED AMOUNT','BALANCE'],data:rows,headerDecoration:const pw.BoxDecoration(color:PdfColors.grey300),headerStyle:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:9),cellStyle:const pw.TextStyle(fontSize:9),border:pw.TableBorder.all(color:PdfColors.grey500,width:.5),cellAlignments:{2:pw.Alignment.centerRight,3:pw.Alignment.centerRight,4:pw.Alignment.centerRight},columnWidths:{0:const pw.FlexColumnWidth(1.2),1:const pw.FlexColumnWidth(2.6),2:const pw.FlexColumnWidth(1.5),3:const pw.FlexColumnWidth(1.5),4:const pw.FlexColumnWidth(1.3)},cellPadding:const pw.EdgeInsets.all(5)),
      if(statement.isEmpty)pw.Padding(padding:const pw.EdgeInsets.only(top:8),child:pw.Text('No outstanding invoices.')),
    ],
  ));
  return pdf.save();
}

Future<void> saveInvoiceCreditPdf(BuildContext context,Map<String,dynamic> credit)=>exportArchivedPdf(context,credit,'credit',_s(credit,'credit_number'),() async{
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
Future<void> saveReceiptCorrectionPdf(BuildContext context,Map<String,dynamic> receipt,Map<String,dynamic> correction)=>exportArchivedPdf(context,correction,'receipt-correction',_s(correction,'correction_number'),() async{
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
