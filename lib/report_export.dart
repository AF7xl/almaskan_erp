import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'pdf_export_dialog.dart';

typedef ReportRow=Map<String,dynamic>;
int reportFils(Object? v)=>(v as num?)?.toInt()??0;
const currentMetrics=<String,String>{
  'contract_net_fils':'Approved contract net','contract_gross_fils':'Approved contract gross',
  'billed_net_fils':'Issued billing net after credits','billed_gross_fils':'Issued billing gross after credits',
  'received_fils':'Receipts after reversals','allocated_fils':'Allocated receipts',
  'outstanding_fils':'Invoice outstanding','credit_fils':'Unallocated customer credit',
  'unbilled_net_fils':'Remaining contract net','material_cost_fils':'Allocated material cost',
  'unallocated_material_cost_fils':'Unallocated material purchase cost',
};
const periodMetrics=<String,String>{
  'billed_net_fils':'Issued billing net after credits','billed_gross_fils':'Issued billing gross after credits',
  'received_fils':'Receipts after reversals','admin_cost_fils':'Recorded administrative cost',
  'material_purchase_cost_fils':'Recorded material purchase cost','expense_gross_fils':'Gross expense invoices',
  'recorded_result_fils':'Billed net less recorded costs (not net profit)',
};
const vatMetrics=<String,String>{
  'invoice_vat_fils':'VAT shown on normal invoices','tax_invoice_vat_fils':'VAT shown on tax invoices',
  'purchase_vat_fils':'VAT recorded on purchases','marked_recoverable_vat_fils':'VAT marked recoverable (review required)',
};
const projectMetrics=<String,String>{
  'contract_net_fils':'Contract net','variation_net_fils':'Approved variation net (included in contract)',
  'billed_net_fils':'Billed net after credits','billed_gross_fils':'Billed gross after credits','allocated_fils':'Allocated receipts',
  'outstanding_fils':'Invoice outstanding','unbilled_net_fils':'Unbilled net','material_cost_fils':'Recorded material cost',
  'billed_material_margin_fils':'Billed net less material cost',
};
const customerMetrics=<String,String>{
  'billed_gross_fils':'Billed gross after credits','received_fils':'Receipts after reversals','allocated_fils':'Allocated receipts',
  'invoice_outstanding_fils':'Invoice outstanding','credit_fils':'Unallocated credit','account_balance_fils':'Account balance',
};
const monthMetrics=<String,String>{
  'billed_net_fils':'Billed net after credits','received_fils':'Receipts after reversals','expense_cost_fils':'Recorded expense cost',
};
List<ReportRow> reportRows(ReportRow report,String key)=>(report[key] as List? ?? []).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
ReportRow reportSection(ReportRow report,String key)=>Map<String,dynamic>.from(report[key] as Map? ?? {});
/// Labels are resolved by immutable IDs, not by matching names.
List<ReportRow> unpaidInvoiceRows(ReportRow report,List<ReportRow> balances){
  final customers={for(final r in reportRows(report,'customers'))r['id']:r};
  final projects={for(final r in reportRows(report,'projects'))r['id']:r};
  final rows=<ReportRow>[];
  final seen=<Object>{};
  for(final b in balances){
    if(reportFils(b['outstanding_fils'])<=0||b['id']==null||!seen.add(b['id']!))continue;
    final c=customers[b['customer_id']],p=projects[b['project_id']];
    final date=DateTime.tryParse(b['issued_at']?.toString()??'')?.toUtc().add(const Duration(hours:4));
    rows.add({...b,
      'customer':c?['name']??p?['customer']??'Customer ${b['customer_id']}',
      'project':p?['name']??'Project ${b['project_id']}',
      'project_number':p?['project_number']??'',
      'invoice_date':date?.toIso8601String().split('T').first??'',
    });
  }
  rows.sort((a,b){
    for(final key in ['customer','customer_id','project_number','project_id','invoice_date','invoice_number']){
      final cmp=a[key].toString().compareTo(b[key].toString());if(cmp!=0)return cmp;
    }
    return 0;
  });
  return rows;
}
List<List<ReportRow>> groupByProject(List<ReportRow> rows){
  final groups=<String,List<ReportRow>>{};
  for(final r in rows){groups.putIfAbsent(r['project_id'].toString(),()=>[]).add(r);}
  return groups.values.toList();
}
List<int> financialWorkbook(ReportRow report,String companyName){
  final book=Excel.createExcel();
  final summary=book['Summary'];
  void line(String name,String value)=>summary.appendRow([TextCellValue(name),TextCellValue(value)]);
  line('Company',companyName);line('Period','${report['start']} to ${report['end']}');
  line('Snapshot time',report['generated_at'].toString());
  line('Basis','Current balances are lifetime; period flows use document dates. Not statutory accounts.');
  for(final section in [('Current balances',currentMetrics,'current'),('Period movements',periodMetrics,'period')]){
    summary.appendRow([TextCellValue(section.$1),TextCellValue('AED')]);
    final data=reportSection(report,section.$3);
    for(final e in section.$2.entries) {
      summary.appendRow([TextCellValue(e.value),DoubleCellValue(reportFils(data[e.key])/100)]);
    }
  }
  final vat=book['VAT review'];
  vat.appendRow([TextCellValue('Document-date VAT summary; not a VAT return. Tax point and eligibility require review.')]);
  final period=reportSection(report,'period');
  for(final e in vatMetrics.entries) {
    vat.appendRow([TextCellValue(e.value),DoubleCellValue(reportFils(period[e.key])/100)]);
  }
  void detail(String title,String key,Map<String,String> labels,List<String> identity,List<String> headers){
    final sheet=book[title];
    sheet.appendRow([...headers,...labels.values].map(TextCellValue.new).toList());
    for(final row in reportRows(report,key)) {
      sheet.appendRow([
      for(final k in identity)TextCellValue(row[k]?.toString()??''),
      for(final k in labels.keys)DoubleCellValue(reportFils(row[k])/100),
    ]);
    }
  }
  detail('Projects current','projects',projectMetrics,['project_number','name','customer','status'],['Project number','Project','Customer','Status']);
  detail('Customers current','customers',customerMetrics,['name'],['Customer']);
  detail('Monthly movements','months',monthMetrics,['month'],['Month']);
  if(report.containsKey('unpaid_invoices')){
    detail('Unpaid invoices','unpaid_invoices',{
      'effective_total_fils':'Invoice amount after credits (AED)','paid_fils':'Allocated payments (AED)','outstanding_fils':'Outstanding (AED)',
    },['customer','project_number','project','invoice_number','invoice_date','kind'],['Customer','Project number','Project','Invoice number','Invoice date','Type']);
  }
  book.setDefaultSheet('Summary');book.delete('Sheet1');
  final bytes=book.encode();if(bytes==null)throw StateError('Could not encode report');return bytes;
}
Future<void> saveFinancialWorkbook(BuildContext context,ReportRow report,String companyName) async{
  await showFileExport(context,'financial-report-${report['company_id']}-${report['start']}-${report['end']}',Uint8List.fromList(financialWorkbook(report,companyName)),extension:'xlsx',mimeType:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
}
