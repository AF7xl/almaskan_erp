import 'dart:io';
import 'dart:convert';
import 'package:pdf/widgets.dart' as pw;
import 'package:almaskan_erp/document_archive.dart';
import 'package:almaskan_erp/payment_pdf.dart';
import 'dart:typed_data';
import 'package:almaskan_erp/document_design_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/commercial_document_format.dart';
import 'package:almaskan_erp/document_design.dart';
import 'package:almaskan_erp/quotation_pdf.dart';
import 'package:almaskan_erp/invoice_pdf.dart';
import 'package:almaskan_erp/lpo_pdf.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  Map<String,dynamic> quote()=> {
    'kind':'quotation','quote_number':'QTN-26-001','created_at':'2026-12-15',
    'company_snapshot':{'legal_name':'Synthetic Company LLC','address':'Dubai, UAE','trn':'100000000000001'},
    'customer_snapshot':{'name':'Synthetic Customer LLC','address':'Dubai, UAE','trn':'100000000000002'},
    'project_snapshot':{'name':'Synthetic Project'},
    'subject':'Interior fit-out works',
    'lines':[for(var i=1;i<=50;i++){'line_no':i,'description':'ITEM-${i.toString().padLeft(3,'0')} Gypsum ceiling installation with finishing, framing and accessories.','quantity':1,'unit':'SQM','rate':100,'gross_fils':10000,'charge_fils':10000}],
    'section_headers':[{'before':0,'text':'Ground floor'},{'before':25,'text':'First floor'}],
    'subtotal_fils':500000,'net_fils':500000,'vat_fils':25000,'total_fils':525000,
    'notes':'Synthetic note','terms':'Payment within 30 days',
  };
  test('letterhead header is bounded before decoding',(){
    Uint8List pngHeader(int w,int h){
      final bytes=Uint8List(33);
      bytes.setRange(0,8,[137,80,78,71,13,10,26,10]);
      final d=ByteData.sublistView(bytes);
      d.setUint32(8,13);bytes.setRange(12,16,'IHDR'.codeUnits);
      d.setUint32(16,w);d.setUint32(20,h);return bytes;
    }
    expect(validLetterheadPreview(pngHeader(1200,200)),isTrue);
    expect(validLetterheadPreview(pngHeader(1200,1200)),isFalse);
    expect(validLetterheadPreview(pngHeader(30000,10000)),isFalse);
    expect(validLetterheadPreview(Uint8List(0)),isFalse);
  });
  test('issued letterhead reference round-trips and is scoped to its own company',(){
    const path='1/letterhead/12345678-1234-1234-1234-123456789abc.png';
    final design=DocumentDesign.fromSnapshot({'version':1,'preset':'modern','accent':0x214F79,'letterhead_path':path});
    expect(design.letterheadPath,path);
    expect(design.toSnapshot()['letterhead_path'],path);
    expect(design.withAccent(0x333333).letterheadPath,path);
    expect(validLetterheadPath(path,1),isTrue);
    expect(validLetterheadPath(path,2),isFalse);
    expect(validLetterheadPath('1/letterhead/../logo.png',1),isFalse);
    expect(DocumentDesign.fromSnapshot(null).letterheadPath,isNull);
  });
  test('all named colours are readable and independent of layout',(){
    expect(DocumentDesign.palette.length,20);
    for(final value in DocumentDesign.palette.values){
      expect(DocumentDesign.validAccent(value),isTrue);
      for(final p in DocumentDesign.presets){
        final changed=p.withAccent(value);
        expect(changed.preset,p.preset);
        expect(changed.logoAlignment,p.logoAlignment);
        expect(changed.tableStyle,p.tableStyle);
        expect(DocumentDesign.fromSnapshot(changed.toSnapshot()).accentHex,value);
      }
    }
  });
  test('saved quotation uses current preference without changing its original layout',(){
    const originalPath='1/letterhead/12345678-1234-1234-1234-123456789abc.png';
    final original=DocumentDesign.fromSnapshot({'version':1,'preset':'classic','accent':0xC52527,'letterhead_path':originalPath});
    final selected=QuotationLayouts(original:original,preference:DocumentDesign.corporate);
    expect(selected.changed,isTrue);
    expect(selected.currentLayout.preset,DocumentPreset.corporate);
    expect(selected.currentLayout.letterheadPath,isNull);
    expect(selected.originalLayout.letterheadPath,originalPath);
    expect(selected.originalLayout.preset,DocumentPreset.classic);
    expect(QuotationLayouts(original:original,preference:null).changed,isFalse);
    expect(QuotationLayouts(original:null,preference:null).currentLayout,same(DocumentDesign.classic));
    expect(QuotationLayouts(original:null,preference:DocumentDesign.modern).changed,isTrue);
    expect(QuotationLayouts(original:DocumentDesign.modern,preference:DocumentDesign.modern.withAccent(0x333333)).changed,isTrue);
    expect(QuotationLayouts(original:original,preference:DocumentDesign.classic).changed,isTrue);
    final row=quote();
    final before=CommercialDocument(row,invoice:false,design:selected.originalLayout);
    final after=CommercialDocument(row,invoice:false,design:selected.currentLayout);
    expect(after.number,before.number);
    expect(after.totals,before.totals);
    expect(after.companyDetails,before.companyDetails);
    expect(after.displayEntries,before.displayEntries);
  });
  test('current quotation branding fills missing issuer and logo without altering saved data',(){
    final row={...quote(),'company_id':1,'company_snapshot':{'id':1,'document_assets':{'signature':'1/signature/original.png'}}};
    final current={'id':1,'legal_name':'Synthetic Company LLC','address':'Dubai, UAE','trn':'100000000000001','phone':'0500000000','email':'test@example.com'};
    final assets={'logo':'1/logo/current.png','signature':'1/signature/new.png','stamp':'1/stamp/new.png'};
    final result=quotationPresentationProfile(row,current,assets);
    final doc=CommercialDocument(result,invoice:false);
    expect(result['preview_branding_updated'],isTrue);
    expect(doc.company['legal_name'],current['legal_name']);
    expect(doc.companyDetails,containsAll(['Dubai, UAE','TRN: 100000000000001','0500000000','test@example.com']));
    expect(doc.company['document_assets'],{'logo':'1/logo/current.png','signature':'1/signature/original.png'});
    expect(row['company_snapshot'],{'id':1,'document_assets':{'signature':'1/signature/original.png'}});
    final original=CommercialDocument(row,invoice:false);
    expect(doc.number,original.number);
    expect(doc.totals,original.totals);
    expect(doc.displayEntries,original.displayEntries);
    expect(doc.customerDetails,original.customerDetails);
    expect(()=>quotationPresentationProfile(row,{...current,'id':2},assets),throwsStateError);
    expect(()=>quotationPresentationProfile(row,current,{'logo':'2/logo/current.png'}),throwsStateError);
    final historical={...row,'company_snapshot':{'legal_name':'Other issuer','trn':'100000000000002'}};
    final rebranded=quotationPresentationProfile(historical,current,assets);
    expect((rebranded['company_snapshot'] as Map)['legal_name'],current['legal_name']);
    expect((rebranded['company_snapshot'] as Map)['trn'],current['trn']);
    expect((rebranded['company_snapshot'] as Map)['document_assets'],{'logo':'1/logo/current.png'});
    expect((historical['company_snapshot'] as Map)['legal_name'],'Other issuer');
    expect(()=>quotationPresentationProfile({...historical,'company_snapshot':{'id':2}},current,assets),throwsStateError);
    final existing={...row,'company_snapshot':{'legal_name':current['legal_name'],'trn':current['trn'],'address':'Original address','document_assets':{'logo':'1/logo/old.png'}}};
    final updated=CommercialDocument(quotationPresentationProfile(existing,current,assets),invoice:false);
    expect(updated.company['address'],current['address']);
    expect(updated.company['document_assets'],{'logo':'1/logo/current.png'});
    expect(()=>quotationPresentationProfile({...row,'kind':'tax_invoice'},current,assets),throwsStateError);
  });
  test('quotation display numbers omit revision suffix without changing issued identifiers',(){
    final old={...quote(),'quote_number':'QT-26-01-R1','base_number':'QT-26-01','revision':1};
    expect(CommercialDocument(old,invoice:false).numberLabel,'# QT-26-01');
    expect(visibleQuotationNumber({...old,'quote_number':'QT-26-01-R2','revision':2}),'QT-26-01');
    expect(visibleQuotationNumber({'quote_number':'QT-26-01-R12'}),'QT-26-01');
    expect(visibleQuotationNumber({'quote_number':'CUSTOM-R1','revision':0}),'CUSTOM-R1');
    expect(visibleQuotationNumber({'base_number':'QT-26-01'}),'');
    expect(old['quote_number'],'QT-26-01-R1');
    final inv={...old,'kind':'invoice','invoice_number':'INV-26-001'};
    expect(CommercialDocument(inv,invoice:true).numberLabel,'# INV-26-001');
    expect(CommercialDocument(inv,invoice:true).meta.firstWhere((m)=>m.$1=='P.O. / QTN No.').$2,'QT-26-01');
    final tax={...inv,'kind':'tax_invoice','invoice_number':'TIN-26-002'};
    expect(CommercialDocument(tax,invoice:true).numberLabel,'# TIN-26-002');
  });
  test('unknown and invalid snapshots use original design',(){
    expect(DocumentDesign.fromSnapshot(null),same(DocumentDesign.classic));
    expect(DocumentDesign.fromSnapshot({'version':2}),same(DocumentDesign.classic));
    expect(DocumentDesign.fromSnapshot({'version':1,'preset':'modern','accent':0xFFFFFF}),same(DocumentDesign.classic));
    expect(()=>DocumentDesign.modern.withAccent(0xFFFFFF),throwsArgumentError);
    for(final preset in DocumentDesign.presets){
      final decoded=DocumentDesign.fromSnapshot(preset.toSnapshot());
      expect(decoded.preset,preset.preset);
      expect(decoded.accentHex,preset.accentHex);
    }
  });
  test('design never changes financial or statutory document data',(){
    final row=quote();
    final old=CommercialDocument(row,invoice:false);
    for(final design in DocumentDesign.presets){
      final doc=CommercialDocument(row,invoice:false,design:design);
      expect(doc.displayEntries,old.displayEntries);
      expect(doc.totals,old.totals);
      expect(doc.words,old.words);
      expect(doc.companyDetails,old.companyDetails);
      expect(doc.customerDetails,old.customerDetails);
      expect(doc.meta,old.meta);
    }
  });
  test('all five designs generate long-table, invoice, tax invoice and order PDFs',() async{
    final output=Platform.environment['ERP_PDF_DESIGN_FIXTURES'];
    if(output!=null)Directory(output).createSync(recursive:true);
    final q=quote();
    final inv={...q,'kind':'invoice','invoice_number':'INV-26-001'};
    final tax={...inv,'kind':'tax_invoice','billing_mode':'tax_percent','installment_percent':'30','taxable_base_fils':500000,'net_fils':150000,'vat_fils':7500,'total_fils':157500,'subject':'Advance Amount'};
    final order=<String,dynamic>{
      'direction':'issued','status':'recorded','reference':'LPO-26-001','revision':1,'order_date':'2026-12-15',
      'counterparty':'Synthetic Supplier','description':'Supply materials','issuer_snapshot':q['company_snapshot'],
      'items':[{'description':'Gypsum board','quantity':5,'unit':'NOS','rate':20,'amount_fils':10000}],
      'net_fils':10000,'vat_fils':500,
    };
    final banner=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAlgAAABkAQAAAAByOnOOAAAAHklEQVR42u3BMQEAAADCoPVPbQwfoAAAAAAAAAB4GB2wAAHeyYHiAAAAAElFTkSuQmCC');
    expect(validLetterheadPreview(banner),isTrue);
    final bannerAssets=DocumentAssets(letterhead:pw.MemoryImage(banner));
    final receipt={'company_snapshot':q['company_snapshot'],'customer_snapshot':q['customer_snapshot'],'receipt_number':'RV-26-001','received_date':'2026-12-15','amount_fils':105000,'method':'cash'};
    for(final design in DocumentDesign.presets){
      final fixtures={
        'quote':await buildQuotationPdf(q,design:design),
        'invoice':await buildInvoicePdf(inv,design:design),
        'tax':await buildInvoicePdf(tax,design:design),
        'lpo':await buildSupplierLpoPdf(order,design:design),
        'letterhead':await buildQuotationPdf(q,design:design,assets:bannerAssets),
        'receipt':await buildReceiptVoucher(receipt,[{'invoice_number':'INV-26-001','amount_fils':100000}],design:design),
        'statement':await buildOutstandingStatementPdf(q['company_snapshot'] as Map,q['customer_snapshot'] as Map,'Synthetic Project','2026-12-15',[{'invoice_number':'INV-26-001','project':'Synthetic Project','invoice_fils':105000,'received_fils':50000,'balance_fils':55000}],design:design),
      };
      for(final entry in fixtures.entries){
        expect(String.fromCharCodes(entry.value.take(5)),'%PDF-');
        expect(entry.value.length,greaterThan(1000));
        if(output!=null)File('$output/${design.preset.name}-${entry.key}.pdf').writeAsBytesSync(entry.value);
      }
    }
  },timeout:const Timeout(Duration(minutes:2)));
}
