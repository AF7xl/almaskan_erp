import 'package:flutter/material.dart';
import 'document_archive.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'commercial_document_format.dart';

Future<void> saveQuotationPdf(BuildContext context,Map<String,dynamic> quote)=>exportArchivedPdf(context,quote,'quote',quote['quote_number'] as String,() async {
  final assets=await DocumentAssets.fromSnapshot(quote['company_snapshot'] as Map);
  return buildQuotationPdf(quote,assets:assets);
},allowUpdatedLayout:true);

Future<Uint8List> buildQuotationPdf(Map<String,dynamic> row,{DocumentAssets assets=const DocumentAssets()}) async{
  final doc=CommercialDocument(row,invoice:false);
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final pdf=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.fromLTRB(24,34,24,25),maxPages:100,
    header:(c)=>c.pageNumber==1?commercialHeader(doc,assets):pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[pw.Text(docField(doc.company,'legal_name')),pw.Text(doc.number)]),
    footer:(c)=>pw.Column(children:[pw.Divider(color:PdfColors.grey600),pw.Text('Page ${c.pageNumber} of ${c.pagesCount}',style:const pw.TextStyle(fontSize:8))]),
    build:(_)=>commercialBody(doc,assets),
  ));
  return pdf.save();
}
