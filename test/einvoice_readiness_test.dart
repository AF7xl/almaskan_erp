import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_readiness.dart';
import 'package:almaskan_erp/einvoicing_workspace.dart';
import 'package:almaskan_erp/einvoice_selection.dart';

Map<String,dynamic> example()=> {
  'id':'test-a','company_id':1,'status':'issued','kind':'tax_invoice',
  'invoice_number':'TEST-01','billing_mode':'tax_percent','issued_at':'2026-12-12T06:00:00Z','supply_date':'2026-12-12',
  'company_snapshot':{'legal_name':'Synthetic Seller','address':'Test address','trn':'123456789012345'},
  'customer_snapshot':{'name':'Synthetic Buyer','address':'Test address','trn':'123456789012345'},
  'net_fils':10000,'vat_fils':500,'total_fils':10500,
  'lines':[{'description':'Test work','charge_fils':10000,'line_vat_fils':500}],
};
Future<void> openTab(WidgetTester tester,String key) async {
  final target=find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}
Future<void> openLiveOutgoing(WidgetTester tester) async {
  await openTab(tester,'einvoice-live-mode');
  await openTab(tester,'einvoice-outgoing-tab');
}
void main(){
  testWidgets('separate business checks use plain actions, hide payment controls and never save', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390,844));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final row=example();
    row['customer_snapshot']={...row['customer_snapshot'] as Map,'trn':'199000000200003'};
    var previews=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>
      TextButton(onPressed:()=>showEInvoicePreparation(context,[EInvoiceReadiness(row)],preview:(company,id)async{
        previews++;
        return {
          'status':'prepared_locally','send_enabled':false,'guide_version':1,'history_mode':'linked',
          'invoice_number':'TEST-01','net_fils':10000,'vat_fils':500,'total_fils':previews==1?10500:10600,
          'seller_details':{'name':'Synthetic Seller','trn':'123456789012345'},
          'buyer_details':{'name':'Synthetic Buyer','trn':'199000000200003','address':'Test address'},
          'blockers':['seller_tin_review','buyer_structured_address','production_identity_review'],
        };
      }),child:const Text('Open review')),
    ))));
    await tester.tap(find.text('Open review'));
    await tester.pumpAndSettle();
    expect(previews,1);
    expect(find.text('Check these details first'),findsOneWidget);
    expect(find.textContaining('company settings'),findsOneWidget);
    expect(find.textContaining('customer profile'),findsOneWidget);
    expect(find.text('Billing stage'),findsNothing);
    expect(find.text('Save draft'),findsNothing);
    expect(find.textContaining('TIN'),findsNothing);
    expect(find.textContaining('structured address'),findsNothing);
    expect(find.textContaining('Sending disabled'),findsNothing);
    await tester.ensureVisible(find.text('Check again'));
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(previews,2);
    expect(find.text('Invoice details changed'),findsOneWidget);
    expect(find.text('Save draft'),findsNothing);
    expect(tester.takeException(),isNull);
  });


  testWidgets('customer starts with a short practice workflow on a phone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390,844));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:EInvoicingWorkspace(companyId:1,
        loader:(_)async=>throw StateError('No accounting access on startup'),
        sandboxDocumentCall:(company,action,fields)async{
          expect(company,1);
          expect(action,'sandbox_invoice_list');
          return {'environment':'sandbox','send_enabled':false,'connection_ready':false,
            'operation_status':'listed','documents':[]};
        },
      ),
    ))));
    await tester.pumpAndSettle();
    for(final label in ['Dashboard','Create test invoice','Connection','Set up connection']){
      expect(find.text(label),findsOneWidget);
    }
    for(final label in ['Advanced tests','Test overview','API','XML','OAuth']){
      expect(find.textContaining(label),findsNothing);
    }
    expect(tester.takeException(),isNull);
  });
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
  testWidgets('outgoing register searches beyond 100 invoices and bounds the displayed page',(tester) async{
    tester.view.physicalSize=const Size(1400,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final records=[for(var i=0;i<125;i++){...example(),'id':'large-$i','invoice_number':'LARGE-$i'}];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(
      companyId:1,connectionCall:(id,action) async=>{'configured':true,'state':'not_connected'},loader:(id) async=>records,
    )))));
    await tester.pumpAndSettle();
    await openLiveOutgoing(tester);
    expect(find.byKey(const ValueKey('erp-einvoice-number-large-0')),findsOneWidget);
    expect(find.byKey(const ValueKey('erp-einvoice-number-large-50')),findsNothing);
    expect(find.text('Page 1 of 3'),findsOneWidget);
    await tester.ensureVisible(find.text('Next page'));
    await tester.tap(find.text('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Page 2 of 3'),findsOneWidget);
    expect(find.byKey(const ValueKey('erp-einvoice-number-large-50')),findsOneWidget);
    await tester.ensureVisible(find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first,'LARGE-124');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('erp-einvoice-number-large-124')),findsOneWidget);
    expect(find.text('Page 2 of 3'),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('readiness screen filters unexpected foreign company rows and has no submit control',(tester) async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(
      companyId:1,connectionCall:(id,action) async=>{'configured':true,'state':'not_connected'},loader:(id) async=>[example(),{...example(),'id':'foreign','company_id':2,'invoice_number':'FOREIGN-ONLY'}],
    )))));
    await tester.pumpAndSettle();
    await openLiveOutgoing(tester);
    expect(find.textContaining('TEST-01'),findsOneWidget);
    expect(find.textContaining('FOREIGN-ONLY'),findsNothing);
    expect(find.text('Read-only preparation'),findsOneWidget);
    expect(find.text('Validate sample invoice'),findsNothing);
    expect(find.text('ERP-generated sandbox test'),findsNothing);
    expect(find.text('Submit'),findsNothing);
  });

  testWidgets('dashboard and connection tabs share authorized status; no reconnect button after approval',(tester) async{
    var calls=0;
    Future<Map<String,dynamic>> status(int id,String action) async {
      expect(id,1);
      expect(action,'status');
      calls++;
      if(calls>2)throw StateError('offline');
      return {'configured':true,'state':'authorized','api_status':'verified','tin':'1990000001'};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,
      companyId:1,connectionCall:status,loader:(id) async=>[example()],
    )))));
    await tester.pumpAndSettle();
    await openTab(tester,'einvoice-dashboard-tab');
    expect(find.text('Connected (Sandbox)'),findsOneWidget);
    expect(find.text('Test business ID  1990000001'),findsNothing);
    expect(find.text('Provider sandbox overview'),findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Connected (Sandbox)'),findsOneWidget);
    expect(find.text('Test business ID  1990000001'),findsOneWidget);
    expect(find.text('Provider sandbox overview'),findsNothing);
    expect(find.text('Connect Wafeq'),findsNothing);
    expect(calls,2);
    await tester.ensureVisible(find.text('Refresh connection'));
    await tester.tap(find.text('Refresh connection'));
    await tester.pumpAndSettle();
    expect(find.text('Connected (Sandbox)'),findsNothing);
    expect(find.text('Status unavailable'),findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-dashboard-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-dashboard-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Status unavailable'),findsOneWidget);
    expect(find.text('Provider sandbox overview'),findsOneWidget);
    expect(calls,4);
  });
  testWidgets('changing company clears connection status',(tester) async{
    Future<Map<String,dynamic>> status(int id,String action) async=>id==1
      ?{'configured':true,'state':'authorized','api_status':'verified','tin':'1990000001'}
      :{'configured':true,'state':'not_connected'};
    Future<List<Map<String,dynamic>>> rows(int id) async=>[];
    Widget page(int id)=>MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:id,connectionCall:status,loader:rows))));
    await tester.pumpWidget(page(1));
    await tester.pumpAndSettle();
    await openTab(tester,'einvoice-dashboard-tab');
    expect(find.text('Connected (Sandbox)'),findsOneWidget);
    await tester.pumpWidget(page(2));
    await tester.pumpAndSettle();
    await openTab(tester,'einvoice-dashboard-tab');
    expect(find.text('Connected (Sandbox)'),findsNothing);
    expect(find.text('Not connected'),findsOneWidget);
  });

  testWidgets('read-only API check shares result across tabs and fails closed on rejection',(tester) async{
    var probes=0;
    Future<Map<String,dynamic>> call(int id,String action) async{
      expect(id,1);
      if(action=='status')return {'configured':true,'state':'authorized','tin':'1990000001',if(probes>0)'api_status':probes==1?'verified':'rejected'};
      expect(action,'probe');
      probes++;
      return probes==1?{'api_status':'verified','checked_at':'2026-12-12T08:00:00Z'}:{'api_status':'rejected','http_status':403};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:1,connectionCall:call,loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await openTab(tester,'einvoice-dashboard-tab');
    expect(find.text('Connection not checked'),findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Check access'));
    await tester.tap(find.text('Check access'));
    await tester.pumpAndSettle();
    expect(find.text('Connection verified'),findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-dashboard-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-dashboard-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Connection verified'),findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Check access'));
    await tester.tap(find.text('Check access'));
    await tester.pumpAndSettle();
    expect(find.text('Access denied'),findsOneWidget);
    expect(find.text('Connected (Sandbox)'),findsNothing);
    expect(probes,2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('validation requires approved invoice permission and only calls the sample action',(tester) async{
    var validations=0;
    Future<Map<String,dynamic>> call(int id,String action) async{
      expect(id,1);
      if(action=='status')return {'configured':true,'state':'authorized','api_status':'verified','tin':'1990000001','invoice_permission':true,'upgrade_state':'none'};
      expect(action,'validate_sample');
      validations++;
      return {'validation_status':'validated','invoice_number':'ERP-TEST-demo','route':'delivery','document_type':'380','errors':[],'warnings':[]};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:1,connectionCall:call,loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Validate sample invoice'));
    await tester.tap(find.text('Validate sample invoice'));
    await tester.pumpAndSettle();
    expect(find.text('Sample invoice validated'),findsOneWidget);
    expect(validations,1);
  });
  testWidgets('read-only grant cannot validate a sample invoice',(tester) async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:1,connectionCall:(id,action) async=>{'configured':true,'state':'authorized','api_status':'verified','invoice_permission':false},loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Validate sample invoice'),findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-connection-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Approve invoice permissions'),findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('saved sample submission requires confirmation and accepted sample cannot be resent',(tester) async{
    var sends=0,tracks=0;
    Future<Map<String,dynamic>> call(int id,String action) async{
      expect(id,1);
      if(action=='status')return {'configured':true,'state':'authorized','api_status':'verified','tin':'1990000001','invoice_permission':true,'upgrade_state':'none','sample':{'status':'validated','invoice_number':'ERP-TEST-demo'}};
      if(action=='send_sample'){sends++;return {'operation_status':'accepted','sample':{'status':'accepted','invoice_number':'ERP-TEST-demo','document_id':'inv_demo','submission_status':'queued'}};}
      expect(action,'track_sample');tracks++;
      return {'operation_status':'tracked','sample':{'status':'accepted','invoice_number':'ERP-TEST-demo','document_id':'inv_demo','submission_status':'queued','delivery_status':'sent','tdd_status':'not_reported'}};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:1,connectionCall:call,loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submit sandbox invoice'));
    await tester.tap(find.text('Submit sandbox invoice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sends,0);
    await tester.ensureVisible(find.text('Submit sandbox invoice'));
    await tester.tap(find.text('Submit sandbox invoice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm sandbox submission'));
    await tester.pumpAndSettle();
    expect(sends,1);
    expect(find.text('Submit sandbox invoice'),findsNothing);
    expect(find.text('Accepted by Wafeq (Sandbox)'),findsOneWidget);
    await tester.ensureVisible(find.text('Check delivery status'));
    await tester.tap(find.text('Check delivery status'));
    await tester.pumpAndSettle();
    expect(tracks,1);
    expect(find.text('Simulated delivery: sent'),findsOneWidget);
    expect(find.text('FTA: not_reported (sandbox)'),findsOneWidget);
  });
  testWidgets('uncertain sandbox result blocks resend until reconciliation',(tester) async{
    Future<Map<String,dynamic>> call(int id,String action) async{
      if(action=='status')return {'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true,'sample':{'status':'validated','invoice_number':'ERP-TEST-demo'}};
      throw StateError('connection lost');
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:1,connectionCall:call,loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submit sandbox invoice'));
    await tester.tap(find.text('Submit sandbox invoice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm sandbox submission'));
    await tester.pumpAndSettle();
    expect(find.text('Submission needs review — do not resend'),findsOneWidget);
    expect(find.text('Submit sandbox invoice'),findsNothing);
  });

  testWidgets('tracking failure displays safe reason and never offers resubmission',(tester) async{
    Future<Map<String,dynamic>> call(int id,String action) async{
      final sample={'status':'accepted','invoice_number':'ERP-TEST-demo','document_id':'inv_demo','submission_status':'queued'};
      if(action=='status')return {'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true,'sample':sample};
      expect(action,'track_sample');
      return {'operation_status':'tracking_unavailable','tracking_reason':'provider_http_error','tracking_http_status':404,'sample':sample};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:1,connectionCall:call,loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Check delivery status'));
    await tester.tap(find.text('Check delivery status'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Wafeq rejected the document lookup (HTTP 404)'),findsOneWidget);
    expect(find.text('Accepted by Wafeq (Sandbox)'),findsOneWidget);
    expect(find.text('Submit sandbox invoice'),findsNothing);
  });

  testWidgets('recognized delivery is visible even when tax status is unexpected',(tester) async{
    final sample={'status':'accepted','invoice_number':'ERP-TEST-demo','document_id':'inv_demo','submission_status':'queued','delivery_status':'sent','tdd_status':null};
    Future<Map<String,dynamic>> call(int id,String action) async{
      if(action=='status')return {'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true,'sample':sample};
      expect(action,'track_sample');
      return {'operation_status':'tracked','tracking_reason':'unexpected_tax_status','observed_tax_status':'pending','sample':sample};
    }
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:1,connectionCall:call,loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Check delivery status'));
    await tester.tap(find.text('Check delivery status'));
    await tester.pumpAndSettle();
    expect(find.text('Simulated delivery: sent'),findsOneWidget);
    expect(find.text('FTA status: unverified (sandbox)'),findsOneWidget);
    expect(find.textContaining('Provider tax status: pending'),findsOneWidget);
    expect(find.text('FTA: not_reported (sandbox)'),findsNothing);
    expect(find.text('Submit sandbox invoice'),findsNothing);
  });

  testWidgets('sandbox reported response is persisted as simulated, not real FTA reporting',(tester) async{
    final sample={'status':'accepted','invoice_number':'ERP-TEST-demo','document_id':'inv_demo','submission_status':'queued','provider_document_status':'delivered','delivery_status':'forwarded','sandbox_tax_response':'reported','tdd_status':null};
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,companyId:1,connectionCall:(id,action) async=>{'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true,'sample':sample},loader:(id) async=>[])))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Initial submission: queued'),findsOneWidget);
    expect(find.text('Wafeq document status: delivered'),findsOneWidget);
    expect(find.text('Tax report: Reported (simulated)'),findsOneWidget);
    expect(find.text('Real FTA reporting is disabled in sandbox.'),findsOneWidget);
    expect(find.text('FTA status: unverified (sandbox)'),findsNothing);
    expect(find.text('Submit sandbox invoice'),findsNothing);
  });

  testWidgets('outgoing register search filters ERP documents; future tabs do not claim working integrations',(tester) async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(
      companyId:1,connectionCall:(id,action) async=>{'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true},
      incomingCall:(id,action) async=>{'company_id':id,'environment':'live','send_enabled':false,'financial_posted':false,'sync_enabled':false,'review_enabled':false,'rows':[]},
      loader:(id) async=>[example(),{...example(),'id':'second','invoice_number':'OTHER-02'}],
    )))));
    await tester.pumpAndSettle();
    await openLiveOutgoing(tester);
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField),'TEST-01');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('erp-einvoice-number-test-a')),findsOneWidget);
    expect(find.byKey(const ValueKey('erp-einvoice-number-second')),findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-incoming-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-incoming-tab')));
    await tester.pumpAndSettle();
    expect(find.text('Supplier invoice inbox'),findsOneWidget);
    expect(find.textContaining('Live reception is disabled'),findsOneWidget);
    expect(find.text('Sync received invoices'),findsNothing);
    expect(find.text('Validate sample invoice'),findsNothing);
  });

  testWidgets('readiness dropdown fits narrow windows and long selected status',(tester) async{
    await tester.binding.setSurfaceSize(const Size(560,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(
      companyId:1,connectionCall:(id,action) async=>{'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true},
      loader:(id) async=>[example()],
    )))));
    await tester.pumpAndSettle();
    await openLiveOutgoing(tester);
    final dropdown=find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Basic checks passed').hitTestable().last);
    await tester.pumpAndSettle();
    expect(tester.takeException(),isNull);
    expect(find.byKey(const ValueKey('basic')),findsOneWidget);
    await tester.ensureVisible(find.text('Reset filters'));
    await tester.tap(find.text('Reset filters'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('all')),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  test('selection blocks credited, removed, normal and invalid invoices',(){
    expect(eInvoiceSelectionBlock(EInvoiceReadiness(example())),isNull);
    for(final changes in [
      {'_einvoice_credited':true},{'_einvoice_removed':true},{'kind':'invoice'},{'status':'draft'},{'total_fils':1},
    ]){
      expect(eInvoiceSelectionBlock(EInvoiceReadiness({...example(),...changes})),isNotNull);
    }
  });
  testWidgets('select eligible invoices and review locally without a provider call',(tester) async{
    final actions=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(
      companyId:1,connectionCall:(id,action) async{actions.add(action);return {'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true};},
      loader:(id) async=>[example(),{...example(),'id':'credited','invoice_number':'CREDITED','_einvoice_credited':true}],
    )))));
    await tester.pumpAndSettle();
    await openLiveOutgoing(tester);
    final eligible=find.byKey(const ValueKey('select-einvoice-test-a'));
    final blocked=find.byKey(const ValueKey('select-einvoice-credited'));
    expect(tester.widget<Checkbox>(blocked).onChanged,isNull);
    await tester.ensureVisible(eligible);
    await tester.tap(eligible);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'),findsOneWidget);
    await tester.ensureVisible(find.text('Review selected invoices'));
    await tester.tap(find.text('Review selected invoices'));
    await tester.pumpAndSettle();
    expect(find.text('Prepare e-invoice'),findsOneWidget);
    expect(find.text('The seller and customer have the same TRN'),findsOneWidget);
    expect(find.text('Save draft'),findsNothing);
    expect(find.text('Billing stage'),findsNothing);
    expect(find.textContaining('123456789012345'),findsNothing);
    await tester.ensureVisible(find.text('View business details'));
    await tester.tap(find.text('View business details'));
    await tester.pumpAndSettle();
    expect(find.textContaining('123456789012345'),findsNWidgets(2));
    expect(find.textContaining('Current structured address'),findsNothing);
    expect(find.textContaining('Nothing will be sent.'),findsOneWidget);
    expect(find.text('Total: AED 105.00'),findsOneWidget);
    expect(actions,isEmpty);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Refresh checks'));
    await tester.tap(find.text('Refresh checks'));
    await tester.pumpAndSettle();
    expect(find.text('0 selected'),findsOneWidget);
  });

  testWidgets('contract fixture validation uses only the separate check action',(tester) async{
    final actions=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,
      companyId:1,connectionCall:(id,action) async{
        actions.add(action);
        if(action=='status')return {'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true};
        return {'fixture_status':'validated','results':[
          {'stage':'advance','status':'validated','expected':{'net_fils':300000,'vat_fils':15000,'total_fils':315000},'route':'delivery','document_type':'380'},
          {'stage':'progress','status':'validated','expected':{'net_fils':400000,'vat_fils':20000,'total_fils':420000}},
          {'stage':'final','status':'validated','expected':{'net_fils':300000,'vat_fils':15000,'total_fils':315000}},
        ]};
      },loader:(id) async=>[],
    )))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Validate 3 contract test invoices'));
    await tester.tap(find.text('Validate 3 contract test invoices'));
    await tester.pumpAndSettle();
    expect(actions,['status','validate_percentage_fixtures']);
    expect(find.text('All 3 sandbox checks passed'),findsOneWidget);
    expect(find.text('Local total: AED 4200.00'),findsOneWidget);
    expect(find.textContaining('Provider amount reconciliation remains pending'),findsOneWidget);
  });

  testWidgets('contract submission is explicitly confirmed and uses stage-specific action',(tester) async{
    final actions=<String>[];
    final batch={'state':'prepared','next_stage':'advance','rows':[
      {'stage':'advance','status':'validated','invoice_number':'ERP-MAP-A','net_fils':300000,'vat_fils':15000,'total_fils':315000},
    ]};
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,
      companyId:1,loader:(id) async=>[],connectionCall:(id,action) async{
        actions.add(action);
        if(action=='status')return {'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true,'contract':batch};
        return {'operation_status':'accepted','contract':{...batch,'next_stage':'progress'}};
      },
    )))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submit advance test invoice'));
    await tester.tap(find.text('Submit advance test invoice'));
    await tester.pumpAndSettle();
    expect(actions,['status']);
    await tester.tap(find.text('Confirm test submission'));
    await tester.pumpAndSettle();
    expect(actions,['status','send_contract_advance']);
    expect(find.text('Submit progress test invoice'),findsOneWidget);
  });

  testWidgets('XML evidence is read separately without resubmitting invoices',(tester) async{
    final actions=<String>[];
    final accepted={'stage':'advance','status':'accepted','invoice_number':'ERP-MAP-A','net_fils':300000,'vat_fils':15000,'total_fils':315000,'xml_status':'mismatch','xml_result':{'checks':{'line':null}},'amount_status':'total_matched'};
    final batch={'state':'prepared','next_stage':null,'rows':[accepted]};
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(showDiagnostics:true,
      companyId:1,loader:(id) async=>[],connectionCall:(id,action) async{
        actions.add(action);
        if(action=='status')return {'configured':true,'state':'authorized','api_status':'verified','invoice_permission':true,'contract':batch};
        return {'operation_status':'xml_checked','contract':{...batch,'rows':[{...accepted,'xml_status':'matched','xml_result':{'status':'matched','verifier_version':2,'net_fils':300000,'vat_fils':15000,'total_fils':315000,'reference_count':0,'checks':{'amounts':true}}}]}};
      },
    )))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.tap(find.byKey(const ValueKey('einvoice-diagnostics-tab')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Verify electronic invoice XML'));
    await tester.tap(find.text('Verify electronic invoice XML'));
    await tester.pumpAndSettle();
    expect(actions,['status','verify_contract_xml']);
    expect(find.text('XML verification: Matched'),findsOneWidget);
    expect(find.text('XML net: AED 3000.00 • VAT: AED 150.00 • Total: AED 3150.00'),findsOneWidget);
  });
}
