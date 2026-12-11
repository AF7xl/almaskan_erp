import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/invoices_workspace.dart';

void main(){
  testWidgets('tax invoice uses base and percentage without line item editor',(tester) async{
    tester.view.physicalSize=const Size(1440,1000);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    InvoiceRow? saved;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>SimpleInvoiceEditor(companyId:1,projectId:'p',kind:'tax_invoice',history:const [],draftSaver:(_,p) async{saved=p;})));
    },child:const Text('Open'))))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('tax-base')),'60000');
    await tester.enterText(find.byKey(const ValueKey('tax-percentage')),'30');await tester.pumpAndSettle();
    expect(find.text('AED 18,900.00'),findsOneWidget);
    expect(find.text('Add item'),findsNothing);
    await tester.tap(find.text('Save'));await tester.pumpAndSettle();
    expect(saved!['taxable_base_fils'],6000000);expect(saved!['installment_percent'],'30');expect(saved!['billing_mode'],'tax_percent');
    expect(tester.takeException(),isNull);
  });
  testWidgets('quotation conversion copies fields and supports percentage toggle',(tester) async{
    tester.view.physicalSize=const Size(1440,1100);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final quote=<String,dynamic>{'id':'q','quote_number':'QT-26-01','subject':'Ceiling','net_fils':100000,'lines':[{'line_no':1,'description':'Gypsum','quantity':10,'unit':'SQM','rate':100,'gross_fils':100000,'net_fils':100000}]};
    InvoiceRow? saved;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>SimpleInvoiceEditor(companyId:1,projectId:'p',kind:'invoice',quote:quote,history:const [],draftSaver:(_,p) async{saved=p;})));
    },child:const Text('Open'))))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    expect(find.text('AED 1,050.00'),findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('simple-rate-0')),'90');await tester.pumpAndSettle();
    expect(find.text('AED 945.00'),findsOneWidget);
    await tester.tap(find.text('Percentage invoice'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('simple-percent-0')),'50');await tester.pumpAndSettle();
    expect(find.text('AED 525.00'),findsOneWidget);
    await tester.tap(find.text('Save'));await tester.pumpAndSettle();
    expect(saved!['billing_mode'],'items');expect((saved!['inputs'] as List).single['work_percent'],'50');expect(tester.takeException(),isNull);
  });
}
