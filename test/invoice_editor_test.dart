import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/invoices_workspace.dart';

void main(){
  final quote=<String,dynamic>{'id':'q','quote_number':'QT-26-01','subject':'Ceiling','net_fils':10000,
    'lines':[{'line_no':1,'description':'Ceiling','quantity':1,'unit':'SQM','rate':100,'net_fils':10000}]};
  final history=<InvoiceRow>[{'id':'i','issued_at':'2026-12-01T00:00:00Z','net_fils':3000,
    'lines':[{'line_no':1,'charge_fils':3000,'work_percent':30}]}];
  testWidgets('percentage invoice subtracts prior billing and supports informational percentage',(tester) async{
    tester.view.physicalSize=const Size(1440,1100);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    InvoiceRow? saved;
    bool? result;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(
      onPressed:() async{result=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>InvoiceEditor(companyId:1,projectId:'p',kind:'tax_invoice',quote:quote,history:history,draftSaver:(_,p) async{saved=p;})));},
      child:const Text('Open invoice'),
    )))));
    await tester.tap(find.text('Open invoice'));await tester.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(find.byKey(const ValueKey('document-summary-scroll')),findsOneWidget);
    expect(find.text('AED 73.50'),findsOneWidget);
    await tester.ensureVisible(find.text('Item-wise work percentage'));
    await tester.tap(find.text('Item-wise work percentage'));await tester.pumpAndSettle();
    final work=find.byKey(const ValueKey('invoice-work-0'));
    await tester.ensureVisible(work);await tester.enterText(work,'50');await tester.pumpAndSettle();
    expect(find.text('AED 21.00'),findsOneWidget);
    await tester.ensureVisible(find.text('Apply to amount'));
    await tester.tap(find.text('Apply to amount'));await tester.pumpAndSettle();
    await tester.tap(find.text('Display only').last);await tester.pumpAndSettle();
    final manual=find.byKey(const ValueKey('invoice-manual-0'));
    await tester.ensureVisible(manual);await tester.enterText(manual,'10');await tester.pumpAndSettle();
    expect(find.text('AED 10.50'),findsOneWidget);
    await tester.tap(find.text('Preview'));await tester.pumpAndSettle();
    expect(find.text('Preview · number assigned when saved'),findsOneWidget);
    await tester.tap(find.text('Back to editing'));await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));await tester.pumpAndSettle();
    expect(result,true);
    expect(saved!['billing_mode'],'items');
    expect((saved!['inputs'] as List).single,{'line_no':1,'mode':'display','work_percent':'50','charge_fils':1000});
    expect(tester.takeException(),isNull);
  });
  testWidgets('small invoice editor prevents invalid installment and protects unsaved changes',(tester) async{
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    var saves=0;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(
      onPressed:(){Navigator.of(context).push(MaterialPageRoute(builder:(_)=>InvoiceEditor(companyId:1,projectId:'p',kind:'invoice',quote:quote,history:history,draftSaver:(_,__) async{saves++;})));},
      child:const Text('Open invoice'),
    )))));
    await tester.tap(find.text('Open invoice'));await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Installment percentage'));await tester.tap(find.text('Installment percentage'));await tester.pumpAndSettle();
    final percent=find.byKey(const ValueKey('invoice-installment'));
    await tester.ensureVisible(percent);await tester.enterText(percent,'90');await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));await tester.pumpAndSettle();
    expect(saves,0);expect(find.text('Enter a valid positive invoice amount within remaining contract value.'),findsOneWidget);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'),findsOneWidget);
    await tester.tap(find.text('Discard'));await tester.pumpAndSettle();
    expect(find.text('Open invoice'),findsOneWidget);expect(tester.takeException(),isNull);
  });
}
