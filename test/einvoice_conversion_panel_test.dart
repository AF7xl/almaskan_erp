import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_conversion_panel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main(){
  test('preparation diagnostics distinguish session, access, missing service and backend errors',(){
    for(final status in [400,401,403,404,429,500,503]){
      expect(eInvoicePreparationFailure(status),isNot(contains('$status')));
      expect(eInvoicePreparationFailure(status),isNot(contains('backend')));
    }
    expect(eInvoicePreparationFailure(401),contains('Sign in'));
    expect(eInvoicePreparationFailure(403),contains('administrator'));
    expect(eInvoicePreparationFailure(404),contains('support'));
    expect(eInvoicePreparationFailure(0),'Unable to prepare invoice. Retry.');
  });
  testWidgets('failed preview exposes safe status and allows rechecking',(tester) async{
    var calls=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceConversionPanel(
      companyId:1,invoiceId:'test',simple:true,call:(company,id) async{
        calls++;
        if(calls==1)throw const FunctionException(status:503,details:'secret backend response');
        return {'status':'prepared_locally','send_enabled':false,'invoice_number':'TEST-01'};
      },
    )))));
    await tester.pumpAndSettle();
    expect(find.textContaining('We could not prepare this invoice.'),findsOneWidget);
    expect(find.textContaining('secret backend response'),findsNothing);
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(calls,2);
    expect(find.text('Invoice check incomplete'),findsOneWidget);
    expect(find.text('Save draft'),findsNothing);
    expect(find.text('Check again'),findsOneWidget);
    expect(find.textContaining('Sending disabled'),findsNothing);
  });
  test('payment terms use the saved invoice calendar date across month and year boundaries',(){
    expect(eInvoiceDueDate('2026-12-12',0),'2026-12-12');
    expect(eInvoiceDueDate('2026-12-12',7),'2026-12-19');
    expect(eInvoiceDueDate('2026-12-12',15),'2026-12-27');
    expect(eInvoiceDueDate('2026-12-12',30),'2027-01-11');
    expect(eInvoiceDueDate('2026-12-12',60),'2027-02-10');
    expect(eInvoiceDueDate('2028-02-22',7),'2028-02-29');
    expect(eInvoiceDueDate('2026-02-30',7),isNull);
    expect(eInvoiceDueDate(null,7),isNull);
    expect(eInvoiceDueDate('2026-12-12',-1),isNull);
  });

  testWidgets('prepare selected saved invoice; show conversion and block sending',(tester) async{
    final calls=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceConversionPanel(
      companyId:1,invoiceId:'invoice-test',call:(company,id) async{
        calls.add('$company:$id');
        return {'status':'prepared_locally','send_enabled':false,'invoice_number':'TEST-01','net_fils':300000,'vat_fils':15000,'total_fils':315000,'line':{'description':'30% Gypsum works','quantity':1,'unit_code':'E48','tax_percent':5},'blockers':['contract_history_review','production_identity_review']};
      },
    )))));
    expect(calls,isEmpty);
    await tester.tap(find.text('Prepare invoice data'));
    await tester.pumpAndSettle();
    expect(calls,['1:invoice-test']);
    expect(find.text('Financial conversion passed — local preview'),findsOneWidget);
    expect(find.textContaining('Manual invoices have no reliable automatic contract link'),findsOneWidget);
    expect(find.textContaining('Sending disabled'),findsOneWidget);
  });

  testWidgets('guided draft requires explicit confirmations and uses date and stage only',(tester) async{
    final sent=<Map<String,dynamic>>[];
    await tester.binding.setSurfaceSize(const Size(900,1100));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceConversionPanel(
      companyId:1,invoiceId:'invoice-test',
      call:(company,id) async=>{'status':'prepared_locally','send_enabled':false,'guide_version':1,'history_mode':'linked','suggested_stage':'advance','base_fils':1000000,'previous_net_fils':0,'issue_date':'2026-12-12','invoice_number':'TEST-01','net_fils':300000,'vat_fils':15000,'total_fils':315000,'buyer_details':{'name':'Test Buyer','address':'Test street','trn':'199000000200003'},'seller_details':{'name':'Test Seller'},'blockers':['production_identity_review'],'prior_candidates':[]},
      draftCall:(company,id,options) async{sent.add(options);return {'status':'prepared_locally','draft_status':'draft_prepared','send_enabled':false,'total_fils':315000,'draft_prior_net_fils':0,'draft_remaining_fils':700000,'draft':{'invoice_number':'TEST-01'},'draft_requirements':['production_identity_review']};},
    )))));
    await tester.tap(find.text('Prepare invoice data'));
    await tester.pumpAndSettle();
    final build=find.ancestor(of:find.text('Build local draft'),matching:find.byWidgetPredicate((widget)=>widget is FilledButton));
    expect(tester.widget<FilledButton>(build).onPressed,isNull);
    expect(find.text('• Tick the business details confirmation in step 1.'),findsOneWidget);
    expect(find.text('• Select payment terms or a custom due date in step 2.'),findsOneWidget);
    final stage=find.byKey(const ValueKey('billing-stage-advance'));
    await tester.ensureVisible(stage);
    await tester.tap(stage);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Final').last);
    await tester.pumpAndSettle();
    expect(find.text('Final requires earlier billing and no remaining contract balance.'),findsOneWidget);
    expect(find.text('• Final requires earlier billing and no remaining contract balance.'),findsOneWidget);
    final finalStage=find.byKey(const ValueKey('billing-stage-final'));
    await tester.ensureVisible(finalStage);
    await tester.tap(finalStage);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Progress').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('billing-stage-progress')),findsOneWidget);
    expect(find.text('Final requires earlier billing and no remaining contract balance.'),findsNothing);
    final term=find.byKey(const ValueKey('payment-term-30'));
    await tester.ensureVisible(term);
    await tester.tap(term);
    await tester.pumpAndSettle();
    expect(find.text('Payment due: 2027-01-11'),findsOneWidget);
    expect(tester.widget<ChoiceChip>(term).selected,isTrue);
    final week=find.byKey(const ValueKey('payment-term-7'));
    await tester.ensureVisible(week);
    await tester.tap(week);
    await tester.pumpAndSettle();
    expect(find.text('Payment due: 2026-12-19'),findsOneWidget);
    for(final title in ['I reviewed the saved business details and ordinary UAE VAT registration.','I reviewed the contract and all earlier billing.','This is a distinct standard-rated supply invoice, not a duplicate payment claim.']){
      final tile=find.widgetWithText(CheckboxListTile,title);
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }
    expect(find.text('Complete before building the draft'),findsNothing);
    expect(tester.widget<FilledButton>(build).onPressed,isNotNull);
    await tester.ensureVisible(build);
    await tester.tap(build);
    await tester.pumpAndSettle();
    expect(sent.single['stage'],'progress');
    expect(sent.single['due_date'],'2026-12-19');
    expect(sent.single['prior_ids'],isEmpty);
    expect(sent.single['scope_confirmed'],true);
    expect(sent.single.containsKey('total_fils'),false);
    expect(find.text('Structured draft prepared — not approved for sending'),findsOneWidget);
    await tester.ensureVisible(term);
    await tester.tap(term);
    await tester.pumpAndSettle();
    expect(find.text('Payment due: 2027-01-11'),findsOneWidget);
    expect(find.text('Structured draft prepared — not approved for sending'),findsNothing);
    expect(find.textContaining('Sending disabled'),findsOneWidget);
  });

  testWidgets('simple flow prepares automatically and checks once after a single explicit review',(tester) async{
    final actions=<String>[];
    await tester.binding.setSurfaceSize(const Size(900,1100));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceConversionPanel(
      companyId:1,invoiceId:'invoice-test',simple:true,
      call:(company,id) async{actions.add('preview');return {'status':'prepared_locally','send_enabled':false,'guide_version':1,'history_mode':'linked','suggested_stage':'advance','base_fils':1000000,'previous_net_fils':0,'issue_date':'2026-12-12','invoice_number':'TEST-01','net_fils':300000,'vat_fils':15000,'total_fils':315000,'blockers':['production_identity_review']};},
      draftCall:(company,id,options) async{
        actions.add('save');
        expect(options['details_confirmed'],true);expect(options['history_confirmed'],true);expect(options['scope_confirmed'],true);
        return {'draft_status':'draft_prepared','send_enabled':false,'archive_status':'saved_locally','archive_id':'test-draft','draft_requirements':['production_identity_review'],'local_recheck':{'status':'local_evidence_matches','send_enabled':false},'local_review':{'status':'local_review_recorded','send_enabled':false}};
      },
      recheck:(company,id) async{expect(id,'test-draft');actions.add('recheck');return {'status':'local_evidence_matches','send_enabled':false};},
    )))));
    await tester.pumpAndSettle();
    expect(actions,['preview']);
    expect(find.text('Prepare invoice data'),findsNothing);
    final term=find.byKey(const ValueKey('payment-term-30'));
    await tester.ensureVisible(term);await tester.tap(term);await tester.pumpAndSettle();
    final confirmation=find.byKey(const ValueKey('single-review-confirmation'));
    await tester.ensureVisible(confirmation);await tester.tap(confirmation);await tester.pumpAndSettle();
    final button=find.text('Save draft');
    await tester.ensureVisible(button);await tester.tap(button);await tester.pumpAndSettle();
    expect(actions,['preview','save']);
    expect(find.text('Draft saved'),findsOneWidget);
    expect(find.text('Open Live → Draft Register to review it before sending.'),findsOneWidget);
    expect(find.text('View structured invoice data'),findsNothing);
    expect(find.textContaining('Sending disabled'),findsNothing);
    expect(find.text('Save draft'),findsNothing);
    expect(find.textContaining('Financial conversion'),findsNothing);
    expect(find.textContaining('production taxpayer'),findsNothing);
    final other=find.byKey(const ValueKey('payment-term-7'));
    await tester.ensureVisible(other);await tester.tap(other);await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(confirmation).value,false);
  });
}
