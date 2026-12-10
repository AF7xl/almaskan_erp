import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/expenses_workspace.dart';
import 'package:almaskan_erp/expense_export.dart';

void main(){
  final projects=<ExpenseRow>[{'id':'p','project_number':'PRJ-26-001','name':'Ceiling'}];
  testWidgets('material expense copies exact amounts and allocates net value',(tester) async{
    tester.view.physicalSize=const Size(1440,1100);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    ExpenseRow? saved;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>ExpenseEditor(companyId:1,kind:'material',projects:projects,projectId:'p',saver:(_,p) async{saved=p;})));
    },child:const Text('Open expense'))))));
    await tester.tap(find.text('Open expense'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('expense-invoice')),'SUP-01');
    await tester.enterText(find.byKey(const ValueKey('expense-supplier')),'Sample supplier');
    final net=find.byKey(const ValueKey('expense-net'));
    await tester.ensureVisible(net);await tester.enterText(net,'100');await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Calculate 5% VAT (if applicable)'));await tester.pumpAndSettle();await tester.tap(find.text('Calculate 5% VAT (if applicable)'));await tester.pumpAndSettle();
    expect(find.text('AED 105.00'),findsOneWidget);
    final allocation=find.byKey(const ValueKey('expense-allocation-p'));
    await tester.ensureVisible(allocation);await tester.pumpAndSettle();await tester.enterText(allocation,'60');await tester.pumpAndSettle();
    expect(find.text('Unallocated net: AED 40.00'),findsOneWidget);
    await tester.tap(find.text('Save expense'));await tester.pumpAndSettle();
    expect(saved!['net_fils'],10000);expect(saved!['vat_fils'],500);
    expect(saved!['allocation_inputs'],[{'project_id':'p','net_fils':6000}]);
    expect(tester.takeException(),isNull);
  });
  testWidgets('narrow admin editor prevents invalid VAT and protects edits',(tester) async{
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    var saves=0;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>ExpenseEditor(companyId:1,kind:'admin',projects:projects,saver:(_,__) async{saves++;})));
    },child:const Text('Open expense'))))));
    await tester.tap(find.text('Open expense'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('expense-description')),'Fuel');
    final net=find.byKey(const ValueKey('expense-net')),vat=find.byKey(const ValueKey('expense-vat'));
    await tester.ensureVisible(net);await tester.enterText(net,'10');await tester.ensureVisible(vat);await tester.enterText(vat,'20');await tester.pumpAndSettle();
    await tester.tap(find.text('Save expense'));await tester.pumpAndSettle();
    expect(saves,0);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();expect(find.text('Discard unsaved changes?'),findsOneWidget);
    await tester.tap(find.text('Discard'));await tester.pumpAndSettle();expect(find.text('Open expense'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
