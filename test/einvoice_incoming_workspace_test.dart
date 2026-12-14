import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_incoming_workspace.dart';
void main(){
 final row={'id':'incoming-ci','company_id':1,'supplier_name':'Fictional supplier','supplier_trn':'199000000200003','invoice_number':'CI-IN-001','issue_date':'2026-12-01','net_fils':500000,'vat_fils':25000,'total_fils':525000,'status':'pending_review','possible_existing_expense':true};
 test('incoming amounts and search',(){
  expect(incomingAmountsMatch(row),isTrue);
  expect(incomingAmountsMatch({...row,'total_fils':525001}),isFalse);
  expect(incomingVisible(row,'pending_review','fictional'),isTrue);
  expect(incomingVisible(row,'excluded',''),isFalse);
 });
 testWidgets('locked inbox is scoped and read-only',(tester)async{
  final calls=<String>[];
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceIncomingWorkspace(companyId:1,call:(company,action)async{
   calls.add(action);return {'company_id':company,'environment':'live','send_enabled':false,'financial_posted':false,'sync_enabled':false,'review_enabled':false,'rows':[row,{...row,'company_id':2,'supplier_name':'Foreign supplier'}]};
  })))));
  await tester.pumpAndSettle();
  expect(find.text('Foreign supplier'),findsNothing);
  expect(find.text('Possible existing expense'),findsOneWidget);
  await tester.ensureVisible(find.text('View invoice'));
  await tester.tap(find.text('View invoice'));await tester.pumpAndSettle();
  expect(find.text('Approve for accounting review'),findsNothing);
  expect(find.textContaining('VAT: AED'),findsOneWidget);
  expect(calls,['list_incoming_workspace']);
 });
}
