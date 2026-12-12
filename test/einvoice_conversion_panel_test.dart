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
}
