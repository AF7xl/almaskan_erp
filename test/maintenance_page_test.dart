import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/maintenance_page.dart';

void main() {
  test('Only open fixed-format bot reports are shown; arbitrary issue text is ignored',(){
    final payload=[
      {'number':3,'title':'[ERP CI] Run 123 attempt 1','state':'open','user':{'login':'github-actions[bot]'},'body':'PRIVATE TEST STRING'},
      {'number':4,'title':'[ERP CI] Run 123 attempt 2','state':'closed','user':{'login':'github-actions[bot]'}},
      {'number':5,'title':'Customer names or other arbitrary text','state':'open','user':{'login':'github-actions[bot]'}},
      {'number':6,'title':'[ERP CI] Run 456 attempt 1','state':'open','user':{'login':'external'}},
    ];
    expect(parseMaintenanceIssues(payload),[(number:3,title:'[ERP CI] Run 123 attempt 1')]);
    expect(parseMaintenanceIssues(payload).toString(),isNot(contains('PRIVATE TEST STRING')));
  });
  testWidgets('Unavailable feed does not display false healthy state',(tester)async{
    await tester.pumpWidget(MaterialApp(home:MaintenancePage(load:()async=>throw StateError('offline'))));
    await tester.pumpAndSettle();
    expect(find.text('Report feed unavailable. Check GitHub directly.'),findsOneWidget);
    expect(find.text('0 matching open reports'),findsNothing);
  });
}
