import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/business_profile_fields.dart';

void main(){
  test('business profile readiness distinguishes optional fields and identity verification',(){
    final values={'tin':'1990000002','street':'Synthetic street','city':'Dubai','emirate':'DXB'};
    expect(businessReadiness('199000000200003',values,company:true),isEmpty);
    expect(businessReadiness('199000000200020',values,company:true),isNotEmpty);
    expect(businessReadiness('199000000200003',{...values,'tin':'1990000001'},company:true),isNotEmpty);
    expect(businessReadiness('',values,company:false),isNotEmpty);
    expect(businessFieldError('billing_email','not-an-email'),isNotNull);
    expect(businessFieldError('billing_email',''),isNull);
  });
  testWidgets('shared profile suggests TIN and preserves printed address until confirmed',(tester) async{
    final draft=BusinessProfileDraft()..populate({'street':'Synthetic street','city':'Dubai','emirate':'DXB'});
    final trn=TextEditingController(text:'199000000200003'),address=TextEditingController(text:'Original address');
    addTearDown((){draft.dispose();trn.dispose();address.dispose();});
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:Form(child:BusinessProfileFields(draft:draft,trn:trn,printAddress:address,enabled:true))))));
    await tester.pumpAndSettle();
    expect(find.text('Basic e-invoice details complete'),findsOneWidget);
    final useTin=find.text('Use suggested TIN from TRN');
    await tester.ensureVisible(useTin);
    await tester.tap(useTin);
    await tester.pumpAndSettle();
    expect(draft.values['tin'],'1990000002');
    expect(address.text,'Original address');
    final copy=find.text('Use structured address on documents');
    await tester.ensureVisible(copy);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use this address'));
    await tester.pumpAndSettle();
    expect(address.text,'Synthetic street\nDubai\nUnited Arab Emirates');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
