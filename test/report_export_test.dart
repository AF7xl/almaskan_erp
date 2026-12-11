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
  test('unpaid balances group by IDs, include partial payments and export numerical amounts',(){
    final report=<String,dynamic>{'customers':[{'id':'c1','name':'Same name'},{'id':'c2','name':'Same name'}],
      'projects':[{'id':'p1','project_number':'PRJ-01','name':'Villa'},{'id':'p2','project_number':'PRJ-02','name':'Villa'}]};
    final partial=<String,dynamic>{'id':'i1','customer_id':'c1','project_id':'p1','invoice_number':'INV-01','kind':'tax_invoice','issued_at':'2026-12-01T21:00:00Z','effective_total_fils':100000,'paid_fils':40000,'outstanding_fils':60000};
    final rows=unpaidInvoiceRows(report,[partial,partial,{...partial,'id':'i2','project_id':'p2','customer_id':'c2','invoice_number':'INV-02','paid_fils':0,'outstanding_fils':100000},{...partial,'id':'paid','outstanding_fils':0}]);
    expect(rows.length,2);
    expect(rows.first['project_number'],'PRJ-01');
    expect(rows.first['invoice_date'],'2026-12-02');
    expect(groupByProject(rows).length,2);
    expect(rows.fold<int>(0,(sum,r)=>sum+reportFils(r['outstanding_fils'])),160000);
    final book=Excel.decodeBytes(financialWorkbook({...report,'unpaid_invoices':rows},'Synthetic'));
    expect(book.tables['Unpaid invoices']!.rows.length,3);
  });

}
