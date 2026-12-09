import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/report_workspace.dart';

void main(){
  testWidgets('dashboard date presets reload period totals and preserve selection on refresh', (tester) async{
    tester.view.physicalSize=const Size(1200,1200);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls=<(String,String)>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:FinancialWorkspace(
      companyId:1,companyName:'Example',
      loader:(id,start,end) async{
        calls.add((start,end));
        return {'current':{'ongoing_count':2,'outstanding_fils':50000},'period':{'received_fils':calls.length==1?10000:20000},'attention':{},'activity':[]};
      },
    )))));
    await tester.pumpAndSettle();
    expect(find.text('AED 100.00'),findsOneWidget);
    expect(find.text('Pending quotations / variations'),findsNothing);
    expect(find.text('Quotations awaiting approval'),findsNothing);
    expect(find.text('Billed less costs'),findsNothing);
    expect(find.text('Total invoiced'),findsOneWidget);
    expect(find.text('Variations without LPO'),findsOneWidget);
    await tester.tap(find.text('Last month'));
    await tester.pumpAndSettle();
    final now=DateTime.now().toUtc().add(const Duration(hours:4));
    String date(DateTime d)=>d.toIso8601String().split('T').first;
    expect(calls.last,(date(DateTime(now.year,now.month-1,1)),date(DateTime(now.year,now.month,0))));
    final chosen=calls.last;
    expect(find.text('AED 200.00'),findsOneWidget);
    expect(find.text('AED 500.00'),findsOneWidget);
    await tester.tap(find.byTooltip('Refresh dashboard'));
    await tester.pumpAndSettle();
    expect(calls.last,chosen);
  });
  testWidgets('reports show simple tabs and recorded costs', (tester) async{
    tester.view.physicalSize=const Size(1200,900);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:FinancialWorkspace(
      companyId:1,companyName:'Example',reportMode:true,
      loader:(id,start,end) async=>{'current':{'project_count':3},'period':{'admin_cost_fils':10000,'material_purchase_cost_fils':20000},'projects':[],'customers':[],'months':[]},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('Summary'),findsOneWidget);
    expect(find.text('Approved contract gross'),findsNothing);
    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Total recorded costs'),findsOneWidget);
    expect(find.text('AED 300.00'),findsOneWidget);
  });
}
