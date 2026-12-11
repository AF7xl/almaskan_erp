import 'package:flutter_test/flutter_test.dart';
import 'package:excel/excel.dart';
import 'package:almaskan_erp/expense_export.dart';
void main(){
  test('admin export wraps long text, aligns figures, and preserves totals',(){
    final row=<String,dynamic>{'kind':'admin','expense_date':'2026-12-01','description':'A very long expense description that should wrap across multiple lines rather than overflow into the adjacent column','location':'Office','net_fils':125050,'vat_fils':6253,'gross_fils':131303};
    final sheet=Excel.decodeBytes(liveExpenseWorkbook([row],[])).tables['Admin expenses']!;
    expect(sheet.rows.length,3);
    expect(sheet.getColumnWidth(1),greaterThan(30));
    expect(sheet.getRowHeight(1),greaterThan(30));
    expect(sheet.rows[1][1]!.cellStyle!.wrap,TextWrapping.WrapText);
    expect(sheet.rows[1][0]!.cellStyle!.horizontalAlignment,HorizontalAlign.Center);
    expect(sheet.rows[1][3]!.cellStyle!.horizontalAlignment,HorizontalAlign.Right);
    expect(sheet.rows.last[5]!.value,DoubleCellValue(1313.03));
  });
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
    final material=workbook.tables['Material expenses']!;
    expect(material.getColumnWidth(3),greaterThan(30));
    expect(material.getRowHeight(0),greaterThan(25));
    expect(material.rows[0][0]!.cellStyle!.isBold,true);
    expect(material.rows[1][4]!.cellStyle!.horizontalAlignment,HorizontalAlign.Right);
    expect(material.rows[1][4]!.cellStyle!.numberFormat.formatCode,NumFormat.standard_4.formatCode);
    expect(material.rows.last[0]!.cellStyle!.isBold,true);
    expect(material.rows.last[6]!.value,DoubleCellValue(105));
    final project=Excel.decodeBytes(liveExpenseWorkbook([row],[split],projectId:'a'));
    expect(project.tables.keys,contains('Project allocations'));
    expect(project.tables.keys,isNot(contains('Material expenses')));
  });
}
