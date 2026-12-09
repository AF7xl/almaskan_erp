import 'package:flutter_test/flutter_test.dart';
import 'package:excel/excel.dart';
import 'package:almaskan_erp/report_export.dart';

void main(){
  test('report workbook has separate period, current, project and VAT review sheets',(){
    final report=<String,dynamic>{'company_id':1,'start':'2026-12-01','end':'2026-12-09','generated_at':'2026-12-09',
      'current':{'contract_net_fils':120000,'outstanding_fils':32500},'period':{'billed_net_fils':50000,'purchase_vat_fils':1500},
      'projects':[{'project_number':'PRJ-26-01','name':'Example','customer':'Customer','status':'ongoing','contract_net_fils':120000}],
      'customers':[],'months':[]};
    final book=Excel.decodeBytes(financialWorkbook(report,'Example company'));
    expect(book.tables.keys,containsAll(['Summary','VAT review','Projects current','Customers current','Monthly movements']));
    expect(book.tables['Projects current']!.rows.length,2);
    expect(reportFils(reportSection(report,'current')['outstanding_fils']),32500);
  });
}
