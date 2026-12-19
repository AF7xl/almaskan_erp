import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_draft_register.dart';

void main(){
  test('local status never implies electronic transmission',(){
    expect(localDraftStatus({'source_state':'version_matches'}),'Review required');
    expect(localDraftStatus({'source_state':'version_matches','local_review_at':'2026-12-14'}),'Reviewed locally');
    expect(localDraftStatus({'source_state':'credited','local_review_at':'2026-12-14'}),'Needs attention');
  });
  testWidgets('register is scoped, read only and clears on company switch',(tester) async{
    final actions=<String>[];
    Future<Map<String,dynamic>> call(int id,String action) async{
      actions.add('$id:$action');
      return {'send_enabled':false,'draft_rows':[
        {'company_id':1,'send_enabled':false,'invoice_number':'LOCAL-ONE','buyer_name':'Synthetic Buyer','source_state':'version_matches','total_fils':10500,'id':'draft-one','stage':'progress','requirements':['due_date_review']},
        {'company_id':2,'send_enabled':false,'invoice_number':'LOCAL-TWO','source_state':'credited','total_fils':10500,'id':'draft-two'},
        {'company_id':1,'send_enabled':true,'invoice_number':'UNSAFE-ROW'},
      ]};
    }
    Widget page(int id)=>MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceDraftRegister(companyId:id,call:call,recheck:(company,draft) async=>{'status':'local_evidence_matches','send_enabled':false}))));
    await tester.pumpWidget(page(1));await tester.pumpAndSettle();
    expect(find.textContaining('LOCAL-ONE'),findsOneWidget);
    expect(find.textContaining('LOCAL-TWO'),findsNothing);
    expect(find.textContaining('UNSAFE-ROW'),findsNothing);
    await tester.tap(find.textContaining('LOCAL-ONE'));await tester.pumpAndSettle();
    expect(find.textContaining('draft-one'),findsNothing);
    expect(find.text('Invoice: LOCAL-ONE'),findsOneWidget);
    expect(find.text('Progress payment'),findsOneWidget);
    expect(find.text('Check the payment due date.'),findsOneWidget);
    expect(find.textContaining('due_date_review'),findsNothing);
    expect(find.text('Saved invoice matches the draft. Business, tax and billing checks are still required.'),findsOneWidget);
    expect(find.text('Submit'),findsNothing);
    await tester.tap(find.text('Close'));await tester.pumpAndSettle();
    await tester.pumpWidget(page(2));await tester.pumpAndSettle();
    expect(find.textContaining('LOCAL-ONE'),findsNothing);
    expect(find.textContaining('LOCAL-TWO'),findsOneWidget);
    expect(find.textContaining('Credited — blocked'),findsOneWidget);
    expect(actions,['1:list_local_drafts','2:list_local_drafts']);
  });
}
