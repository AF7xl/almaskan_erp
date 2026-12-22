import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/maintenance_page.dart';

void main() {
  test('Bot reports include open and closed without arbitrary issue text',(){
    final payload=[
      {'number':3,'title':'[ERP CI] Run 123 attempt 1','state':'open','user':{'login':'github-actions[bot]'},'body':'PRIVATE TEST STRING'},
      {'number':4,'title':'[ERP CI] Run 123 attempt 2','state':'closed','state_reason':'not_planned','user':{'login':'github-actions[bot]'}},
      {'number':5,'title':'Customer names','state':'open','user':{'login':'github-actions[bot]'}},
      {'number':6,'title':'[ERP CI] Run 456 attempt 1','state':'open','user':{'login':'external'}},
    ];
    expect(parseMaintenanceIssues(payload),[
      (number:3,title:'[ERP CI] Run 123 attempt 1',state:'open'),
      (number:4,title:'[ERP CI] Run 123 attempt 2',state:'not_planned'),
    ]);
    expect(parseMaintenanceIssues(payload).toString(),isNot(contains('PRIVATE TEST STRING')));
  });
  testWidgets('Unavailable feed does not display false healthy state',(tester)async{
    await tester.pumpWidget(MaterialApp(home:MaintenancePage(load:()async=>throw StateError('offline'))));
    await tester.pumpAndSettle();
    expect(find.text('Report feed unavailable. Check GitHub directly.'),findsOneWidget);
    expect(find.text('Not connected'),findsOneWidget);
    expect(find.text('Issues detected'),findsNothing);
  });
  testWidgets('Customer status uses provider evidence and isolates environment',(tester)async{
    await tester.binding.setSurfaceSize(const Size(1100,1500));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    final environments=<String>[];
    await tester.pumpWidget(MaterialApp(home:MaintenancePage(
      load:()async=>[],
      loadRuntime:(env)async{
        environments.add(env);
        return {'state':'available','environment':env,'issues':[
          {'id':'123','reference':'INFITBOOKS-1','state':'resolved','occurrences':4},
          {'id':'124','reference':'INFITBOOKS-2','state':'open','repair':'blocked','occurrences':2},
        ]};
      },
    )));
    await tester.pumpAndSettle();
    expect(environments,['production']);
    expect(find.text('Issues detected'),findsOneWidget);
    expect(find.text('Marked resolved'),findsWidgets);
    await tester.tap(find.text('Staging test'));
    await tester.pumpAndSettle();
    expect(environments,['production','staging']);
    expect(tester.takeException(),isNull);
  });
}
