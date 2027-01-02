import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/quote_math.dart';
import 'package:almaskan_erp/quotation_pdf.dart';
import 'package:almaskan_erp/invoice_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('700 independently edited items retain exact fils; 701 rejected', () {
    expect(commercialLineLimit, 700);
    final lines = [
      for (var i = 1; i <= commercialLineLimit; i++)
        quoteLineFils('${i % 7 + 1}', '${i + 10}.25', 'SQM')!,
    ];
    var expected = 0;
    for (var i = 1; i <= 700; i++) {
      expected += (i % 7 + 1) * ((i + 10) * 100 + 25);
    }
    expect(calculateQuote(lines, 'none', '')!.net, expected);
    expect(calculateQuote(lines, 'none', '')!.vat, (expected * 5 + 50) ~/ 100);
    expect(calculateQuote([...lines, 100], 'none', ''), isNull);

    final before = lines[349];
    lines.removeAt(349);
    expect(calculateQuote(lines, 'none', '')!.net, expected - before);
    lines.insert(349, 12345);
    expect(calculateQuote(lines, 'none', '')!.net, expected - before + 12345);
  });

  test('700-row quotation and matching invoice PDF render', () async {
    final rows = [
      for (var i = 1; i <= 700; i++)
        {'line_no':i, 'description':'QA ITEM-$i synthetic',
          'quantity':2, 'unit':'SQM', 'rate':10,
          'gross_fils':2000, 'charge_fils':2000, 'net_fils':2000},
    ];
    final q = <String,dynamic>{
      'kind':'quotation','quote_number':'QT-TEST-700','created_at':'2027-01-02',
      'company_snapshot':{'legal_name':'Synthetic QA Company','address':'Sharjah, UAE'},
      'customer_snapshot':{'name':'Synthetic QA Customer','address':'Sharjah, UAE'},
      'project_snapshot':{'name':'Synthetic capacity project'},
      'subject':'700 line regression',
      'lines':rows,'section_headers':[{'before':350,'text':'Middle section'}],
      'subtotal_fils':1400000,'net_fils':1400000,'vat_fils':70000,'total_fils':1470000,
    };
    for (final pdf in [
      await buildQuotationPdf(q),
      await buildInvoicePdf({...q,'kind':'invoice','invoice_number':'INV-TEST-700'}),
    ]) {
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      expect(pdf.length, greaterThan(1000));
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
