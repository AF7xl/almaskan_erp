import 'package:flutter/material.dart';
import 'document_archive.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'commercial_document_format.dart';
import 'document_design.dart';
import 'document_design_store.dart';

Future<void> saveQuotationPdf(BuildContext context,Map<String,dynamic> quote) async{
  final design=await issuedDocumentDesign(quote,quote['kind']?.toString()??'quotation');
  if(!context.mounted)return;
  await exportArchivedPdf(context,quote,'quote',quote['quote_number'] as String,() async {
  final assets=await withIssuedLetterhead(await DocumentAssets.fromSnapshot(quote['company_snapshot'] as Map),design,quote['company_id'] as int);
  final row=await quotationWithCurrentContactDetails(quote);
  return buildQuotationPdf(row,assets:assets,design:design??DocumentDesign.classic);
},allowUpdatedLayout:design==null);
}

Future<Uint8List> buildQuotationPdf(Map<String,dynamic> row,{DocumentAssets assets=const DocumentAssets(),DocumentDesign design=DocumentDesign.classic}) async{
  final doc=CommercialDocument(row,invoice:false,design:design);
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final pdf=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.fromLTRB(24,34,24,25),maxPages:100,
    header:(c)=>c.pageNumber==1?commercialHeader(doc,assets):pw.SizedBox(),
    footer:(c)=>pw.Column(children:[pw.Divider(color:PdfColors.grey600),pw.Text('Page ${c.pageNumber} of ${c.pagesCount}',style:const pw.TextStyle(fontSize:8))]),
    build:(_)=>commercialBody(doc,assets),
  ));
  return pdf.save();
}
