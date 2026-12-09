import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/document_archive.dart';
import 'package:almaskan_erp/quotation_pdf.dart';
import 'package:almaskan_erp/invoice_pdf.dart';
import 'package:almaskan_erp/payment_pdf.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  final company=<String,dynamic>{
    'id':1,'legal_name':'Synthetic ERP Test Company','address':'Test address','trn':'123456789012345',
    'phone':'0500000000','email':'test@example.invalid','bank_name':'Test Bank','bank_account_name':'Test account',
  };
  final customer=<String,dynamic>{'name':'Synthetic customer','address':'Test address'};
  final project=<String,dynamic>{'name':'Synthetic ceiling project','lpo_number':'TEST-LPO'};
  final line=<String,dynamic>{
    'line_no':1,'description':'Ceiling works','quantity':2,'unit':'SQM','rate':100,
    'gross_fils':20000,'net_fils':20000,'charge_fils':10000,'line_vat_fils':500,
    'work_percent':50,'billing_mode':'apply',
  };
  final snapshot=<String,dynamic>{
    'company_snapshot':company,'customer_snapshot':customer,'project_snapshot':project,
    'issued_at':'2026-12-09T08:00:00Z','subject':'Synthetic ceiling works',
    'lines':[line],
  };
  test('quotation renders real PDF bytes',() async{
    final bytes=await buildQuotationPdf({...snapshot,'kind':'quotation','quote_number':'QT-26-01',
      'subtotal_fils':20000,'discount_fils':0,'net_fils':20000,'vat_fils':1000,'total_fils':21000});
    expect(isPdfBytes(bytes),isTrue);
    expect(bytes.length,greaterThan(1000));
  });
  test('tax invoice renders real PDF bytes including per-line VAT',() async{
    final bytes=await buildInvoicePdf({...snapshot,'kind':'tax_invoice','invoice_number':'INV-26-01',
      'quote_number':'QT-26-01','supply_date':'2026-12-09','billing_mode':'items',
      'net_fils':10000,'vat_fils':500,'total_fils':10500});
    expect(isPdfBytes(bytes),isTrue);
    expect(bytes.length,greaterThan(1000));
  });
  test('receipt renders real PDF bytes',() async{
    final bytes=await buildReceiptVoucher({...snapshot,'receipt_number':'RV-26-01',
      'received_date':'2026-12-09','amount_fils':10500,'method':'cash'},
      [{'invoice_number':'INV-26-01','amount_fils':10000}]);
    expect(isPdfBytes(bytes),isTrue);
    expect(bytes.length,greaterThan(1000));
  });
  test('full tax credit note renders real PDF bytes',() async{
    final bytes=await buildInvoiceCreditPdf({
      'credit_number':'INV-26-01-CN1','credit_date':'2026-12-09','reason':'Synthetic full cancellation',
      'net_fils':10000,'vat_fils':500,'total_fils':10500,
      'invoice_snapshot':{...snapshot,'kind':'tax_invoice','invoice_number':'INV-26-01','quote_number':'QT-26-01','supply_date':'2026-12-09'},
    });
    expect(isPdfBytes(bytes),isTrue);
    expect(bytes.length,greaterThan(1000));
  });
  test('receipt correction renders signed allocation adjustment',() async{
    final bytes=await buildReceiptCorrectionPdf(
      {...snapshot,'receipt_number':'RV-26-01','amount_fils':10500},
      {'correction_number':'RV-26-01-C1','correction_date':'2026-12-09','kind':'unallocate','delta_fils':0,'reason':'Synthetic correction',
        'lines':[{'invoice_number':'INV-26-01','amount_fils':-10000}]},
    );
    expect(isPdfBytes(bytes),isTrue);
  });

}
