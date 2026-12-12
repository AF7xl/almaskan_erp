import 'dart:convert';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/document_archive.dart';
import 'package:almaskan_erp/quotation_pdf.dart';
import 'package:almaskan_erp/invoice_pdf.dart';
import 'package:almaskan_erp/payment_pdf.dart';
import 'package:almaskan_erp/commercial_document_format.dart';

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
  test('tax invoice renders real PDF bytes with aggregate VAT',() async{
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
  test('spacious branded receipt with payment reference fits one A4 page',() async{
    final image=base64Decode('iVBORw0KGgoAAAANSUhEUgAAABQAAAAPCAIAAABr+ngCAAAAGklEQVR4nGOcJmfEQC5gIlvnqOZRzaOasQMAbgcBBJkaGDAAAAAASUVORK5CYII=');
    final assets=DocumentAssets(logo:pw.MemoryImage(image),stamp:pw.MemoryImage(image),signature:pw.MemoryImage(image));
    final bytes=await buildReceiptVoucher({...snapshot,'receipt_number':'RV-26-01',
      'received_date':'2026-12-09','amount_fils':1250000,'method':'bank_transfer',
      'reference':'BANK-12345678','notes':'Payment received against the two listed invoices.',
      'company_snapshot':{...company,'legal_name':'Synthetic Technical Services L.L.C.','address':'Industrial area, Sharjah, United Arab Emirates'},
      'customer_snapshot':{...customer,'name':'Synthetic General Contracting LLC','address':'Business district, Dubai, United Arab Emirates','trn':'123456789012345'}},
      [{'invoice_number':'INV-26-01','amount_fils':750000},{'invoice_number':'INV-26-02','amount_fils':450000}],assets:assets);
    expect(isPdfBytes(bytes),isTrue);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length,1);
  });
  test('receipt with no allocation and long allocation register render safely',() async{
    final row=<String,dynamic>{...snapshot,'receipt_number':'RV-26-02','received_date':'2026-12-09','amount_fils':800000,'method':'cash'};
    expect(isPdfBytes(await buildReceiptVoucher(row,[])),isTrue);
    final long=await buildReceiptVoucher(row,[for(var i=1;i<=80;i++){'invoice_number':'INV-26-$i','amount_fils':10000}]);
    expect(isPdfBytes(long),isTrue);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(long)).length,greaterThan(1));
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

  test('reference layout keeps column count and saved amounts for all types',() async{
    for(final kind in ['quotation','variation','invoice','tax_invoice']){
      final invoice=kind=='invoice'||kind=='tax_invoice';
      final row=<String,dynamic>{...snapshot,'kind':kind,'quote_number':'QT-26-01','invoice_number':'INV-26-01',
        'subtotal_fils':20000,'net_fils':invoice?10000:20000,'vat_fils':invoice?500:1000,
        'total_fils':invoice?10500:21000,'discount_fils':0,'notes':'Synthetic note','terms':'Synthetic terms'};
      final doc=CommercialDocument(row,invoice:invoice);
      expect(doc.headers.length,kind=='tax_invoice'?4:6);
      expect(doc.entries.every((r)=>r.length==doc.headers.length),isTrue);
      expect(doc.totals.last.$2,invoice?'105.00':'210.00');
      final bytes=invoice?await buildInvoicePdf(row):await buildQuotationPdf(row);
      expect(isPdfBytes(bytes),isTrue);
    }
  });
  test('percentage tax invoice matches reference single row without changing totals',() async{
    final row=<String,dynamic>{...snapshot,'kind':'tax_invoice','invoice_number':'INV-26-02','billing_mode':'tax_percent',
      'taxable_base_fils':6001900,'installment_percent':30,'net_fils':1800570,'vat_fils':90029,'total_fils':1890599};
    final doc=CommercialDocument(row,invoice:true);
    expect(doc.entries.single.length,4);
    expect(doc.entries.single.last,'18,005.70');
    expect(doc.totals.last.$2,'18,905.99');
    expect(isPdfBytes(await buildInvoicePdf(row)),isTrue);
  });
  test('long quotation table can paginate',() async{
    final row=<String,dynamic>{...snapshot,'kind':'quotation','quote_number':'QT-26-02','subtotal_fils':1200000,
      'discount_fils':0,'net_fils':1200000,'vat_fils':60000,'total_fils':1260000,
      'lines':[for(var i=1;i<=60;i++)<String,dynamic>{...line,'line_no':i,'description':'Ceiling and partition work with detailed preparation and installation specifications for item $i.'}],
      'notes':'Synthetic note','terms':'Synthetic terms'};
    expect(isPdfBytes(await buildQuotationPdf(row)),isTrue);
  });

  test('commercial dates use day abbreviated month and year without changing register dates',(){
    expect(commercialDate('2026-12-11'),'11 Dec 2026');
    expect(commercialDate('2026-12-10T21:00:00Z'),'11 Dec 2026');
    expect(commercialDate(null),'');
    expect(docDate('2026-12-11'),'11/12/2026');
  });
  test('old quotation contact details are filled without changing snapshot or saved amounts',(){
    final saved=<String,dynamic>{'company_snapshot':{'legal_name':'Synthetic Company','address':'','trn':'original TRN'},'total_fils':10500};
    final current=<String,dynamic>{'legal_name':'Synthetic Company','address':'Current address','trn':'new TRN','phone':'0500000000','email':'test@example.invalid'};
    final result=supplementQuotationProfile(saved,current);
    expect(result['company_snapshot']['address'],'Current address');
    expect(result['company_snapshot']['trn'],'original TRN');
    expect(result['company_snapshot']['phone'],'0500000000');
    expect(saved['company_snapshot']['address'],'');
    expect(result['total_fils'],10500);
    expect(result['preview_profile_supplemented'],isTrue);
    expect(supplementQuotationProfile(saved,{...current,'legal_name':'Different company'})['preview_profile_supplemented'],isNull);
  });

  test('invoice and tax invoice metadata use the same right-side width as quotation',(){
    for(final kind in ['quotation','variation','invoice','tax_invoice']){
      final doc=CommercialDocument({...snapshot,'kind':kind},invoice:kind=='invoice'||kind=='tax_invoice');
      expect(doc.metadataWidth,191);
    }
  });
  test('rendered tax invoice retains saved legal address and TRN',(){
    final saved=<String,dynamic>{'kind':'tax_invoice','company_snapshot':{'legal_name':'Synthetic Company','address':'','trn':'original TRN'}};
    final result=supplementQuotationProfile(saved,{'legal_name':'Synthetic Company','address':'Current address','trn':'new TRN','phone':'0500000000'});
    expect(result['company_snapshot']['address'],'');
    expect(result['company_snapshot']['trn'],'original TRN');
    expect(result['company_snapshot']['phone'],'0500000000');
  });

  test('supply date only appears on a tax invoice when different from issue date',(){
    final row=<String,dynamic>{...snapshot,'supply_date':'2026-12-08','kind':'invoice'};
    expect(CommercialDocument(row,invoice:true).meta.any((r)=>r.$1=='Supply date'),isFalse);
    expect(CommercialDocument({...row,'kind':'tax_invoice','supply_date':'2026-12-09'},invoice:true).meta.any((r)=>r.$1=='Supply date'),isFalse);
    expect(CommercialDocument({...row,'kind':'tax_invoice'},invoice:true).meta,contains(('Supply date','08 Dec 2026')));
  });
  test('invoice bank table uses saved account details and explicitly marks missing fields',(){
    final doc=CommercialDocument({...snapshot,'kind':'invoice'},invoice:true);
    expect(doc.bankDetails,contains(('Bank','Test Bank')));
    expect(doc.bankDetails,contains(('Account Name','Test account')));
    expect(doc.bankDetails,contains(('IBAN','Not configured')));
  });

  test('standard percentage tax invoice fits one A4 page with bank details and branding',() async{
    // Synthetic image used in all branding slots to exercise maximum layout height.
    final image=base64Decode('iVBORw0KGgoAAAANSUhEUgAAABQAAAAPCAIAAABr+ngCAAAAGklEQVR4nGOcJmfEQC5gIlvnqOZRzaOasQMAbgcBBJkaGDAAAAAASUVORK5CYII=');
    final row=<String,dynamic>{...snapshot,'kind':'tax_invoice','invoice_number':'INV-26-03','quote_number':'QT-26-01','billing_mode':'tax_percent',
      'supply_date':'2026-12-08','taxable_base_fils':6001900,'installment_percent':30,'net_fils':1800570,'vat_fils':90029,'total_fils':1890599,
      'company_snapshot':{...company,'legal_name':'Synthetic Technical Services L.L.C.','address':'Industrial area, Sharjah, United Arab Emirates','bank_account_number':'000000000000','iban':'AE000000000000000000000','bank_branch':'Sharjah'},
      'customer_snapshot':{...customer,'name':'Synthetic General Contracting LLC','address':'Business district, Dubai, United Arab Emirates','trn':'123456789012345'},
      'project_snapshot':{...project,'name':'Supply and installation of gypsum ceiling and partition works at the villa project'},
      'subject':'30% advance payment against approved quotation for supply and installation of gypsum ceiling and partition works.',
      'notes':'Payment as per agreed conditions.','terms':'Payment by bank transfer.'};
    final assets=DocumentAssets(logo:pw.MemoryImage(image),stamp:pw.MemoryImage(image),signature:pw.MemoryImage(image));
    final bytes=await buildInvoicePdf(row,assets:assets);
    expect(isPdfBytes(bytes),isTrue);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length,1);
    final doc=CommercialDocument(row,invoice:true);
    expect(doc.logoWidth,110);
    expect(CommercialDocument({...row,'kind':'invoice'},invoice:true).logoWidth,commercialLogoWidth);
  });

  test('tax description shows percentage and original subtotal on separate lines',(){
    final row=<String,dynamic>{...snapshot,'kind':'tax_invoice','billing_mode':'tax_percent',
      'subject':'Advance Amount','installment_percent':'30.00','taxable_base_fils':1000000,'net_fils':300000,'vat_fils':15000,'total_fils':315000};
    final doc=CommercialDocument(row,invoice:true);
    expect(doc.entries.single[1],'30% Advance Amount\nSubtotal Taxable amount: AED 10,000.00');
    expect(doc.entries.single.last,'3,000.00');
    final progress=CommercialDocument({...row,'subject':'50% Work in Progress Amount','installment_percent':50},invoice:true);
    expect(progress.entries.single[1],'50% Work in Progress Amount\nSubtotal Taxable amount: AED 10,000.00');
    final finalClaim=CommercialDocument({...row,'subject':'Final Amount','installment_percent':'20.50'},invoice:true);
    expect(finalClaim.entries.single[1],startsWith('20.5% Final Amount\n'));
  });

}
