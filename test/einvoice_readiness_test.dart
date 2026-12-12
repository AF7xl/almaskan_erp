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

  testWidgets('dashboard and connection tabs share authorized status; no reconnect button after approval',(tester) async{
    var calls=0;
    Future<Map<String,dynamic>> status(int id,String action) async {
      expect(id,1);
      expect(action,'status');
      calls++;
      if(calls>1)throw StateError('offline');
      return {'configured':true,'state':'authorized','tin':'1990000001'};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(
      companyId:1,connectionCall:status,loader:(id) async=>[example()],
    )))));
    await tester.pumpAndSettle();
    expect(find.text('Connected (Sandbox)'),findsOneWidget);
    expect(find.text('Test TIN: 1990000001'),findsNothing);
    expect(find.text('Outgoing invoice readiness'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Connected (Sandbox)'),findsOneWidget);
    expect(find.text('Test TIN: 1990000001'),findsOneWidget);
    expect(find.text('Outgoing invoice readiness'),findsNothing);
    expect(find.text('Connect Wafeq'),findsNothing);
    expect(calls,1);
    await tester.tap(find.text('Refresh connection'));
    await tester.pumpAndSettle();
    expect(find.text('Connected (Sandbox)'),findsNothing);
    expect(find.text('Status unavailable'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('einvoice-dashboard-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Status unavailable'),findsOneWidget);
    expect(find.text('Outgoing invoice readiness'),findsOneWidget);
    expect(calls,2);
  });
  testWidgets('changing company clears connection status',(tester) async{
    Future<Map<String,dynamic>> status(int id,String action) async=>id==1
      ?{'configured':true,'state':'authorized','tin':'1990000001'}
      :{'configured':true,'state':'not_connected'};
    Future<List<Map<String,dynamic>>> rows(int id) async=>[];
    Widget page(int id)=>MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(companyId:id,connectionCall:status,loader:rows))));
    await tester.pumpWidget(page(1));
    await tester.pumpAndSettle();
    expect(find.text('Connected (Sandbox)'),findsOneWidget);
    await tester.pumpWidget(page(2));
    await tester.pumpAndSettle();
    expect(find.text('Connected (Sandbox)'),findsNothing);
    expect(find.text('Not connected'),findsOneWidget);
  });

  testWidgets('read-only API check shares result across tabs and fails closed on rejection',(tester) async{
    var probes=0;
    Future<Map<String,dynamic>> call(int id,String action) async{
      expect(id,1);
      if(action=='status')return {'configured':true,'state':'authorized','tin':'1990000001'};
      expect(action,'probe');
      probes++;
      return probes==1?{'api_status':'verified','checked_at':'2026-12-12T08:00:00Z'}:{'api_status':'rejected','http_status':403};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(companyId:1,connectionCall:call,loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    expect(find.text('API access not tested'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Test API access'));
    await tester.tap(find.text('Test API access'));
    await tester.pumpAndSettle();
    expect(find.text('Read API verified'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('einvoice-dashboard-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Read API verified'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Test API access'));
    await tester.tap(find.text('Test API access'));
    await tester.pumpAndSettle();
    expect(find.text('API access rejected'),findsOneWidget);
    expect(find.text('Connected (Sandbox)'),findsNothing);
    expect(probes,2);
  });

  testWidgets('validation requires approved invoice permission and only calls the sample action',(tester) async{
    var validations=0;
    Future<Map<String,dynamic>> call(int id,String action) async{
      expect(id,1);
      if(action=='status')return {'configured':true,'state':'authorized','tin':'1990000001','invoice_permission':true,'upgrade_state':'none'};
      expect(action,'validate_sample');
      validations++;
      return {'validation_status':'validated','invoice_number':'ERP-TEST-demo','route':'delivery','document_type':'380','errors':[],'warnings':[]};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(companyId:1,connectionCall:call,loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Validate sample invoice'));
    await tester.tap(find.text('Validate sample invoice'));
    await tester.pumpAndSettle();
    expect(find.text('Sample invoice validated'),findsOneWidget);
    expect(validations,1);
  });
  testWidgets('read-only grant cannot validate a sample invoice',(tester) async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(companyId:1,connectionCall:(id,action) async=>{'configured':true,'state':'authorized','invoice_permission':false},loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    expect(find.text('Validate sample invoice'),findsNothing);
    await tester.tap(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Approve invoice permissions'),findsOneWidget);
  });
}
