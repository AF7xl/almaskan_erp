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
}
