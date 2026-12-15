import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/managed_wording.dart';
import 'package:almaskan_erp/document_wording_field.dart';

void main(){
  test('managed wording stays separated by document and field type',(){
    final rows=<WordingOption>[
      {'kind':'quotation_subject','value':'Ceiling works'},
      {'kind':'quotation_notes','value':'Delivery included'},
      {'kind':'quotation_terms','value':'Payment within 30 days'},
      {'kind':'invoice_subject','value':'Work completed'},
      {'kind':'tax_subject','value':'Final payment'},
      {'kind':'tax_notes','value':'Tax billing note'},
    ];
    expect(managedWords(rows,'quotation_subject'),['Ceiling works']);
    expect(managedWords(rows,'invoice_subject'),['Work completed']);
    expect(managedWords(rows,'tax_subject'),['Final payment']);
    expect(managedWords(rows,'invoice_notes'),isEmpty);
    expect(matchDocumentWording(managedWords(rows,'quotation_subject'),'ceil'),['Ceiling works']);
    expect(matchDocumentWording(managedWords(rows,'quotation_subject'),'final'),isEmpty);
    expect(wordingLimit('quotation_subject'),250);
    expect(wordingLimit('tax_notes'),5000);
  });
}
