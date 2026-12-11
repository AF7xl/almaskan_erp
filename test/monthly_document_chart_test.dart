import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/monthly_document_chart.dart';
import 'package:almaskan_erp/report_workspace.dart';

void main(){
  test('twelve months count issued records using Dubai month boundaries',(){
    final result=monthlyDocumentCounts('2026-12-11',[
      {'id':'q1','issued_at':'2026-01-01T00:00:00+04:00'},
      {'id':'q1','issued_at':'2026-01-01T00:00:00+04:00'},
      {'id':'q2','issued_at':'2026-11-30T20:00:00Z'},
      {'id':'draft','issued_at':null},
      {'id':'old','issued_at':'2025-12-31T19:59:59Z'},
      {'id':'future','issued_at':'2026-12-11T20:00:00Z'},
    ],[
      {'id':'i1','issued_at':'2026-11-30T19:59:59Z'},
      {'id':'i2','issued_at':'2026-12-11T19:59:59Z'},
    ]);
    expect(result.length,12);
    expect(result.first,{'month':'2026-01','quotations':1,'invoices':0});
    expect(result[1],{'month':'2026-02','quotations':0,'invoices':0});
    expect(result[10],{'month':'2026-11','quotations':0,'invoices':1});
    expect(result.last,{'month':'2026-12','quotations':1,'invoices':1});
  });
  testWidgets('dashboard shows at most five activities and count chart',(tester) async{
    tester.view.physicalSize=const Size(1440,1200);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:FinancialWorkspace(
      companyId:1,companyName:'Synthetic',loader:(id,start,end) async=>{'activity':[
        for(var i=1;i<=8;i++){'title':'Activity $i','detail':'Synthetic detail','at':'2026-12-11T08:00:00Z'},
      ],'monthly_submissions':monthlyDocumentCounts(end,[],[])},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('Activity 5'),findsOneWidget);
    expect(find.text('Activity 6'),findsNothing);
    expect(find.byType(MonthlyDocumentChart),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('chart scrolls horizontally on narrow screens',(tester) async{
    tester.view.physicalSize=const Size(360,800);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:MonthlyDocumentChart(
      end:'2026-12-11',months:monthlyDocumentCounts('2026-12-11',[
        {'id':'q','issued_at':'2026-12-01T08:00:00Z'},
      ],[]),
    )))));
    await tester.pumpAndSettle();
    expect(find.text('Quotations & variations'),findsOneWidget);
    expect(find.text('Invoices & tax invoices'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
