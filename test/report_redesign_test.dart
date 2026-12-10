import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/report_workspace.dart';

void main(){
  testWidgets('dashboard follows up missing variation LPO without showing quotation approval',(tester) async{
    tester.view.physicalSize=const Size(1440,1100);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    String? destination;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:SingleChildScrollView(child:FinancialWorkspace(
      companyId:1,companyName:'Example',onNavigate:(v)=>destination=v,
      loader:(id,start,end) async=>{'current':{'project_count':1,'ongoing_count':1,'outstanding_fils':9000},'period':{'billed_gross_fils':12000},'attention':{'unpaid_invoices':1},'missing_variation_lpos':[{'quote_number':'QT-26-01','subject':'Extra ceiling','project_name':'Villa','total_fils':10000}]},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('Quotations awaiting approval'),findsNothing);
    await tester.ensureVisible(find.text('Variations without LPO'));
    await tester.tap(find.text('Variations without LPO'));await tester.pumpAndSettle();
    expect(find.text('QT-26-01 · Extra ceiling'),findsOneWidget);
    await tester.tap(find.text('Open projects'));await tester.pumpAndSettle();
    expect(destination,'projects');expect(tester.takeException(),isNull);
  });
  testWidgets('report search does not alter current balance source or reporting period',(tester) async{
    tester.view.physicalSize=const Size(1280,1000);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final calls=<(String,String)>[];
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:SingleChildScrollView(child:FinancialWorkspace(
      companyId:1,companyName:'Example',reportMode:true,
      loader:(id,start,end) async{calls.add((start,end));return {'projects':[{'project_number':'PRJ-1','name':'Villa ceiling','customer':'ABC','outstanding_fils':10000},{'project_number':'PRJ-2','name':'Office partition','customer':'XYZ','outstanding_fils':20000}],'current':{},'period':{}};},
    )))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Projects'));await tester.pumpAndSettle();
    expect(find.text('Villa ceiling'),findsOneWidget);expect(find.text('Office partition'),findsOneWidget);
    await tester.enterText(find.byType(TextField),'Villa');await tester.pumpAndSettle();
    expect(find.text('Office partition'),findsNothing);expect(find.text('Showing 1 of 2'),findsOneWidget);
    expect(calls.length,1);
    await tester.tap(find.text('Summary'));await tester.pumpAndSettle();
    await tester.tap(find.text('Last month'));await tester.pumpAndSettle();
    expect(calls.length,2);
    expect(tester.takeException(),isNull);
  });
}
