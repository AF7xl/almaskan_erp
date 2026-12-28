import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:almaskan_erp/einvoice_credit_pdf.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('M59 real Chrome renders credit PDFs using app-bundled fonts', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Synthetic PDF test'))));
    final original={'invoice_number':'CI-001','buyer_name':'Synthetic buyer'};
    final preview=await buildCreditPreviewPdf(original,{'net_fils':200000,'vat_fils':10000,'total_fils':210000},'Synthetic reduction').timeout(const Duration(seconds:30));
    expect(String.fromCharCodes(preview.take(5)),'%PDF-');
    final p=<String,dynamic>{'status':'verified_credit_document','environment':'live','xml_verified':true,'send_enabled':false,'credit_note_number':'ECN-CI-001','issue_date':'2026-12-14','original_invoice_number':'CI-001','original_issue_date':'2026-12-01','seller':{'name':'Synthetic seller','address':'Synthetic address','trn':'199000000100003'},'buyer':{'name':'Synthetic buyer','address':'Synthetic address','trn':'199000000200003'},'reason':'Agreed reduction','reason_code':'DL8.61.1.C','before_net_fils':1000000,'after_net_fils':800000,'net_fils':200000,'vat_fils':10000,'total_fils':210000,'xml_text':'<CreditNote/>','xml_sha256':List.filled(64,'a').join()};
    expect(verifiedCreditDocument(p),isTrue);
    final verified=await buildVerifiedCreditPdf(p).timeout(const Duration(seconds:30));
    expect(String.fromCharCodes(verified.take(5)),'%PDF-');
  },timeout:const Timeout(Duration(minutes:2)));
}
