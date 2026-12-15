import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/commercial_document_format.dart';

void main(){
  const address='Industrial Area 12, Building 10, Sharjah, United Arab Emirates';
  const company={'address':address,'trn':'100000000000003','phone':'0500000000'};
  test('short commercial issuer address preserves contact details',(){
    expect(commercialIssuerAddress(company),'Sharjah\nUnited Arab Emirates');
    expect(commercialIssuerDetails(company),['Sharjah\nUnited Arab Emirates','TRN: 100000000000003','0500000000']);
    expect(company['address'],address);
  });
  test('statutory address and other emirates remain intact',(){
    expect(commercialIssuerAddress(company,statutory:true),address);
    expect(commercialIssuerAddress({'address':'Business Bay, Dubai, UAE'}),'Business Bay, Dubai, UAE');
    expect(commercialIssuerAddress({'address':'Dubai-Sharjah Road, Dubai, UAE'}),'Dubai-Sharjah Road, Dubai, UAE');
    expect(commercialIssuerAddress({}),'');
  });
  test('quotation issuer is shortened, tax issuer and customer preserved',(){
    const row={'company_snapshot':company,'customer_snapshot':{'address':'Al Quoz, Dubai, UAE'}};
    final quote=CommercialDocument(row,invoice:false);
    final tax=CommercialDocument({...row,'kind':'tax_invoice'},invoice:true);
    expect(quote.companyDetails.first,'Sharjah\nUnited Arab Emirates');
    expect(tax.companyDetails.first,address);
    expect(quote.customerDetails.first,'Al Quoz, Dubai, UAE');
    expect(tax.customerDetails.first,'Al Quoz, Dubai, UAE');
  });
}
