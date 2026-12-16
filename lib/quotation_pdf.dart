import 'package:flutter/material.dart';
import 'document_archive.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'commercial_document_format.dart';
import 'document_design.dart';
import 'document_design_store.dart';
import 'pdf_export_dialog.dart';

Future<void> saveQuotationPdf(BuildContext context,Map<String,dynamic> quote) async{
  final layouts=await loadQuotationLayouts(quote);
  final presentation=await loadQuotationPresentationProfile(quote);
  if(!context.mounted)return;
  final originalNumber=quote['quote_number'] as String;
  final number=visibleQuotationNumber(quote);
  Future<Uint8List> render(DocumentDesign design,Map<String,dynamic> row) async{
    final assets=await withIssuedLetterhead(await DocumentAssets.fromSnapshot(row['company_snapshot'] as Map? ?? {}),design,quote['company_id'] as int);
    return buildQuotationPdf(row,assets:assets,design:design);
  }
  final changed=layouts.changed||presentation['preview_branding_updated']==true||number!=originalNumber;
  if(changed){
    final updated=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Export quotation'),
      content:const Text('Export with the current company branding, design and quotation number, or download the original archived layout. The saved quotation and its amounts will not change.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
        OutlinedButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Original layout')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Current design')),
      ],
    ));
    if(updated==null||!context.mounted)return;
    if(updated){
      final bytes=await render(layouts.currentLayout,presentation);
      if(!isPdfBytes(bytes)||bytes.length>15728640)throw StateError('Invalid PDF');
      if(!context.mounted)return;
      // A new presentation copy, never an overwrite of the original archive.
      await showPdfExport(context,documentPdfFilename(number,'Updated layout - ${documentSnapshotLabel(quote)}'),bytes);
      return;
    }
  }
  await exportArchivedPdf(context,quote,'quote',originalNumber,()=>render(layouts.originalLayout,quote),allowUpdatedLayout:layouts.original==null&&!changed);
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
