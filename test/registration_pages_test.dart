import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/registration_pages.dart';

void main(){
  testWidgets('Registration rejects mismatched passwords without calling Auth',(tester)async{
    int calls=0;
    await tester.pumpWidget(MaterialApp(home:RegistrationSignup(signUp:(_,__)async{calls++;})));
    final fields=find.byType(TextField);
    await tester.enterText(fields.at(0),'sample@example.invalid');
    await tester.enterText(fields.at(1),'synthetic-long-password');
    await tester.enterText(fields.at(2),'different-long-password');
    await tester.ensureVisible(find.widgetWithText(FilledButton,'Create account'));
    await tester.tap(find.widgetWithText(FilledButton,'Create account'));
    await tester.pumpAndSettle();
    expect(calls,0);
    await tester.enterText(fields.at(2),'synthetic-long-password');
    await tester.ensureVisible(find.widgetWithText(FilledButton,'Create account'));
    await tester.tap(find.widgetWithText(FilledButton,'Create account'));
    await tester.pumpAndSettle();
    expect(calls,1);
    expect(find.textContaining('check your email'),findsOneWidget);
  });
  testWidgets('Pending applicant cannot resubmit or obtain access',(tester)async{
    await tester.pumpWidget(MaterialApp(home:RegistrationRequestPage(state:'pending',
      submit:(_,__,___)async{},refresh:()async{},signOut:()async{})));
    expect(find.text('Awaiting approval'),findsOneWidget);
    expect(find.byType(TextField),findsNothing);
    expect(find.text('Submit access request'),findsNothing);
  });

  testWidgets('Operator approval must include explicit evidence',(tester)async{
    final calls=<String>[];
    await tester.pumpWidget(MaterialApp(home:RegistrationQueuePage(
      load:()async=>[{'request_id':'request-1','legal_name':'Synthetic pending company',
        'owner_name':'Test owner','email':'owner@example.invalid'}],
      review:(id,decision,reference)async=>calls.add('$id:$decision:$reference'),
      back:(){},
    )));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Approve'));
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(calls,isEmpty);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Confirm')).onPressed,isNull);
    await tester.enterText(find.byType(TextField).last,'Synthetic verification');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(calls,['request-1:approved:Synthetic verification']);
  });
}
