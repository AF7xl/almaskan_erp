import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/pdf_export_dialog.dart';

void main(){
  test('normalizes names and rejects invalid Windows filenames',(){
    expect(pdfFilename('QT-26-01.PDF'),'QT-26-01.pdf');
    expect(pdfFilename('Villa invoice'),'Villa invoice.pdf');
    expect(pdfFilename('../bad'),isNull);
    expect(pdfFilename('CON'),isNull);
    expect(pdfFilename('bad:name'),isNull);
  });
  test('document filenames preserve the official number and add a safe project name',(){
    expect(documentPdfFilename('QTN-26-02','Villa project'),'QTN-26-02-VILLA PROJECT.pdf');
    expect(documentPdfFilename('INV-26-03','Villa project'),'INV-26-03-VILLA PROJECT.pdf');
    expect(documentPdfFilename('TAX-26-01','Villa project'),'TAX-26-01-VILLA PROJECT.pdf');
    expect(documentPdfFilename('LPO-2026-0001','Villa project'),'LPO-2026-0001-VILLA PROJECT.pdf');
    expect(documentPdfFilename('SOA-2026-12-15','Customer LLC'),'SOA-2026-12-15-CUSTOMER LLC.pdf');
    expect(documentPdfFilename('QTN-26-02.pdf','Floor 1 / Villa: A'),'QTN-26-02-FLOOR 1 _ VILLA_ A.pdf');
    expect(documentPdfFilename('QTN-26-02',null),'QTN-26-02.pdf');
    final long=documentPdfFilename('QTN-26-02',List.filled(200,'A').join());
    expect(long.startsWith('QTN-26-02-'),isTrue);
    expect(long.length,lessThanOrEqualTo(184));
    expect(pdfFilename(long),long);
  });
  test('snapshot label prefers project, then customer, including credit note snapshots',(){
    const row={'project_snapshot':{'name':'Villa'},'customer_snapshot':{'name':'ABC'}};
    expect(documentSnapshotLabel(row),'Villa');
    expect(documentSnapshotLabel({'invoice_snapshot':row}),'Villa');
    expect(documentSnapshotLabel({'customer_snapshot':{'name':'ABC'}}),'ABC');
    expect(documentSnapshotLabel({}),'');
  });
  testWidgets('Save As shows contextual default and accepts editing',(tester) async{
    String? name;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()=>showPdfExport(context,documentPdfFilename('QTN-26-02','Villa project'),Uint8List(1),folderPicker:true,saver:(n,b) async{name=n;return n;}),
      child:const Text('Export'),
    )))));
    await tester.tap(find.text('Export'));await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,'QTN-26-02-VILLA PROJECT.pdf');
    await tester.tap(find.text('Save As'));await tester.pumpAndSettle();
    expect(name,'QTN-26-02-VILLA PROJECT.pdf');
  });
  testWidgets('successful save displays confirmation with actual filename',(tester) async{
    String? name;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()=>showPdfExport(context,'QT-26-01',Uint8List.fromList([1,2,3]),folderPicker:true,saver:(n,b) async{name=n;return n;}),
      child:const Text('Export'),
    )))));
    await tester.tap(find.text('Export'));await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'Villa quotation');
    await tester.tap(find.text('Save As'));await tester.pumpAndSettle();
    expect(name,'Villa quotation.pdf');
    expect(find.text('PDF exported successfully: Villa quotation.pdf'),findsOneWidget);
  });
  testWidgets('cancelled destination and failed write never report success',(tester) async{
    var attempts=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()=>showPdfExport(context,'INV-26-01',Uint8List(1),folderPicker:true,saver:(n,b) async{
        attempts++;if(attempts==1)return null;throw StateError('write failed');
      }),child:const Text('Export'),
    )))));
    await tester.tap(find.text('Export'));await tester.pumpAndSettle();
    await tester.tap(find.text('Save As'));await tester.pumpAndSettle();
    expect(find.textContaining('No destination selected'),findsOneWidget);
    await tester.tap(find.text('Save As'));await tester.pumpAndSettle();
    expect(find.textContaining('PDF could not be saved'),findsOneWidget);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
    expect(find.text('PDF export cancelled.'),findsOneWidget);
    expect(find.textContaining('exported successfully'),findsNothing);
  });
  testWidgets('blocked Save As permits explicit download without claiming saved file',(tester) async{
    var downloads=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()=>showFileExport(context,'QA report',Uint8List.fromList([1,2,3]),
        extension:'xlsx',mimeType:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        folderPicker:true,saver:(n,b) async=>throw StateError('picker unavailable'),
        downloadSaver:(n,b) async{downloads++;expect(n,'QA report.xlsx');expect(b,[1,2,3]);return n;}),
      child:const Text('Export'),
    )))));
    await tester.tap(find.text('Export'));await tester.pumpAndSettle();
    await tester.tap(find.text('Save As'));await tester.pumpAndSettle();
    expect(downloads,0);
    expect(find.textContaining('Try Download instead'),findsOneWidget);
    await tester.tap(find.text('Download instead'));await tester.pumpAndSettle();
    expect(downloads,1);
    expect(find.text('Download requested: QA report.xlsx. Check your browser downloads.'),findsOneWidget);
  });
}
