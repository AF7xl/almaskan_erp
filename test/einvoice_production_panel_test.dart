import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_production_panel.dart';
void main(){
  const id='11111111-1111-4111-8111-111111111111';
  Map<String,dynamic> validation()=>{'status':'confirmation_required','environment':'live','company_id':1,'send_enabled':true,'invoice_number':'CI-001','total_fils':10500,'net_fils':10000,'vat_fils':500,'validation_id':id,'payload_sha256':List.filled(64,'a').join()};
  testWidgets('release lock cannot expose confirmation',(tester) async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:EInvoiceProductionPanel(companyId:1,draftId:id,invoiceNumber:'CI-001',totalFils:10500,call:(company,action,fields) async=>{'status':'blocked','reason':'production_release_locked','send_enabled':false}))));
    await tester.tap(find.text('Check submission readiness'));await tester.pumpAndSettle();
    expect(find.text('Confirm & Submit E-Invoice'),findsNothing);
    expect(find.textContaining('Production sending is not enabled'),findsOneWidget);
  });
  testWidgets('explicit confirmation binds validated fingerprint; uncertainty never auto retries',(tester) async{
    final calls=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:EInvoiceProductionPanel(companyId:1,draftId:id,invoiceNumber:'CI-001',totalFils:10500,call:(company,action,fields) async{
      calls.add(action);
      if(action=='prepare_submission'){return validation();}
      expect(fields['confirmed'],isTrue);expect(fields['validation_id'],id);expect(fields['payload_sha256'],List.filled(64,'a').join());
      throw StateError('timeout');
    }))));
    await tester.tap(find.text('Check submission readiness'));await tester.pumpAndSettle();
    expect(calls,['prepare_submission']);
    await tester.tap(find.text('Confirm & Submit E-Invoice'));await tester.pumpAndSettle();
    expect(calls,['prepare_submission','confirm_submission']);
    expect(find.textContaining('Do not resend'),findsOneWidget);
    expect(find.text('Confirm & Submit E-Invoice'),findsNothing);
    expect(find.text('Check submission readiness'),findsNothing);
  });
  test('mismatched company or totals cannot confirm',(){
    expect(validConfirmation(validation(),2,'CI-001',10500),isFalse);
    expect(validConfirmation(validation(),1,'CI-001',10501),isFalse);
    expect(validConfirmation(validation(),1,'OTHER',10500),isFalse);
  });
}
