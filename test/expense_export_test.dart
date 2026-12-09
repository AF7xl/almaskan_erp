import 'package:flutter_test/flutter_test.dart';
import 'package:excel/excel.dart';
import 'package:almaskan_erp/expense_export.dart';
void main(){
  test('separate registers preserve one supplier invoice and reconcile split rows',(){
    final row=<String,dynamic>{'kind':'material','expense_date':'2026-12-01','invoice_reference':'T1','supplier':'Sample','remarks':'',
      'net_fils':10000,'vat_fils':500,'gross_fils':10500,'unallocated_net_fils':4000,'unallocated_vat_fils':200,'unallocated_recoverable_fils':0,
      'allocations':[{'project_name':'Project A'}]};
    final split=<String,dynamic>{'project_id':'a','project_name':'Project A','expense_date':'2026-12-01','invoice_reference':'T1','supplier':'Sample',
      'net_fils':6000,'vat_fils':300,'gross_fils':6300,'recoverable_vat_fils':0,'cost_fils':6300};
    final workbook=Excel.decodeBytes(liveExpenseWorkbook([row],[split]));
    expect(workbook.tables.keys,containsAll(['Admin expenses','Material expenses','Project allocations']));
    expect(workbook.tables['Material expenses']!.rows.length,3);
    expect(workbook.tables['Project allocations']!.rows.length,4);
    final project=Excel.decodeBytes(liveExpenseWorkbook([row],[split],projectId:'a'));
    expect(project.tables.keys,contains('Project allocations'));
    expect(project.tables.keys,isNot(contains('Material expenses')));
  });
}
