import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_credit_workspace.dart';
import 'package:almaskan_erp/einvoice_credit_pdf.dart';
void main(){
  final original={'company_id':1,'invoice_number':'CI-001','buyer_name':'Synthetic buyer','net_fils':1000000,'vat_fils':50000,'available_net_fils':1000000,'available_vat_fils':50000};
  TestWidgetsFlutterBinding.ensureInitialized();
  test('credit statuses distinguish accounting and later provider issues',(){
    expect(creditStatus({'status':'posted','delivery_status':'delivered_confirmed','reporting_status':'reported'}),'Posted to accounts');
    expect(creditStatus({'status':'posted','delivery_status':'delivered_confirmed','reporting_status':'withdrawn'}),'Posted — subsequent status needs attention');
    expect(creditStatus({'status':'uncertain'}),'Submission unconfirmed');
    expect(creditStatus({'status':'accepted','delivery_status':'delivered_confirmed','reporting_status':'reported'}),'Verified — not posted');
  });
  test('draft PDF produces real PDF bytes',() async{
    final bytes=await buildCreditPreviewPdf(original,creditPreview(original,200000)!,'Synthetic reduction');
    expect(String.fromCharCodes(bytes.take(5)),'%PDF-');
  });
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
    expect(find.text('Save credit draft'),findsNothing);
    expect(find.text('Export draft PDF'),findsOneWidget);
  });
}
