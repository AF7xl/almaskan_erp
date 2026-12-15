import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/lpo_pdf.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  Map<String,dynamic> order()=> {
    'direction':'issued','status':'recorded','reference':'LPO-2026-0001',
    'revision':1,'order_date':'2026-12-15','counterparty':'Synthetic supplier',
    'description':'Synthetic test order',
    'issuer_snapshot':{'legal_name':'Synthetic company','address':'Test address','trn':''},
    'items':[{'description':'Gypsum board','quantity':5,'unit':'NOS','rate':20,'amount_fils':10000}],
    'net_fils':10000,'vat_fils':500,
  };
  test('issued VAT automatically follows quotation rounding',(){
    expect(supplierLpoVat(10000),500);
    expect(supplierLpoVat(45780500),2289025);
    expect(supplierLpoVat(9),0);
    expect(supplierLpoVat(10),1);
    expect(supplierLpoVat(null),isNull);
    expect(supplierLpoVat(-1),isNull);
  });
  test('commercial layout uses LPO identity and retains historical amounts',(){
    final doc=SupplierLpoDocument({...order(),'project_name':'Test project'});
    expect(doc.title,'Local Purchase Order');
    expect(doc.row['notes'],'');
    expect(doc.numberLabel,'# LPO-2026-0001');
    expect(doc.date,'15 Dec 2026');
    expect(doc.meta, [('LPO Date','15 Dec 2026'),('Revision','1'),('Project','Test project')]);
    expect(doc.headers,['#','Description','Qty','Unit','Rate','Amount']);
    expect(doc.entries.single,['1','Gypsum board','5','NOS','20.00','100.00']);
    expect(doc.totals,[('SUBTOTAL','100.00'),('VAT (5%)','5.00'),('TOTAL AMOUNT (AED)','105.00')]);
    final old=SupplierLpoDocument({...order(),'vat_fils':0});
    expect(old.totals,[('SUBTOTAL','100.00'),('VAT','0.00'),('TOTAL AMOUNT (AED)','100.00')]);
  });
  test('builds PDF from saved supplier order snapshot',() async{
    final bytes=await buildSupplierLpoPdf(order());
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length,greaterThan(1000));
  });
  test('rejects cancelled, received and unreconciled orders',() async{
    await expectLater(buildSupplierLpoPdf({...order(),'status':'cancelled'}),throwsStateError);
    await expectLater(buildSupplierLpoPdf({...order(),'direction':'received'}),throwsStateError);
    await expectLater(buildSupplierLpoPdf({...order(),'net_fils':10001}),throwsStateError);
  });
}
