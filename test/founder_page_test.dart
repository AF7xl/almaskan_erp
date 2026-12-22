import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/founder_page.dart';

Map<String,dynamic> data() => {
  'income_fils':39900,'expense_fils':9200,
  'companies':[{'id':3,'legal_name':'Example test company','state':'unsubscribed','has_grant':false,'access_revision':0}],
  'entries':[],
  'activity':[],
};
void main(){
  testWidgets('Free access requires explicit duration and reference',(tester)async{
    final actions=<Map<String,dynamic>>[];
    await tester.pumpWidget(MaterialApp(home:FounderPage(section:'access',today:DateTime(2026,12,21),
      load:(_)async=>data(),command:(action,payload)async=>actions.add({'action':action,...payload}),back:(){})));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Give free access'));
    await tester.pumpAndSettle();
    expect(actions,isEmpty);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Confirm')).onPressed,isNull);
    await tester.enterText(find.byType(TextField).last,'Synthetic trial approval');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(actions.single,{'action':'grant_free','company':3,'revision':0,'days':30,'reference':'Synthetic trial approval'});
  });
  testWidgets('Complete receipt requires explicit confirmation and reference',(tester)async{
    final actions=<Map<String,dynamic>>[];
    await tester.pumpWidget(MaterialApp(home:FounderPage(section:'access',today:DateTime(2026,12,21),
      load:(_)async=>data(),command:(action,payload)async=>actions.add({'action':action,...payload}),back:(){})));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Record Complete payment (AED 449)'));
    await tester.tap(find.text('Record Complete payment (AED 449)'));
    await tester.pumpAndSettle();
    expect(actions,isEmpty);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Confirm received AED 449')).onPressed,isNull);
    await tester.enterText(find.byType(TextField).last,'Synthetic Complete receipt');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm received AED 449'));
    await tester.pumpAndSettle();
    expect(actions.single,{'action':'record_complete_bank_payment','company':3,'revision':0,'days':30,'reference':'Synthetic Complete receipt'});
  });
  testWidgets('Cash result is operating receipts less costs, not subscription value',(tester)async{
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=const Size(1280,900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:FounderPage(section:'accounts',today:DateTime(2026,12,21),
      load:(_)async=>data(),command:(_,__)async{},back:(){})));
    await tester.pumpAndSettle();
    expect(find.text('AED 307.00'),findsOneWidget);
    expect(find.text('AED 399.00'),findsOneWidget);
    expect(find.text('AED 92.00'),findsOneWidget);
    expect(find.textContaining('Not audited profit'),findsOneWidget);
  });
}
