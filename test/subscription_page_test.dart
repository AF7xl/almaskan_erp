import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/subscription_page.dart';

void main() {
  testWidgets('Complete plan is shown only with verified active price', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SubscriptionPage(
      status: const {'state':'active','plan_code':'complete','amount_fils':44900,'currency':'AED'},
      onRefresh: () async {},
    )));
    expect(find.text('AED 449.00 / month'), findsOneWidget);
    expect(find.textContaining('requires separate provider activation'), findsOneWidget);
  });
  testWidgets('Expired subscription shows renewal guidance and preserves records',
      (tester) async {
    var checks=0;
    await tester.pumpWidget(MaterialApp(home: SubscriptionPage(
      status: const {'state':'expired','amount_fils':39900,'currency':'AED'},
      onRefresh: () async { checks++; },
    )));
    expect(find.text('Subscription expired'), findsOneWidget);
    expect(find.text('AED 399 / month'), findsOneWidget);
    expect(find.textContaining('records are not deleted'), findsOneWidget);
    await tester.ensureVisible(find.text('Check subscription'));
    await tester.tap(find.text('Check subscription'));
    await tester.pumpAndSettle();
    expect(checks,1);
  });
  testWidgets('Trial displays last inclusive access date', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SubscriptionPage(
      status: const {'state':'trial','access_ends_before':'2027-01-01',
        'amount_fils':39900,'currency':'AED'},
      onRefresh: () async {},
    )));
    expect(find.text('Trial active'), findsOneWidget);
    expect(find.text('No subscription charge'), findsOneWidget);
    expect(find.textContaining('card details are entered only on Stripe'), findsOneWidget);
    expect(find.text('Access through 31/12/2026 (UAE time)'), findsOneWidget);
  });
}
