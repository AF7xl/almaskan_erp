import 'dart:typed_data';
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
