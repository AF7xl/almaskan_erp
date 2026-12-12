import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_readiness.dart';
import 'package:almaskan_erp/einvoicing_workspace.dart';

Map<String,dynamic> example()=> {
  'id':'test-a','company_id':1,'status':'issued','kind':'tax_invoice',
  'invoice_number':'TEST-01','billing_mode':'tax_percent','issued_at':'2026-12-12T06:00:00Z','supply_date':'2026-12-12',
  'company_snapshot':{'legal_name':'Synthetic Seller','address':'Test address','trn':'123456789012345'},
  'customer_snapshot':{'name':'Synthetic Buyer','address':'Test address','trn':'123456789012345'},
  'net_fils':10000,'vat_fils':500,'total_fils':10500,
  'lines':[{'description':'Test work','charge_fils':10000,'line_vat_fils':500}],
};
void main(){
  test('basic checks pass without granting transmission readiness',(){
    final r=EInvoiceReadiness(example());
    expect(r.gaps,isEmpty);
    expect(r.requiresBillingReview,isTrue);
    expect(r.reviews,isNotEmpty);
  });
  test('invalid snapshots and mismatched integer fils fail closed',(){
    final row=example();
    row['company_snapshot']={};
    row['total_fils']=10501;
    row['lines']=[{'description':'Test','charge_fils':9999,'line_vat_fils':500}];
    final r=EInvoiceReadiness(row);
    expect(r.gaps,contains('Saved seller legal name is missing.'));
    expect(r.gaps,contains('Saved invoice totals do not reconcile.'));
    expect(r.gaps,contains('Saved line amounts or VAT need reconciliation.'));
  });
  test('malformed rows do not throw',(){
    final row=example()..['lines']=[null,42]..['customer_snapshot']='invalid'..['net_fils']=1.5;
    expect(EInvoiceReadiness(row).gaps,isNotEmpty);
  });
  testWidgets('readiness screen filters unexpected foreign company rows and has no submit control',(tester) async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(
      companyId:1,connectionCall:(id,action) async=>{'configured':true,'state':'not_connected'},loader:(id) async=>[example(),{...example(),'id':'foreign','company_id':2,'invoice_number':'FOREIGN-ONLY'}],
    )))));
    await tester.pumpAndSettle();
    expect(find.textContaining('TEST-01'),findsOneWidget);
    expect(find.textContaining('FOREIGN-ONLY'),findsNothing);
    expect(find.text('Read-only preparation'),findsOneWidget);
    expect(find.text('Submit'),findsNothing);
  });
}
