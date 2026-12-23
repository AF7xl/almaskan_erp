import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/customer_journey.dart';
import 'package:almaskan_erp/einvoice_outcome.dart';
import 'package:almaskan_erp/subscription_page.dart';

void main(){
  testWidgets('Selecting Complete carries preference, not entitlement',(tester)async{
    final calls=<String>[];
    await tester.pumpWidget(MaterialApp(home:PlanSelectionPage(
      onContinue:(plan,subscribe)=>calls.add('$plan:$subscribe'))));
    await tester.ensureVisible(find.text('Complete'));
    await tester.tap(find.text('Complete'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue to subscription'));
    await tester.tap(find.text('Continue to subscription'));
    expect(calls,['complete:true']);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Checkout return never implies verified payment',(tester)async{
    await tester.pumpWidget(MaterialApp(home:SubscriptionPage(
      status:const {'state':'trial'},paymentResult:'return',onRefresh:()async{})));
    expect(find.textContaining('not confirmed payment'),findsOneWidget);
    expect(find.text('Subscription active'),findsNothing);
  });
  test('Practice outcomes distinguish explicit failures and pending checks',(){
    final record={'status':'accepted','connection_matches':true};
    expect(practiceBucket(record),PracticeBucket.pending);
    expect(practiceBucket({...record,'delivery_status':'failed'}),PracticeBucket.failed);
    expect(practiceBucket({...record,'delivery_status':'delivered_confirmed',
      'tracking_state':'verified','amount_status':'total_matched'}),PracticeBucket.delivered);
    expect(practiceBucket({...record,'delivery_status':'delivered_confirmed',
      'tracking_state':'verified','amount_status':'mismatch'}),PracticeBucket.review);
    expect(practiceBucket({...record,'connection_matches':false}),PracticeBucket.viewOnly);
  });
}
