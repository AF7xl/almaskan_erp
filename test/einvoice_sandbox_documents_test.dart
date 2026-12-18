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
    await click(tester,'Try a practice invoice');
    expect(created,isFalse);
    await click(tester,'Create practice invoice');
    expect(created,isTrue);
    expect(find.textContaining('Fictional practice invoice'),findsOneWidget);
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
    expect(controller.message,'The sandbox database setup is incomplete. Contact InfitBooks support.');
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
          expect(fields,{'sandbox_id':'test-document'});saved={...saved!,'status':'validated','validation_contract_version':2,'revision':2,'scenario':'delivery'};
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
    await click(tester,'Load issued invoices');
    expect(find.textContaining('FOREIGN'),findsNothing);
    await click(tester,'Prepare sandbox e-invoice');
    expect(find.text('Create sandbox e-invoice?'),findsOneWidget);
    expect(actions,['sandbox_invoice_list','sandbox_invoice_list']);
    await click(tester,'Create test draft');
    await click(tester,'Validate with Wafeq');
    await click(tester,'Send sandbox e-invoice');
    expect(find.text('Send to Wafeq Sandbox?'),findsOneWidget);
    expect(actions.contains('sandbox_invoice_submit'),isFalse);
    await click(tester,'Confirm sandbox submission');
    await click(tester,'Check status');
    expect(find.text('Simulated delivery: sent'),findsOneWidget);
    expect(find.text('Amount verification: total matched'),findsOneWidget);
    expect(find.text('FTA reporting: not sent (Sandbox).'),findsOneWidget);
    expect(find.text('Send sandbox e-invoice'),findsNothing);
    expect(actions.where((a)=>a=='sandbox_invoice_submit').length,1);
    expect(tester.takeException(),isNull);
  });
}
