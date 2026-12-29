import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_sandbox_documents.dart';
import 'package:almaskan_erp/wafeq_sandbox_connection.dart';

Future<void> click(WidgetTester tester,String text) async{
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}
void main(){
  testWidgets('fictional sandbox invoice does not call the ERP invoice loader',(tester)async{
    final controller=WafeqSandboxController(companyId:1,call:(_,__)async=>{});
    addTearDown(controller.dispose);
    await tester.binding.setSurfaceSize(const Size(1000,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    var created=false;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceSandboxDocuments(
      companyId:1,connection:controller,openConnection:(){},
      loader:(_)async=>throw StateError('Must not load accounting invoices'),
      call:(company,action,fields)async{
        expect(company,1);
        if(action=='sandbox_practice_prepare'){
          expect(fields,{'confirmed':true,'scenario':'delivery'});
          created=true;
          return {'environment':'sandbox','send_enabled':false,'operation_status':'prepared'};
        }
        expect(action,'sandbox_invoice_list');
        return {'environment':'sandbox','send_enabled':false,'operation_status':'listed','connection_ready':true,'documents':[
          if(created){'id':'sample-one','company_id':1,'source_invoice_number':'Fictional practice invoice','source_kind':'practice','invoice_number':'SBX-SAMPLE','status':'draft','net_fils':100000,'vat_fils':5000,'total_fils':105000,'scenario':'delivery','connection_matches':true}
        ]};
      },
    )))));
    await tester.pumpAndSettle();
    await click(tester,'Try a sample invoice');
    expect(created,isFalse);
    await click(tester,'Create practice invoice');
    expect(created,isTrue);
    expect(find.text('Sample invoice'),findsOneWidget);
    expect(find.textContaining('SBX-SAMPLE'),findsNothing);
    expect(find.textContaining('XML'),findsNothing);
    await click(tester,'View');
    await click(tester,'View details');
    expect(find.textContaining('SBX-SAMPLE'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  test('sandbox status distinguishes backend failure from missing credentials',()async{
    var unavailable=true;
    final controller=WafeqSandboxController(companyId:1,call:(id,action)async{
      expect(action,'status');
      if(unavailable)throw SandboxConnectionFailure(503,{'code':'SANDBOX_SCHEMA_UNAVAILABLE','error':'private diagnostic'});
      return {'environment':'sandbox','configured':false,'state':'not_connected','provider_setup':{'api_key_ready':false}};
    });
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(controller.label,'Status unavailable');
    expect(controller.canConnect,isFalse);
    expect(controller.message,'Practice setup is incomplete. Contact InfitBooks support.');
    unavailable=false;
    await controller.refresh();
    expect(controller.label,'Setup required');
    expect(controller.message,isNull);
    expect(controller.canConnect,isFalse);
  });
  testWidgets('customer completes provider-connected sandbox invoice workflow without live operations',(tester)async{
    await tester.binding.setSurfaceSize(const Size(1000,900));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final actions=<String>[];
    final controller=WafeqSandboxController(companyId:1,call:(id,action)async=>{});
    addTearDown(controller.dispose);
    Map<String,dynamic>? saved;
    final source={'id':'invoice-one','company_id':1,'status':'issued','kind':'tax_invoice','billing_mode':'tax_percent','invoice_number':'INV-001','total_fils':105000};
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceSandboxDocuments(
      companyId:1,connection:controller,openConnection:(){},
      loader:(_)async=>[source,{...source,'company_id':2,'invoice_number':'FOREIGN'}],
      call:(company,action,fields)async{
        expect(company,1);actions.add(action);
        if(action=='sandbox_invoice_list')return {'environment':'sandbox','send_enabled':false,'operation_status':'listed','connection_ready':true,'documents': [if(saved!=null)saved!]};
        if(action=='sandbox_invoice_prepare'){
          expect(fields,{'invoice_id':'invoice-one','confirmed':true});
          saved={'id':'test-document','company_id':1,'source_invoice_number':'INV-001','invoice_number':'SBX-001','total_fils':105000,'status':'draft','connection_matches':true};
        }else if(action=='sandbox_invoice_validate'){
          expect(fields,{'sandbox_id':'test-document'});saved={...saved!,'status':'validated','validation_current':true,'validation_contract_version':2,'revision':2,'scenario':'delivery'};
        }else if(action=='sandbox_invoice_submit'){
          expect(fields,{'sandbox_id':'test-document','confirmed':true,'validation_revision':2});saved={...saved!,'status':'accepted','document_id':'inv_test','submission_status':'queued'};
        }else if(action=='sandbox_invoice_track'){
          saved={...saved!,'delivery_status':'sent','amount_status':'total_matched','observed_total_fils':105000,'tracking_state':'verified'};
        }
        return {'environment':'sandbox','send_enabled':false,'operation_status':switch(action){'sandbox_invoice_prepare'=>'prepared','sandbox_invoice_validate'=>'validated','sandbox_invoice_submit'=>'accepted',_=>'tracked'}};
      },
    )))));
    await tester.pumpAndSettle();
    expect(actions,['sandbox_invoice_list']);
    await click(tester,'Use my invoice');
    expect(find.textContaining('FOREIGN'),findsNothing);
    await click(tester,'Make practice copy');
    expect(find.text('Create a practice copy?'),findsOneWidget);
    expect(actions,['sandbox_invoice_list','sandbox_invoice_list']);
    await click(tester,'Create test draft');
    await click(tester,'View');
    await click(tester,'Check invoice');
    await click(tester,'Send test invoice');
    expect(find.text('Send test invoice?'),findsOneWidget);
    expect(actions.contains('sandbox_invoice_submit'),isFalse);
    await click(tester,'Confirm test send');
    await click(tester,'Check status');
    expect(find.descendant(of:find.byKey(const ValueKey('practice-test-document')),matching:find.text('Awaiting delivery confirmation')),findsOneWidget);
    expect(find.text('Amount matches'),findsOneWidget);
    expect(find.textContaining('inv_test'),findsNothing);
    expect(find.text('Send test invoice'),findsNothing);
    expect(actions.where((a)=>a=='sandbox_invoice_submit').length,1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds:15));
    expect(actions.where((a)=>a=='sandbox_invoice_track').length,1);
    expect(tester.takeException(),isNull);
  });

  testWidgets('queued invoice retries by lookup only, then stops after a final answer',(tester) async {
    final controller = WafeqSandboxController(companyId: 1, call: (_, __) async => {});
    addTearDown(controller.dispose);
    final actions = <String>[];
    var checks = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: EInvoiceSandboxDocuments(companyId: 1, connection: controller, openConnection: () {},
        loader: (_) async => [], call: (company, action, fields) async {
          actions.add(action);
          const base = {'environment':'sandbox', 'send_enabled':false};
          if (action == 'sandbox_invoice_track') {
            checks++;
            return {...base, 'operation_status':checks < 2 ? 'tracking_unavailable' : 'tracked'};
          }
          return {...base, 'operation_status':'listed','connection_ready':true,'documents':[
            {'id':'one','company_id':1,'document_id':'inv_fixture','invoice_number':'SBX-1',
             'source_invoice_number':'INV-26-01','status':'accepted','submission_status':'queued',
             'connection_matches':true,'total_fils':88200,'amount_status':checks < 2 ? 'pending':'total_matched',
             'tracking_state':checks < 2 ? 'unavailable':'verified',
             'tracking_reason':checks == 1 ? 'not_found':null,
             if(checks == 2) 'delivery_status':'forwarded',
             if(checks == 2) 'tax_observation':'simulated_reported'}
          ]};
        }),
    ))));
    await tester.pumpAndSettle();
    await click(tester,'View');
    expect(find.textContaining('Do not resend.'), findsOneWidget);
    await click(tester,'Check status');
    expect(find.textContaining('Checking again automatically'), findsOneWidget);
    await tester.pump(const Duration(seconds:10));
    await tester.pumpAndSettle();
    expect(find.textContaining('Buyer receipt is unconfirmed'), findsOneWidget);
    expect(find.text('Test report · Reported'), findsOneWidget);
    expect(find.textContaining('inv_fixture'), findsNothing);
    await tester.pump(const Duration(seconds:40));
    expect(checks,2);
    expect(actions.toSet(),{'sandbox_invoice_list','sandbox_invoice_track'});
  });
}
