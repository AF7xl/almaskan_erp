import 'package:flutter/material.dart';
import 'package:almaskan_erp/marketing_handoff.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/customer_journey.dart';
import 'package:almaskan_erp/einvoice_outcome.dart';
import 'package:almaskan_erp/einvoice_sandbox_documents.dart';
import 'package:almaskan_erp/wafeq_sandbox_connection.dart';
import 'package:almaskan_erp/subscription_page.dart';

import 'package:almaskan_erp/live_workspace.dart';
import 'package:almaskan_erp/erp_theme.dart';

void main(){
  test('Returning customer can deliberately reopen checkout despite completed onboarding',(){
    final uri=Uri.parse('https://infitbooks-staging.pages.dev/?intent=trial&plan=complete&preference=subscribe');
    final requested=wantsSubscriptionEntry(uri,registrationEnabled:true,operatorConsole:false);
    expect(requested,isTrue);
    expect(shouldShowWorkspaceWelcome(seen:false,checkoutRequested:false,freeTrial:true),isFalse);
    expect(shouldShowWorkspaceWelcome(seen:false,checkoutRequested:true,freeTrial:true),isTrue);
    expect(shouldShowWorkspaceWelcome(seen:false,checkoutRequested:false,freeTrial:true,paymentResult:'return'),isTrue);
    expect(shouldShowWorkspaceWelcome(seen:true,checkoutRequested:requested),isTrue);
    expect(shouldShowWorkspaceWelcome(seen:true,checkoutRequested:false),isFalse);
    expect(wantsSubscriptionEntry(uri,registrationEnabled:false,operatorConsole:false),isFalse);
    expect(wantsSubscriptionEntry(uri,registrationEnabled:true,operatorConsole:true),isFalse);
    expect(wantsSubscriptionEntry(Uri.parse('${uri.toString()}&preference=trial'),registrationEnabled:true,operatorConsole:false),isFalse);
  });
  testWidgets('Requested paid route places checkout before free access',(tester)async{
    await tester.pumpWidget(MaterialApp(home:SubscriptionPage(
      status:const {'state':'trial'},preferredPlan:'complete',checkoutFirst:true,
      welcome:true,onContinue:(){},onRefresh:()async{})));
    expect(find.text('Complete your subscription'),findsOneWidget);
    expect(find.text('Continue to secure checkout'),findsOneWidget);
    expect(find.text('Complete · Monthly subscription'),findsOneWidget);
    expect(find.text('Continue with free access'),findsOneWidget);
  },skip:const bool.fromEnvironment('ERP_STAGING_SIGNUP_APPROVED')==false);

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
  testWidgets('Active billing displays confirmed price and upgrade guidance',(tester)async{
    await tester.pumpWidget(MaterialApp(home:SubscriptionPage(
      status:const {'state':'active','plan_code':'standard','amount_fils':39900,'access_ends_before':'2027-02-01'},
      onRefresh:()async{})));
    expect(find.text('Active'),findsOneWidget);
    expect(find.text('Standard plan'),findsOneWidget);
    expect(find.text('AED 399.00 / month'),findsOneWidget);
    expect(find.textContaining('31/01/2027'),findsOneWidget);
    await tester.ensureVisible(find.text('Upgrade plan'));
    await tester.tap(find.text('Upgrade plan'));
    await tester.pumpAndSettle();
    expect(find.text('Upgrade to Complete'),findsOneWidget);
    expect(find.textContaining('No new subscription or charge'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Desktop plan cards have identical heights',(tester)async{
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:PlanOptions(selected:'standard',onSelect:(_){ }))));
    final options=find.byWidgetPredicate((w)=>w is Semantics&&w.properties.button==true&&w.properties.selected!=null);
    expect(options,findsNWidgets(2));
    expect(tester.getSize(options.first).height,tester.getSize(options.last).height);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Checkout return never implies verified payment',(tester)async{
    await tester.pumpWidget(MaterialApp(home:SubscriptionPage(
      status:const {'state':'trial'},paymentResult:'return',onRefresh:()async{})));
    expect(find.textContaining('not confirmed payment'),findsOneWidget);
    expect(find.text('Subscription active'),findsNothing);
  });
  testWidgets('Sandbox register filters real rows and opens document details',(tester)async{
    tester.view.physicalSize=const Size(1280,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final connection=WafeqSandboxController(companyId:1,call:(_,__)async=>{});
    addTearDown(connection.dispose);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceSandboxDocuments(
      companyId:1,loader:(_)async=>[],connection:connection,openConnection:(){},registerOnly:true,
      call:(_,action,fields)async=>{'environment':'sandbox','send_enabled':false,'operation_status':'listed',
        'connection_ready':true,'documents':[
          {'id':'a','company_id':1,'source_invoice_number':'TEST-001','status':'accepted','connection_matches':true,
            'total_fils':105000,'tracking_state':'verified','amount_status':'total_matched','delivery_status':'delivered_confirmed'},
          {'id':'b','company_id':1,'source_invoice_number':'TEST-002','status':'accepted','connection_matches':true,
            'total_fils':88200,'delivery_status':'failed'},
        ]},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('TEST-001'),findsOneWidget);
    expect(find.text('TEST-002'),findsOneWidget);
    await tester.ensureVisible(find.text('Failed').first);
    await tester.tap(find.text('Failed').first);
    await tester.pumpAndSettle();
    expect(find.text('TEST-001'),findsNothing);
    expect(find.text('TEST-002'),findsOneWidget);
    await tester.ensureVisible(find.text('View'));
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    expect(find.text('Check status'),findsOneWidget);
    expect(tester.takeException(),isNull);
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
