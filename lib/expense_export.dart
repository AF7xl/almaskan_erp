import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:file_saver/file_saver.dart';

typedef ExpenseRow=Map<String,dynamic>;
int expenseFils(Object? value)=>(value as num?)?.toInt()??0;
const adminHeaders=['DATE','EXPENSE','WHERE','INV AMT','VAT','TOT AMOUNT'];
const materialHeaders=['DATE','INV NO','SUPPLIER','PROJECT / REMARKS','INV AMT','VAT','TOT AMOUNT'];
const splitHeaders=['DATE','INV NO','SUPPLIER','PROJECT','INV AMT','VAT','TOT AMOUNT','VAT MARKED RECOVERABLE','RECORDED COST'];

String materialRemarks(ExpenseRow row){
  final names=[for(final a in row['allocations'] as List? ?? [])a['project_name'].toString()];
  if(expenseFils(row['unallocated_net_fils'])>0)names.add('Unallocated');
  final remarks=row['remarks']?.toString().trim()??'';
  if(remarks.isNotEmpty)names.add(remarks);
  return names.join(' / ');
}
List<CellValue> _moneyCells(ExpenseRow r)=>[
  for(final key in ['net_fils','vat_fils','gross_fils'])DoubleCellValue(expenseFils(r[key])/100),
];
void _header(Sheet sheet,List<String> names)=>sheet.appendRow(names.map(TextCellValue.new).toList());
void _totals(Sheet sheet,List<ExpenseRow> rows,int prefix){
  sheet.appendRow([
    TextCellValue('TOTAL'),for(var i=1;i<prefix;i++)TextCellValue(''),
    for(final k in ['net_fils','vat_fils','gross_fils'])DoubleCellValue(rows.fold<int>(0,(s,r)=>s+expenseFils(r[k]))/100),
  ]);
}
List<int> liveExpenseWorkbook(List<ExpenseRow> expenses,List<ExpenseRow> splits,{String? projectId}){
  final book=Excel.createExcel();
  if(projectId==null){
    final admin=book['Admin expenses'],material=book['Material expenses'];
    _header(admin,adminHeaders);_header(material,materialHeaders);
    final a=expenses.where((r)=>r['kind']=='admin').toList();
    final m=expenses.where((r)=>r['kind']=='material').toList();
    for(final r in a) {
      admin.appendRow([TextCellValue(r['expense_date'].toString()),TextCellValue(r['description'].toString()),TextCellValue(r['location'].toString()),..._moneyCells(r)]);
    }
    for(final r in m) {
      material.appendRow([TextCellValue(r['expense_date'].toString()),TextCellValue(r['invoice_reference'].toString()),TextCellValue(r['supplier'].toString()),TextCellValue(materialRemarks(r)),..._moneyCells(r)]);
    }
    _totals(admin,a,3);_totals(material,m,4);
  }
  final allocation=book['Project allocations'];
  _header(allocation,splitHeaders);
  final detail=<ExpenseRow>[...splits.where((r)=>projectId==null||r['project_id']==projectId)];
  if(projectId==null){
    for(final r in expenses.where((r)=>r['kind']=='material'&&expenseFils(r['unallocated_net_fils'])>0)){
      final net=expenseFils(r['unallocated_net_fils']),vat=expenseFils(r['unallocated_vat_fils']),rec=expenseFils(r['unallocated_recoverable_fils']);
      detail.add({...r,'project_name':'Unallocated','net_fils':net,'vat_fils':vat,'gross_fils':net+vat,'recoverable_vat_fils':rec,'cost_fils':net+vat-rec});
    }
  }
  for(final r in detail) {
    allocation.appendRow([
    for(final key in ['expense_date','invoice_reference','supplier','project_name'])TextCellValue(r[key].toString()),
    ..._moneyCells(r),DoubleCellValue(expenseFils(r['recoverable_vat_fils'])/100),DoubleCellValue(expenseFils(r['cost_fils'])/100),
  ]);
  }
  allocation.appendRow([TextCellValue('TOTAL'),TextCellValue(''),TextCellValue(''),TextCellValue(''),
    for(final k in ['net_fils','vat_fils','gross_fils','recoverable_vat_fils','cost_fils'])DoubleCellValue(detail.fold<int>(0,(s,r)=>s+expenseFils(r[k]))/100)]);
  book.setDefaultSheet(projectId==null?'Admin expenses':'Project allocations');
  book.delete('Sheet1');
  final bytes=book.encode();
  if(bytes==null)throw StateError('Excel encoding failed');
  return bytes;
}
Future<void> saveLiveExpenses(List<ExpenseRow> expenses,List<ExpenseRow> splits,int companyId,String start,String end,{String? projectId}) async{
  final bytes=liveExpenseWorkbook(expenses,splits,projectId:projectId);
  await FileSaver.instance.saveFile(name:'expenses-$companyId-${projectId==null?'company':'project'}-$start-to-$end',
    bytes:Uint8List.fromList(bytes),fileExtension:'xlsx',mimeType:MimeType.custom,
    customMimeType:'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
}
