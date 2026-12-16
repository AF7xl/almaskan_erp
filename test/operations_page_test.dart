import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/operations_page.dart';

void main() {
  testWidgets('Operations overview requires explicit confirmation before trial', (tester) async {
    final commands=<String>[];
    await tester.pumpWidget(MaterialApp(home:OperationsPage(
      overview:const {
        'summary':{'total_companies':1,'paid_active':0,'trials':0,'billing_review':0},
        'active_plan_value_fils':0,'recorded_paid_periods_fils':0,
        'companies':[{'id':3,'legal_name':'Synthetic company','state':'unsubscribed',
          'active_members':1,'hold_revision':0}],
      },onRefresh:() async {},onSignOut:() async {},
      onCommand:(company,action,revision,reason,reference) async {
        commands.add('$company:$action:$revision:$reason:$reference');
      },
    )));
    await tester.scrollUntilVisible(find.text('Start trial'), 250, scrollable:find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start trial'));
    await tester.pumpAndSettle();
    expect(commands,isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(commands,isEmpty);
    await tester.tap(find.text('Start trial'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last,'CI approval');
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(commands,['3:start_trial:0:approved_trial:CI approval']);
  });
}
