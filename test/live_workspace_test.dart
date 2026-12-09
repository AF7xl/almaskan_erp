import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/live_workspace.dart';
import 'package:almaskan_erp/company_settings.dart';

void main() {
  test('document numbers retain expected padding and shared invoice format',(){
    expect(numberPreview('invoice',2026,1),'INV-26-01');
    expect(numberPreview('invoice',2026,123),'INV-26-123');
    expect(numberPreview('project',2026,1),'PRJ-26-001');
  });
  testWidgets('admin switches companies and workforce is removed', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: LiveWorkspace(
      displayName: 'Sample admin', companies: const [
        {'id':1,'short_name':'Al Maskan','legal_name':'Al Maskan company'},
        {'id':2,'short_name':'Reyah Al Maskan','legal_name':'Reyah company'},
      ], onSignOut: () async {}, onRefreshAccess: () async {},
      dashboardLoader: (id,start,end) async => {'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'attention':<String,dynamic>{},'activity':[]},
      reportLoader: (id,start,end) async => {'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'projects':[],'customers':[],'months':[]},
    )));
    await tester.pumpAndSettle();
    expect(find.text('Al Maskan company'),findsOneWidget);
    expect(find.text('Workforce'),findsNothing);
    expect(find.text('Attendance'),findsNothing);
    expect(find.text('Suppliers'),findsNothing);
    expect(find.text('Quotations'),findsNothing);
    expect(find.text('Invoices'),findsNothing);
    expect(find.text('Tax invoices'),findsNothing);
    expect(find.text('Projects'),findsOneWidget);
    expect(find.text('Ongoing projects'),findsOneWidget);
    expect(find.text('Pending quotations / variations'),findsNothing);
    expect(find.text('Quotations awaiting approval'),findsNothing);
    expect(find.text('Custom dates'),findsOneWidget);
    expect(find.text('Need attention'),findsOneWidget);
    expect(find.text('Approved contract gross'),findsNothing);
    await tester.tap(find.byKey(const ValueKey('company-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reyah Al Maskan').last);
    await tester.pumpAndSettle();
    expect(find.text('Reyah company'),findsOneWidget);
    expect(find.text('Al Maskan company'),findsNothing);
  });
}
