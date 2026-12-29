import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/subscription_page.dart';

void main(){
  const approvedSandbox=bool.fromEnvironment('ERP_STAGING_SIGNUP_APPROVED') &&
    String.fromEnvironment('ERP_ENV')=='staging' && !bool.fromEnvironment('ERP_OPERATOR_CONSOLE');
  testWidgets(approvedSandbox
    ? 'cancel requires confirmation and verified server outcome; resume available'
    : 'without approved staging configuration no billing call or management controls are exposed',(tester) async {
    tester.view.physicalSize=const Size(1100,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final actions=<String>[];
    var cancelled=false;
    await tester.pumpWidget(MaterialApp(home:SubscriptionPage(
      status:const {'state':'active','company_id':1,'plan_code':'standard','amount_fils':39900,'access_ends_before':'2027-02-01'},
      onRefresh:()async{},
      billingCall:(company,action,confirmed)async{
        expect(company,1);actions.add(action);
        if(action=='cancel_plan'){expect(confirmed,isTrue);cancelled=true;}
        if(action=='resume_plan'){expect(confirmed,isTrue);cancelled=false;}
        return {'managed':true,'status':'active','cancel_at_period_end':cancelled,'period_end':1801353600};
      },
    )));
    await tester.pumpAndSettle();
    if(!approvedSandbox){
      expect(find.text('Contact support to manage this subscription.'),findsOneWidget);
      expect(find.text('Plan management'),findsNothing);
      expect(find.text('Cancel plan'),findsNothing);
      expect(find.text('Resume plan'),findsNothing);
      expect(actions,isEmpty);
      return;
    }
    expect(find.text('Plan management'),findsOneWidget);
    final cancel=find.widgetWithText(OutlinedButton,'Cancel plan');
    await tester.ensureVisible(cancel);await tester.tap(cancel);await tester.pumpAndSettle();
    expect(actions,['subscription_status']);
    await tester.tap(find.text('Keep my plan'));await tester.pumpAndSettle();
    expect(actions,['subscription_status']);
    await tester.tap(cancel);await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm cancellation'));await tester.pumpAndSettle();
    expect(actions,['subscription_status','cancel_plan']);
    final resume=find.widgetWithText(OutlinedButton,'Resume plan');
    await tester.ensureVisible(resume);await tester.tap(resume);await tester.pumpAndSettle();
    await tester.tap(find.text('Resume renewal'));await tester.pumpAndSettle();
    expect(actions,['subscription_status','cancel_plan','resume_plan']);
  });
}
