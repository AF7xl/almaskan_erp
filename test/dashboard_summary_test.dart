import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/report_workspace.dart';

void main(){
  test('pending quotations count latest issued families, not revisions or drafts',(){
    final pending=pendingQuotationFamilies([
      {'family_id':'a','revision':0,'status':'issued'},
      {'family_id':'a','revision':1,'status':'approved'},
      {'family_id':'b','revision':0,'status':'issued'},
      {'family_id':'b','revision':1,'status':'draft'},
      {'family_id':'c','revision':0,'status':'draft'},
    ]);
    expect(pending.length,1);
    expect(pending.single['family_id'],'b');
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
