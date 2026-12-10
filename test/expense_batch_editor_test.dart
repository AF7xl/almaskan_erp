import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/expense_batch_editor.dart';
import 'package:almaskan_erp/expense_export.dart';
import 'package:almaskan_erp/erp_theme.dart';

void main(){
  test('expense dates validate without silent rollover',(){
    expect(normalizeExpenseDate('01/12/2025'),'2025-12-01');
    expect(normalizeExpenseDate('2025-02-29'),isNull);
    expect(normalizeExpenseDate('31/04/2025'),isNull);
    expect(normalizeExpenseDate('2099-01-01'),isNull);
  });
  testWidgets('admin quick entry saves multiple rows and ignores blank rows',(tester) async{
    tester.view.physicalSize=const Size(1440,900);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    List<ExpenseRow>? saved;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>ExpenseBatchEditor(companyId:1,kind:'admin',projects:const [],saver:(r) async{saved=r;})));
    },child:const Text('Open'))))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('batch-description-0')),'Fuel');
    await tester.enterText(find.byKey(const ValueKey('batch-net-0')),'100');
    await tester.enterText(find.byKey(const ValueKey('batch-vat-0')),'5');
    await tester.enterText(find.byKey(const ValueKey('batch-description-1')),'Fuel');
    await tester.enterText(find.byKey(const ValueKey('batch-net-1')),'100');
    await tester.enterText(find.byKey(const ValueKey('batch-vat-1')),'5');
    await tester.tap(find.text('Save all rows'));await tester.pumpAndSettle();
    expect(saved,hasLength(2));
    expect(saved!.first['net_fils'],10000);expect(saved!.first['vat_fils'],500);
    expect(saved!.first['id'],isNot(saved!.last['id']));
    expect(saved!.first['allocation_inputs'],isEmpty);
    expect(tester.takeException(),isNull);
  });
  testWidgets('material entry allocates full net and rejects duplicate references',(tester) async{
    tester.view.physicalSize=const Size(1600,900);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    List<ExpenseRow>? saved;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>ExpenseBatchEditor(companyId:1,kind:'material',projectId:'p',projects:const [{'id':'p','name':'Villa','project_number':'PRJ-1'}],saver:(r) async{saved=r;})));
    },child:const Text('Open'))))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    for(var i=0;i<2;i++){
      await tester.enterText(find.byKey(ValueKey('batch-invoice-$i')),'SUP-1');
      await tester.enterText(find.byKey(ValueKey('batch-supplier-$i')),'Supplier');
      await tester.enterText(find.byKey(ValueKey('batch-net-$i')),'500');
    }
    await tester.tap(find.text('Save all rows'));await tester.pumpAndSettle();
    expect(saved,isNull);expect(find.textContaining('duplicate supplier invoice'),findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('batch-invoice-1')),'SUP-2');
    await tester.tap(find.text('Save all rows'));await tester.pumpAndSettle();
    expect(saved,hasLength(2));expect(saved!.first['allocation_inputs'],[{'project_id':'p','net_fils':50000}]);
    expect(tester.takeException(),isNull);
  });
}
