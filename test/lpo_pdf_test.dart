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
