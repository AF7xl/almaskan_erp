import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/operations_page.dart';

Map<String,dynamic> overview([int n=1]) => {
  'summary':{'total_companies':n,'paid_active':0,'trials':n-1,'billing_review':0,
    'grace':0,'expired':0},
  'monthly_price_fils':39900,'active_plan_value_fils':0,'recorded_paid_periods_fils':0,
  'as_of':'2026-12-21',
  'companies':[{'id':3,'legal_name':'Synthetic company','state':'unsubscribed',
    'active_members':1,'hold_revision':0},
    for(int i=1;i<n;i++){'id':3+i,'legal_name':'Trial company ${i.toString().padLeft(2,'0')}',
      'state':'trial','active_members':1,'hold_revision':0,'access_ends_before':'2026-12-30'}],
};

void main() {
  Future<void> desktop(WidgetTester tester) async {
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(1440,1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Explicit confirmation is still required before trial or hold', (tester) async {
    await desktop(tester);
    final commands=<String>[];
    await tester.pumpWidget(MaterialApp(home:OperationsPage(
      overview:overview(),onRefresh:() async {},onSignOut:() async {},
      onCommand:(company,action,revision,reason,reference) async {
        commands.add('$company:$action:$revision:$reason:$reference');
      },
    )));
    await tester.tap(find.byKey(const ValueKey('admin-nav-companies')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start trial'));
    await tester.pumpAndSettle();
    expect(commands,isEmpty);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Confirm')).onPressed,isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(commands,isEmpty);
    await tester.tap(find.text('Start trial'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last,'CI approval');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(commands,['3:start_trial:0:approved_trial:CI approval']);
    await tester.tap(find.text('Billing review'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last,'Synthetic billing case');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(commands.last,'3:hold:0:payment_mismatch:Synthetic billing case');
  });

  testWidgets('Directory search, status filter and pagination use loaded companies', (tester) async {
    await desktop(tester);
    await tester.pumpWidget(MaterialApp(home:OperationsPage(
      overview:overview(14),onRefresh:()async{},onSignOut:()async{},onCommand:(_,__,___,____,_____)async{},
    )));
    await tester.tap(find.byKey(const ValueKey('admin-nav-companies')));
    await tester.pumpAndSettle();
    expect(find.text('14 matching companies'),findsOneWidget);
    await tester.scrollUntilVisible(find.byTooltip('Next page'),300,scrollable:find.descendant(of:find.byKey(const ValueKey('admin-page-companies')),matching:find.byType(Scrollable)).first);
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('Trial company 13'),findsOneWidget);
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField),'Synthetic');
    await tester.pumpAndSettle();
    expect(find.text('1 matching companies'),findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip,'Trial'));
    await tester.pumpAndSettle();
    expect(find.text('No matching companies.'),findsOneWidget);
  });

  testWidgets('Mobile menu exposes registration and billing, no hidden icon dependency', (tester) async {
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(390,844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    int registrations=0;
    await tester.pumpWidget(MaterialApp(home:OperationsPage(
      overview:overview(),onRefresh:()async{},onSignOut:()async{},
      onRegistration:()=>registrations++,onCommand:(_,__,___,____,_____)async{},
    )));
    expect(tester.takeException(),isNull);
    await tester.tap(find.byTooltip('Open admin navigation'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin-nav-requests')));
    await tester.pumpAndSettle();
    expect(registrations,1);
    await tester.tap(find.byTooltip('Open admin navigation'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin-nav-billing')));
    await tester.pumpAndSettle();
    expect(find.text('Standard monthly price'),findsOneWidget);
    expect(find.text('AED 399.00'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
