import 'package:file_saver/file_saver.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'quote_math.dart';
import 'document_archive.dart';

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
  var balance=_f(statement['opening_fils']);
  final rows=<List<String>>[[start,'Opening balance','','',_m(balance)]];
  for(final e in statement['entries'] as List){
    final debit=_f(e['debit_fils']),credit=_f(e['credit_fils']);
    balance+=debit-credit;
    rows.add([_s(e,'entry_date'),'${_s(e,'reference')}\n${_s(e,'description')}',debit==0?'':_m(debit),credit==0?'':_m(credit),_m(balance)]);
  }
  rows.add([end,'Period totals / closing',_m(statement['debit_fils']),_m(statement['credit_fils']),_m(statement['closing_fils'])]);
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(30),maxPages:200,
    header:(_)=>_header(company,'STATEMENT OF ACCOUNT','$start to $end'),
    footer:(c)=>pw.Text('Page ${c.pageNumber} of ${c.pagesCount}'),
    build:(_)=>[
      pw.Text('Customer: ${_s(customer,'name')}'),if(projectName!=null)pw.Text('Project: $projectName'),
      pw.Text(projectName==null?'All customer receipts are included, including unallocated credits.':'Only payments allocated to this project are included.'),
      pw.SizedBox(height:12),_table(['Date','Reference / description','Invoice AED','Received AED','Balance AED'],rows,{2:pw.Alignment.centerRight,3:pw.Alignment.centerRight,4:pw.Alignment.centerRight}),
      pw.SizedBox(height:12),pw.Text('Closing balance: AED ${_m(statement['closing_fils'])}',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
      pw.Text('Negative balance represents customer credit.'),
    ],
  ));
  await _save(pdf,'SOA-${_s(customer,'id')}-${start}_$end');
}
