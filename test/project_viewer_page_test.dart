import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/project_viewer_page.dart';

void main() {
  testWidgets('Limited project portal shows only read-only project fields', (tester) async {
    var refreshes=0;
    var signOuts=0;
    await tester.pumpWidget(MaterialApp(home: ProjectViewerPage(
      workspace:const {'state':'active','projects':[{'name':'Sample project',
        'project_number':'PRJ-001','status':'ongoing','bank_account_number':'not displayed'}]},
      onRefresh:() async { refreshes++; },
      onSignOut:() async { signOuts++; },
    )));
    expect(find.text('Sample project'),findsOneWidget);
    expect(find.text('PRJ-001'),findsOneWidget);
    expect(find.text('ongoing'),findsOneWidget);
    expect(find.text('not displayed'),findsNothing);
    expect(find.text('Finance'),findsNothing);
    expect(find.text('Create project'),findsNothing);
    await tester.tap(find.byTooltip('Refresh access'));
    await tester.tap(find.text('Sign out'));
    expect(refreshes,1);
    expect(signOuts,1);
  });

  testWidgets('Restricted portal never displays stale project records', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ProjectViewerPage(
      workspace:const {'state':'restricted','projects':[{'name':'Old project'}]},
      onRefresh:() async {},
      onSignOut:() async {},
    )));
    expect(find.text('Workspace access restricted'),findsOneWidget);
    expect(find.text('Old project'),findsNothing);
  });
}
