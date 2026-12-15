import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:excel/excel.dart';
import 'package:almaskan_erp/expense_export.dart';
/// Read the actual serialized cell style independently of Excel.decodeBytes.
/// excel 4.0.6's style decoder reads horizontal/vertical on the parent xf,
/// rather than the alignment element, so its round-trip getters are unreliable.
XmlElement exportedAlignment(List<int> bytes,String sheetName,String cellRef){
  final archive=ZipDecoder().decodeBytes(bytes);
  XmlDocument read(String path)=>XmlDocument.parse(utf8.decode(archive.findFile(path)!.content as List<int>));
  final workbook=read('xl/workbook.xml');
  final sheet=workbook.descendants.whereType<XmlElement>().firstWhere((x)=>x.name.local=='sheet'&&x.getAttribute('name')==sheetName);
  final relation=sheet.attributes.firstWhere((a)=>a.name.local=='id').value;
  final rels=read('xl/_rels/workbook.xml.rels');
  final target=rels.descendants.whereType<XmlElement>().firstWhere((x)=>x.name.local=='Relationship'&&x.getAttribute('Id')==relation).getAttribute('Target')!;
  final data=read(target.startsWith('/')?target.substring(1):'xl/$target');
  final cell=data.descendants.whereType<XmlElement>().firstWhere((x)=>x.name.local=='c'&&x.getAttribute('r')==cellRef);
  final styles=read('xl/styles.xml').descendants.whereType<XmlElement>().firstWhere((x)=>x.name.local=='cellXfs').children.whereType<XmlElement>().toList();
  final style=styles[int.parse(cell.getAttribute('s')??'0')];
  return style.children.whereType<XmlElement>().firstWhere((x)=>x.name.local=='alignment');
}

void main(){
  test('large expense XLSX retains all 1005 rows and integer-fils totals',(){
    final rows=<ExpenseRow>[
      for(var i=0;i<1005;i++){'kind':'admin','expense_date':'2026-12-15','description':'Synthetic row $i','location':'Test','net_fils':10001+i,'vat_fils':0,'gross_fils':10001+i},
    ];
    final sheet=Excel.decodeBytes(liveExpenseWorkbook(rows,[])).tables['Admin expenses']!;
    expect(sheet.rows.length,1007);
    expect(sheet.rows[1005][1]!.value,TextCellValue('Synthetic row 1004'));
    final cell=sheet.rows.last[5]!.value;
    final total=switch(cell){
      IntCellValue(:final value)=>value.toDouble(),
      DoubleCellValue(:final value)=>value,
      _=>throw StateError('Total must be numeric'),
    };
    expect(total,closeTo(rows.fold<int>(0,(sum,r)=>sum+expenseFils(r['gross_fils']))/100,.000001));
  },timeout:const Timeout(Duration(minutes:2)));

  test('admin export wraps long text, aligns figures, and preserves totals',(){
    final row=<String,dynamic>{'kind':'admin','expense_date':'2026-12-01','description':'A very long expense description that should wrap across multiple lines rather than overflow into the adjacent column','location':'Office','net_fils':125050,'vat_fils':6253,'gross_fils':131303};
    final bytes=liveExpenseWorkbook([row],[]);
    final sheet=Excel.decodeBytes(bytes).tables['Admin expenses']!;
    expect(sheet.rows.length,3);
    expect(sheet.getColumnWidth(1),greaterThan(30));
    expect(sheet.getRowHeight(1),greaterThan(30));
    expect(sheet.rows[1][1]!.cellStyle!.wrap,TextWrapping.WrapText);
    expect(exportedAlignment(bytes,'Admin expenses','A2').getAttribute('horizontal'),'center');
    expect(exportedAlignment(bytes,'Admin expenses','D2').getAttribute('horizontal'),'right');
    expect(exportedAlignment(bytes,'Admin expenses','D2').getAttribute('vertical'),'center');
    expect(sheet.rows.last[5]!.value,DoubleCellValue(1313.03));
  });
  test('separate registers preserve one supplier invoice and reconcile split rows',(){
    final row=<String,dynamic>{'kind':'material','expense_date':'2026-12-01','invoice_reference':'T1','supplier':'Sample','remarks':'',
      'net_fils':10000,'vat_fils':500,'gross_fils':10500,'unallocated_net_fils':4000,'unallocated_vat_fils':200,'unallocated_recoverable_fils':0,
      'allocations':[{'project_name':'Project A'}]};
    final split=<String,dynamic>{'project_id':'a','project_name':'Project A','expense_date':'2026-12-01','invoice_reference':'T1','supplier':'Sample',
      'net_fils':6000,'vat_fils':300,'gross_fils':6300,'recoverable_vat_fils':0,'cost_fils':6300};
    final bytes=liveExpenseWorkbook([row],[split]);
    final workbook=Excel.decodeBytes(bytes);
    expect(workbook.tables.keys,containsAll(['Admin expenses','Material expenses','Project allocations']));
    expect(workbook.tables['Material expenses']!.rows.length,3);
    expect(workbook.tables['Project allocations']!.rows.length,4);
    final material=workbook.tables['Material expenses']!;
    expect(material.getColumnWidth(3),greaterThan(30));
    expect(material.getRowHeight(0),greaterThan(25));
    expect(material.rows[0][0]!.cellStyle!.isBold,true);
    expect(exportedAlignment(bytes,'Material expenses','E2').getAttribute('horizontal'),'right');
    expect(material.rows[1][4]!.cellStyle!.numberFormat.formatCode,NumFormat.standard_4.formatCode);
    expect(material.rows.last[0]!.cellStyle!.isBold,true);
    final totalCell=material.rows.last[6]!.value;
    // XLSX stores whole numeric values without a decimal; either numeric
    // representation is correct. The separate format assertion requires 0.00.
    final totalValue=switch(totalCell){
      IntCellValue(:final value)=>value.toDouble(),
      DoubleCellValue(:final value)=>value,
      _=>throw StateError('Total must remain numeric'),
    };
    expect(totalValue,105.0);
    final project=Excel.decodeBytes(liveExpenseWorkbook([row],[split],projectId:'a'));
    expect(project.tables.keys,contains('Project allocations'));
    expect(project.tables.keys,isNot(contains('Material expenses')));
  });
}
