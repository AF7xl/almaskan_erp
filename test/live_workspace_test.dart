import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/live_workspace.dart';
import 'package:almaskan_erp/company_settings.dart';
import 'package:almaskan_erp/erp_theme.dart';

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
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home: LiveWorkspace(
      displayName: 'Sample admin', companies: const [
        {'id':1,'short_name':'Al Maskan','legal_name':'Al Maskan company'},
        {'id':2,'short_name':'Reyah Al Maskan','legal_name':'Reyah company'},
      ], onSignOut: () async {}, onRefreshAccess: () async {},
      dashboardLoader: (id,start,end) async => {'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'attention':<String,dynamic>{},'activity':[]},
      reportLoader: (id,start,end) async => {'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'projects':[],'customers':[],'months':[]},
    )));
    await tester.pumpAndSettle();
    expect(find.text('Al Maskan company'),findsOneWidget);
    expect(find.byType(ErpPageBanner),findsOneWidget);
    expect(ErpStyle.sidebar,const Color(0xFF102B36));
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
    await tester.tap(find.byTooltip('Collapse sidebar'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('desktop-sidebar'))).width,ErpStyle.railWidth);
    expect(find.text('Reyah company'),findsOneWidget);
    await tester.tap(find.byTooltip('Expand sidebar'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(const ValueKey('desktop-sidebar'))).width,ErpStyle.sidebarWidth);
    tester.view.physicalSize=const Size(390,844);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('desktop-sidebar')),findsNothing);
    expect(find.text('Reyah company'),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.text('Projects'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('additional company form opens separate billing, not a workspace', (tester) async {
    tester.view.physicalSize=const Size(1200,900);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var created=0,refresh=0;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:LiveWorkspace(
      displayName:'Sample owner',companies:const [{'id':1,'short_name':'Primary','legal_name':'Primary LLC'}],
      companyCatalog:const [{'id':1,'short_name':'Primary','legal_name':'Primary LLC','can_access':true,'subscription':{'company_id':1,'state':'trial'}},
        {'id':3,'short_name':'Pending','legal_name':'Pending LLC','can_access':false,'subscription':{'company_id':3,'state':'unsubscribed'}}],
      onSignOut:()async{},onRefreshAccess:()async{refresh++;},
      onCreateCompany:(legal,short)async{
        created++;expect(legal,'New LLC');expect(short,'New');
        return {'id':2,'legal_name':legal,'short_name':short,'can_access':false,'subscription':{'company_id':2,'state':'unsubscribed'}};
      },
      dashboardLoader:(id,start,end)async=>{'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'attention':<String,dynamic>{},'activity':[]},
      reportLoader:(id,start,end)async=>{'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'projects':[],'customers':[],'months':[]},
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add company'));
    await tester.pumpAndSettle();
    expect(find.text('Add your company'),findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('new-company-legal')),'New LLC');
    await tester.enterText(find.byKey(const ValueKey('new-company-short')),'New');
    await tester.tap(find.text('Choose subscription'));
    await tester.pumpAndSettle();
    expect(created,1);
    expect(find.text('New LLC'),findsOneWidget);
    expect(find.text('Subscription required'),findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(refresh,1);
    expect(find.text('Primary LLC'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('company-switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pending · Billing required').last);
    await tester.pumpAndSettle();
    expect(find.text('Pending LLC'),findsOneWidget);
    expect(find.text('Subscription required'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
