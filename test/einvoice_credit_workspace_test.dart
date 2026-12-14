import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_credit_workspace.dart';
void main(){
  final original={'company_id':1,'invoice_number':'CI-001','buyer_name':'Synthetic buyer','net_fils':1000000,'vat_fils':50000,'available_net_fils':1000000,'available_vat_fils':50000};
  test('exact amount and cumulative VAT preview',(){
    expect(creditFils('2000.00'),200000);
    expect(creditFils('1.001'),isNull);
    expect(creditPreview(original,200000)?['total_fils'],210000);
    expect(creditPreview(original,1000001),isNull);
    expect(creditPreview({'net_fils':20,'vat_fils':1,'available_net_fils':10,'available_vat_fils':0},10)?['vat_fils'],0);
  });
  testWidgets('workspace shows only matching company and preview never writes',(tester) async{
    final calls=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceCreditWorkspace(companyId:1,call:(company,action)async{
      calls.add(action);return {'company_id':company,'environment':'live','send_enabled':false,'financial_posted':false,'originals':[original,{...original,'company_id':2,'invoice_number':'FOREIGN'}],'plans':[]};
    })))));
    await tester.pumpAndSettle();
    expect(find.text('FOREIGN'),findsNothing);
    await tester.tap(find.text('Preview credit'));await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField,'Taxable credit amount (AED)'), '2000');
    await tester.pumpAndSettle();
    expect(find.textContaining('Total credit: AED'),findsOneWidget);
    expect(find.textContaining('Saving, issuing, sending and posting are not enabled'),findsOneWidget);
    expect(calls,['list_credit_workspace']);
  });
}
