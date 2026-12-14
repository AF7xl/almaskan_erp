import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'commercial_document_format.dart';

Future<Uint8List> buildCreditPreviewPdf(Map original,Map<String,int> amounts,String reason)async{
  final net=amounts['net_fils'],vat=amounts['vat_fils'],total=amounts['total_fils'];
  if(net==null||vat==null||total==null||net<=0||vat<0||net+vat!=total)throw ArgumentError('Invalid credit preview amounts');
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final doc=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  pw.Widget line(String label,String value)=>pw.Padding(padding:const pw.EdgeInsets.symmetric(vertical:5),child:pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[pw.Expanded(child:pw.Text(label)),pw.Text(value)]));
  doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(32),build:(_)=>[
    pw.Container(color:PdfColors.grey200,padding:const pw.EdgeInsets.all(12),child:pw.Text('DRAFT PREVIEW - NOT A TAX CREDIT NOTE',style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:16))),
    pw.SizedBox(height:18),
    pw.Text('Proposed invoice correction',style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:20)),
    pw.SizedBox(height:12),
    line('Original invoice','${original['invoice_number']??'Unknown'}'),
    pw.Text('Customer: ${original['buyer_name']??'Unknown'}'),
    pw.Divider(),
    line('Taxable credit','AED ${docMoney(net)}'),
    line('VAT reduction','AED ${docMoney(vat)}'),
    line('Total proposed credit','AED ${docMoney(total)}'),
    pw.Divider(),
    pw.Text('Correction reason:',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
    pw.Text(reason.isEmpty?'Not specified':reason),
    pw.SizedBox(height:18),
    pw.Text('This preview does not assign an official credit note number, authorize transmission, change VAT or customer balances, or record a refund. Do not use as a tax document.',style:const pw.TextStyle(fontSize:10)),
  ]));
  return doc.save();
}

bool verifiedCreditDocument(Map doc){
  if(doc['status']!='verified_credit_document'||doc['environment']!='live'||doc['xml_verified']!=true||doc['send_enabled']!=false)return false;
  for(final key in ['credit_note_number','issue_date','original_invoice_number','original_issue_date','reason','reason_code']){
    final v=doc[key];if(v is! String||v.trim().isEmpty)return false;
  }
  for(final key in ['seller','buyer']){
    final party=doc[key];if(party is! Map)return false;
    for(final field in ['name','address','trn']){
      final v=party[field];if(v is! String||v.trim().isEmpty)return false;
    }
    if(!RegExp(r'^1[0-9]{12}03$').hasMatch(party['trn'] as String))return false;
  }
  final net=doc['net_fils'],vat=doc['vat_fils'],total=doc['total_fils'],before=doc['before_net_fils'],after=doc['after_net_fils'],sha=doc['xml_sha256'],xml=doc['xml_text'];
  return net is int&&vat is int&&total is int&&before is int&&after is int&&net>0&&vat>=0&&net+vat==total&&before-net==after&&after>=0&&sha is String&&RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)&&xml is String&&xml.trim().isNotEmpty;
}
Future<Uint8List> buildVerifiedCreditPdf(Map doc)async{
  if(!verifiedCreditDocument(doc))throw ArgumentError('Reconciled credit evidence required');
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final pdf=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  const brand=PdfColor(.23,.10,.19);
  pw.Widget pair(String label,Object? value)=>pw.Padding(padding:const pw.EdgeInsets.symmetric(vertical:4),child:pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.SizedBox(width:150,child:pw.Text(label,style:const pw.TextStyle(color:PdfColors.grey700))),pw.Expanded(child:pw.Text(value.toString()))]));
  pw.Widget party(String label,Map p)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.Text(label,style:pw.TextStyle(fontWeight:pw.FontWeight.bold,color:brand)),pw.SizedBox(height:5),pw.Text(p['name'].toString(),style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),pw.Text(p['address'].toString()),pw.Text('TRN: ${p['trn']}')]);
  String money(String key)=>'AED ${docMoney(doc[key] as int)}';
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(32),header:(_)=>pw.Container(height:4,color:brand),footer:(ctx)=>pw.Column(children:[pw.Divider(color:PdfColors.grey400),pw.Text('Human-readable copy of the archived electronic credit note. Retain the reported XML as electronic evidence.',style:const pw.TextStyle(fontSize:8)),pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',style:const pw.TextStyle(fontSize:8))]),build:(_)=>[
    pw.SizedBox(height:20),
    pw.Text('TAX CREDIT NOTE',style:pw.TextStyle(fontSize:24,fontWeight:pw.FontWeight.bold,color:brand)),
    pw.Text('Electronic document — PDF copy',style:const pw.TextStyle(color:PdfColors.grey700,fontSize:10)),
    pw.SizedBox(height:14),pair('Credit note number',doc['credit_note_number']),pair('Issue date',doc['issue_date']),pair('Original invoice',doc['original_invoice_number']),pair('Original issue date',doc['original_issue_date']),
    pw.Divider(color:PdfColors.grey400),pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.Expanded(child:party('Supplier',doc['seller'] as Map)),pw.SizedBox(width:20),pw.Expanded(child:party('Customer',doc['buyer'] as Map))]),
    pw.SizedBox(height:20),pw.Container(color:PdfColors.grey200,padding:const pw.EdgeInsets.all(12),child:pw.Column(children:[pair('Previous taxable value',money('before_net_fils')),pair('Corrected taxable value',money('after_net_fils')),pair('Taxable reduction',money('net_fils')),pair('VAT reduction (5%)',money('vat_fils')),pw.Divider(),pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[pw.Text('TOTAL CREDIT',style:pw.TextStyle(fontWeight:pw.FontWeight.bold,color:brand)),pw.Text(money('total_fils'),style:pw.TextStyle(fontWeight:pw.FontWeight.bold,fontSize:16,color:brand))])])),
    pw.SizedBox(height:16),pw.Text('Correction reason',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),pw.Text(doc['reason'].toString()),pair('Reason code',doc['reason_code']),
    pw.SizedBox(height:12),pw.Text('Reported XML SHA-256',style:const pw.TextStyle(fontSize:9,color:PdfColors.grey700)),pw.Text(doc['xml_sha256'].toString(),style:const pw.TextStyle(fontSize:8)),
  ]));
  return pdf.save();
}
