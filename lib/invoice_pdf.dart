import 'package:flutter/material.dart';
import 'document_archive.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'commercial_document_format.dart';
import 'document_design.dart';
import 'document_design_store.dart';

Future<void> saveInvoicePdf(BuildContext context,Map<String,dynamic> row) async{
  final design=await issuedDocumentDesign(row,row['kind']?.toString()??'invoice');
  if(!context.mounted)return;
  await exportArchivedPdf(context,row,'invoice',row['invoice_number'] as String,() async{
  final assets=await withIssuedLetterhead(await DocumentAssets.fromSnapshot(row['company_snapshot'] as Map),design,row['company_id'] as int);
  final displayRow=await quotationWithCurrentContactDetails(row);
  return buildInvoicePdf(displayRow,assets:assets,design:design??DocumentDesign.classic);
},allowUpdatedLayout:design==null);
}

Future<Uint8List> buildInvoicePdf(Map<String,dynamic> row,{DocumentAssets assets=const DocumentAssets(),DocumentDesign design=DocumentDesign.classic}) async{
  final doc=CommercialDocument(row,invoice:true,design:design);
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final pdf=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:pw.EdgeInsets.fromLTRB(24,doc.spacing(34,24),24,doc.spacing(25,18)),maxPages:100,
    header:(c)=>c.pageNumber==1?commercialHeader(doc,assets):pw.SizedBox(),
    footer:(c)=>pw.Column(children:[pw.Divider(color:PdfColors.grey600),pw.Text('Page ${c.pageNumber} of ${c.pagesCount}',style:const pw.TextStyle(fontSize:8))]),
    build:(_)=>commercialBody(doc,assets),
  ));
  return pdf.save();
}
