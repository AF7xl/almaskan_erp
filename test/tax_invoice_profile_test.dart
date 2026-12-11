import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/save_commercial_document.dart';
void main(){
  test('tax invoice preflight requires company TRN, address and supply date',(){
    expect(taxInvoiceProfileError({'trn':'','address':''},'2026-12-11'),contains('15-digit TRN'));
    expect(taxInvoiceProfileError({'trn':'100000000000003','address':''},'2026-12-11'),contains('company address'));
    expect(taxInvoiceProfileError({'trn':'100000000000003','address':'Synthetic address'},null),contains('supply date'));
    expect(taxInvoiceProfileError({'trn':'100000000000003','address':'Synthetic address'},'2026-12-11'),isNull);
  });
}
