import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_conversion_panel.dart';

void main(){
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
      call:(company,id) async=>{'status':'prepared_locally','send_enabled':false,'guide_version':1,'history_mode':'linked','suggested_stage':'advance','issue_date':'2026-12-12','invoice_number':'TEST-01','net_fils':300000,'vat_fils':15000,'total_fils':315000,'buyer_details':{'name':'Test Buyer','address':'Test street','trn':'199000000200003'},'seller_details':{'name':'Test Seller'},'blockers':['production_identity_review'],'prior_candidates':[]},
      draftCall:(company,id,options) async{sent.add(options);return {'status':'prepared_locally','draft_status':'draft_prepared','send_enabled':false,'total_fils':315000,'draft_prior_net_fils':0,'draft_remaining_fils':700000,'draft':{'invoice_number':'TEST-01'},'draft_requirements':['production_identity_review']};},
    )))));
    await tester.tap(find.text('Prepare invoice data'));
    await tester.pumpAndSettle();
    final build=find.ancestor(of:find.text('Build local draft'),matching:find.byWidgetPredicate((widget)=>widget is FilledButton));
    expect(tester.widget<FilledButton>(build).onPressed,isNull);
    await tester.ensureVisible(find.text('Choose payment due date'));
    await tester.tap(find.text('Choose payment due date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    for(final title in ['I reviewed the saved business details and ordinary UAE VAT registration.','I reviewed the contract and all earlier billing.','This is a distinct standard-rated supply invoice, not a duplicate payment claim.']){
      final tile=find.widgetWithText(CheckboxListTile,title);
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(build);
    await tester.tap(build);
    await tester.pumpAndSettle();
    expect(sent.single['stage'],'advance');
    expect(sent.single['due_date'],'2026-12-12');
    expect(sent.single['prior_ids'],isEmpty);
    expect(sent.single['scope_confirmed'],true);
    expect(sent.single.containsKey('total_fils'),false);
    expect(find.text('Structured draft prepared — not approved for sending'),findsOneWidget);
    expect(find.textContaining('Sending disabled'),findsOneWidget);
  });
}
