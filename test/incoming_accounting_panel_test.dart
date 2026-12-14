import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/incoming_accounting_panel.dart';
void main(){
 test('exact incoming payment amount parser',(){
  expect(incomingFils('5250.00'),525000);
  expect(incomingFils('1.001'),isNull);
  expect(incomingFils('-1'),isNull);
 });
 testWidgets('supplier payable view is scoped and locked',(tester)async{
  final actions=<String>[];
  final row={'company_id':1,'id':'ci','supplier_name':'Fictional supplier','invoice_number':'CI-001','total_fils':525000,'paid_fils':200000,'outstanding_fils':325000,'payments':[]};
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:SupplierPayablesDialog(companyId:1,call:(company,action,args)async{
    actions.add(action);return {'company_id':company,'environment':'live','payment_enabled':false,'rows':[row,{...row,'company_id':2,'supplier_name':'Foreign supplier'}]};
  }))));
  await tester.pumpAndSettle();
  expect(find.textContaining('Fictional supplier'),findsOneWidget);
  expect(find.textContaining('Foreign supplier'),findsNothing);
  expect(find.text('Record payment'),findsNothing);
  expect(actions,['list_supplier_payables']);
 });
}
