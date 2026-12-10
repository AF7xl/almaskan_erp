import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/records_workspace.dart';

void main(){
  final records=<String,List<Record>>{
    'erp_customers':[{'id':'c','name':'Example Contractor','customer_type':'company','phone':'0501234567','email':'office@example.test','address':'Sharjah','trn':''}],
    'erp_projects':[
      {'id':'p1','name':'Villa ceiling','project_number':'PRJ-26-001','customer_id':'c','status':'ongoing','lpo_number':'LPO-1'},
      {'id':'p2','name':'Office partition','project_number':'PRJ-26-002','customer_id':'c','status':'completed','lpo_number':''},
    ],
    'erp_customer_contacts':[],
  };
  Future<List<Record>> load(String table,int companyId) async=>records[table]!;
  Future<Map<String,dynamic>> report(int id,String start,String end) async=>{'projects':[{'id':'p1','contract_net_fils':100000,'outstanding_fils':25000},{'id':'p2','contract_net_fils':200000,'outstanding_fils':0}],'customers':[{'id':'c','invoice_outstanding_fils':25000,'billed_gross_fils':300000,'received_fils':275000,'account_balance_fils':25000}]};
  testWidgets('project register filters, searches and shows financial figures',(tester) async{
    tester.view.physicalSize=const Size(1440,1000);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:SingleChildScrollView(child:RecordsWorkspace(companyId:1,projectsMode:true,loader:load,reportLoader:report)))));
    await tester.pumpAndSettle();
    expect(find.text('Villa ceiling'),findsOneWidget);expect(find.text('Office partition'),findsOneWidget);
    expect(find.text('AED 250.00'),findsOneWidget);
    await tester.tap(find.text('Ongoing (1)'));await tester.pumpAndSettle();
    expect(find.text('Office partition'),findsNothing);
    await tester.enterText(find.byType(TextField),'LPO-1');await tester.pumpAndSettle();
    expect(find.text('Villa ceiling'),findsOneWidget);
    await tester.tap(find.byTooltip('Card view'));await tester.pumpAndSettle();
    expect(find.text('Open project'),findsOneWidget);
    await tester.tap(find.text('Open project'));await tester.pumpAndSettle();
    expect(find.text('Project information'),findsOneWidget);
    expect(find.text('Quotations'),findsWidgets);
    expect(tester.takeException(),isNull);
  });
  testWidgets('customer details open linked project and adapt to narrow viewport',(tester) async{
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    String? opened;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:SingleChildScrollView(child:RecordsWorkspace(companyId:1,projectsMode:false,loader:load,reportLoader:report,onOpenProject:(id)=>opened=id)))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Open customer'));await tester.tap(find.text('Open customer'));await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Projects').first);await tester.tap(find.text('Projects').first);await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Villa ceiling'));await tester.tap(find.text('Villa ceiling'));await tester.pumpAndSettle();
    expect(opened,'p1');expect(tester.takeException(),isNull);
  });
}
