import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/correction_editor.dart';
void main(){
  test('active allocation sums signed events, not original history alone',(){
    final rows=<CorrectionRow>[
      {'receipt_id':'r','invoice_id':'i','amount_fils':30000},
      {'receipt_id':'r','invoice_id':'i','amount_fils':-10000},
      {'receipt_id':'r','invoice_id':'j','amount_fils':5000},
      {'receipt_id':'r','invoice_id':'j','amount_fils':-5000},
      {'receipt_id':'other','invoice_id':'i','amount_fils':999},
    ];
    final active=activeReceiptAllocations(rows,'r');
    expect(active.length,1);
    expect(active.first['amount_fils'],20000);
  });
}
