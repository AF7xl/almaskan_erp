import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/invoices_workspace.dart';
void main(){
  test('latest approved revision replaces historical approval, variations stay separate',(){
    final rows=<InvoiceRow>[
      {'family_id':'a','revision':0,'status':'approved'},
      {'family_id':'a','revision':1,'status':'approved'},
      {'family_id':'a','revision':2,'status':'draft'},
      {'family_id':'b','revision':0,'status':'approved'},
    ];
    final selected=effectiveQuotes(rows);
    expect(selected.length,2);
    expect(selected.firstWhere((r)=>r['family_id']=='a')['revision'],1);
  });
}
