import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/document_section_headers.dart';
import 'package:almaskan_erp/commercial_document_format.dart';

void main(){
  test('inserting billable rows preserves heading boundaries',(){
    final h=DocumentSectionHeaders([{'before':0,'text':'Ground Floor'},{'before':1,'text':'First Floor'}]);
    h.insertItem(1);
    expect(h.payload,[{'before':0,'text':'Ground Floor'},{'before':2,'text':'First Floor'}]);
    h.insertItem(2,after:h.headings.last);
    expect(h.payload.last['before'],2);
    h.removeItem(0);
    expect(h.payload.last['before'],1);
    h.add(1,'Bedroom',after:h.headings.last);
    expect(h.payload.last['text'],'Bedroom');
  });
  test('section headings appear in order without becoming financial items',(){
    final row={'kind':'quotation','section_headers':[{'before':0,'text':'Ground Floor'},{'before':1,'text':'First Floor'}],
      'lines':[for(var i=1;i<=2;i++){'line_no':i,'description':'Ceiling works','quantity':2,'unit':'SQM','rate':100,'gross_fils':20000}],
      'subtotal_fils':40000,'net_fils':40000,'vat_fils':2000,'total_fils':42000};
    final doc=CommercialDocument(row,invoice:false);
    expect(doc.entries.length,2);
    expect(doc.displayEntries.map((r)=>r.first),['','1','','2']);
    expect(doc.displayEntries.first,['','Ground Floor','','','','']);
    expect(doc.totals.last.$2,'420.00');
  });
}
