import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/payments_workspace.dart';

void main(){
  final customers=<PaymentRow>[{'id':'c','name':'Example contractor'}];
  final invoices=<PaymentRow>[{'id':'i','customer_id':'c','project_id':'p','invoice_number':'INV-26-01','subject':'Ceiling','outstanding_fils':8000}];
  testWidgets('receipt editor fills only available allocation and confirms posting',(tester) async{
    tester.view.physicalSize=const Size(1440,1000);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    PaymentRow? saved;
    String? table;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>ReceiptEditor(companyId:1,customers:customers,invoices:invoices,customerId:'c',saver:(t,p) async{table=t;saved=p;})));
    },child:const Text('Open receipt'))))));
    await tester.tap(find.text('Open receipt'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('receipt-amount')),'100');await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Fill available'));await tester.tap(find.text('Fill available'));await tester.pumpAndSettle();
    expect(find.text('AED 20.00'),findsOneWidget);
    await tester.tap(find.text('Record receipt'));await tester.pumpAndSettle();
    expect(saved,isNull);expect(find.text('Confirm receipt'),findsOneWidget);
    await tester.tap(find.text('Confirm'));await tester.pumpAndSettle();
    expect(table,'erp_receipts');expect(saved!['amount_fils'],10000);
    expect(saved!['initial_inputs'],[{'invoice_id':'i','amount_fils':8000}]);
    expect(tester.takeException(),isNull);
  });
  testWidgets('narrow receipt editor rejects excessive allocation and protects unsaved changes',(tester) async{
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    var saves=0;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>ReceiptEditor(companyId:1,customers:customers,invoices:invoices,customerId:'c',saver:(_,__) async{saves++;})));
    },child:const Text('Open receipt'))))));
    await tester.tap(find.text('Open receipt'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('receipt-amount')),'50');
    final entry=find.byKey(const ValueKey('allocation-i'));
    await tester.ensureVisible(entry);await tester.enterText(entry,'60');await tester.pumpAndSettle();
    await tester.tap(find.text('Record receipt'));await tester.pumpAndSettle();
    expect(saves,0);expect(find.text('Confirm receipt'),findsNothing);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'),findsOneWidget);
    await tester.tap(find.text('Discard'));await tester.pumpAndSettle();
    expect(find.text('Open receipt'),findsOneWidget);expect(tester.takeException(),isNull);
  });
}
