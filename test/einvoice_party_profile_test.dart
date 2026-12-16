import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_party_profile.dart';

void main(){
  test('TIN and UAE structured address validation',(){
    expect(suggestTinFromTrn('199000000100003'),'1990000001');
    expect(suggestTinFromTrn('125784857485120'),isNull);
    expect(suggestTinFromTrn(''),isNull);
    expect(partyFieldError('tin','1990000001'),isNull);
    expect(partyFieldError('tin',''),isNull);
    expect(partyFieldError('tin','123456789012345'),isNotNull);
    expect(partyProfileGaps({'tin':'1990000001','street':'Test','city':'Sharjah','emirate':'SHJ'}),isEmpty);
    expect(partyProfileGaps({'tin':'1990000001','street':'Test','city':'Sharjah','emirate':'BAD'}),contains('Emirate missing'));
  });
  testWidgets('profile saves only structured details with prior revision',(tester) async{
    Map<String,dynamic>? payload;
    int? revision;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicePartyProfile(
      companyId:1,loader:() async=>{'tin':'1990000001','street':'Test','city':'Sharjah','emirate':'SHJ','revision':3},
      saver:(data,old) async{payload=data;revision=old;return {...data,'revision':4};},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('E-invoicing address: 0235:1990000001'),findsOneWidget);
    expect(find.textContaining('Network registration is not yet verified.'),findsOneWidget);
    await tester.ensureVisible(find.text('Save e-invoicing details'));
    await tester.tap(find.text('Save e-invoicing details'));
    await tester.pumpAndSettle();
    expect(revision,3);
    expect(payload?['tin'],'1990000001');
    expect(payload?.containsKey('trn'),isFalse);
    expect(find.text('E-invoicing details saved.'),findsOneWidget);
  });
}
