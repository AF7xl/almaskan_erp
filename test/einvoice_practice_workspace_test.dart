import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_practice_workspace.dart';
import 'package:almaskan_erp/einvoicing_workspace.dart';

Future<void> click(WidgetTester tester, Finder control) async{
  await tester.ensureVisible(control);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

void main(){
  test('practice billing uses exact fils and refuses invalid stage transitions',(){
    final s=EInvoicePracticeSession();
    s.submit();s.track();
    expect(s.stage,PracticeStage.ready);
    s.setBilling(PracticeBilling.advance);
    expect(s.netFils,300000);
    expect(s.vatFils,15000);
    expect(s.totalFils,315000);
    s.create();
    s.setCondition(PracticeCondition.missingBuyer);
    s.validate();
    expect(s.stage,PracticeStage.invalid);
    s.submit();
    expect(s.stage,PracticeStage.invalid);
    s.setCondition(PracticeCondition.normal);
    s.validate();
    s.setBilling(PracticeBilling.finalClaim);
    expect(s.billing,PracticeBilling.advance);
    s.submit();s.track();
    expect(s.stage,PracticeStage.completed);
    s.submit();s.track();
    expect(s.stage,PracticeStage.completed);
    s.reset();
    s.setBilling(PracticeBilling.progress);
    expect(s.totalFils,630000);
    s.setBilling(PracticeBilling.finalClaim);
    expect(s.totalFils,105000);
    s.setCondition(PracticeCondition.rejected);
    s.create();s.validate();s.submit();s.track();
    expect(s.stage,PracticeStage.rejected);
  });

  testWidgets('practice is usable without provider or live data, and mode switches isolate tabs',(tester)async{
    final sandbox=<String>[],live=<String>[];
    var realInvoiceReads=0;
    tester.view.physicalSize=const Size(1100,850);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoicingWorkspace(
      companyId:12,companyName:'Real company must not appear in training',
      connectionCall:(id,action)async{
        sandbox.add(action);return {'environment':'sandbox','configured':false,'state':'not_connected',
          'provider_setup':{'hosted_callback_ready':false,'oauth_credentials_ready':false,'api_key_ready':false}};
      },
      incomingCall:(id,action)async{
        live.add(action);return {'environment':'live','configured':false,'identity_ready':false,'state':'not_connected','send_enabled':false};
      },
      loader:(id)async{realInvoiceReads++;return [];},
    )))));
    await tester.pumpAndSettle();
    expect(find.text('Practice e-invoicing'),findsOneWidget);
    expect(find.textContaining('Real company must not appear in training'),findsNothing);
    expect(find.byKey(const ValueKey('einvoice-outgoing-tab')),findsNothing);
    expect(find.byKey(const ValueKey('einvoice-live-tab')),findsNothing);
    expect(sandbox,isEmpty);expect(live,isEmpty);expect(realInvoiceReads,0);

    await click(tester,find.text('Create practice invoice'));
    await click(tester,find.text('Validate practice invoice'));
    await click(tester,find.text('Simulate submission'));
    expect(find.text('Simulate sending this practice invoice?'),findsOneWidget);
    await tester.tap(find.text('Confirm simulation'));
    await tester.pumpAndSettle();
    await click(tester,find.text('Track simulated status'));
    expect(find.text('Buyer delivery: Delivered (simulated)'),findsOneWidget);
    expect(find.text('Tax reporting: Reported (simulated)'),findsOneWidget);
    expect(sandbox,isEmpty);expect(live,isEmpty);expect(realInvoiceReads,0);

    await click(tester,find.byKey(const ValueKey('einvoice-connection-tab')));
    expect(sandbox,['status']);
    expect(find.textContaining('Sandbox callback setup is incomplete'),findsOneWidget);
    expect(tester.widget<FilledButton>(find.ancestor(of:find.text('Connect Wafeq'),matching:find.byWidgetPredicate((w)=>w is FilledButton))).onPressed,isNull);
    expect(live,isEmpty);
    await click(tester,find.byKey(const ValueKey('einvoice-live-mode')));
    expect(live,['status']);
    expect(find.text('Production sending: locked'),findsOneWidget);
    expect(find.byKey(const ValueKey('einvoice-practice-tab')),findsNothing);
    expect(find.byKey(const ValueKey('einvoice-diagnostics-tab')),findsNothing);
    expect(realInvoiceReads,0);
    await click(tester,find.byKey(const ValueKey('einvoice-outgoing-tab')));
    expect(realInvoiceReads,1);
    expect(sandbox,['status']);
    await click(tester,find.byKey(const ValueKey('einvoice-sandbox-mode')));
    expect(find.text('Practice e-invoicing'),findsOneWidget);
    expect(find.byKey(const ValueKey('einvoice-outgoing-tab')),findsNothing);
    expect(tester.takeException(),isNull);
  });

  testWidgets('practice validation and simulated rejection work in narrow view',(tester)async{
    await tester.binding.setSurfaceSize(const Size(390,800));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:EInvoicePracticeWorkspace(),
    ))));
    await tester.pumpAndSettle();
    final condition=find.byType(DropdownButtonFormField<PracticeCondition>);
    await click(tester,condition);
    await tester.tap(find.text('Missing buyer reference').last);
    await tester.pumpAndSettle();
    await click(tester,find.text('Create practice invoice'));
    await click(tester,find.text('Validate practice invoice'));
    expect(find.text('Practice validation failed'),findsOneWidget);
    expect(find.text('Simulate submission'),findsNothing);
    await click(tester,condition);
    await tester.tap(find.text('Simulated provider rejection').last);
    await tester.pumpAndSettle();
    await click(tester,find.text('Validate practice invoice'));
    await click(tester,find.text('Simulate submission'));
    await tester.tap(find.text('Confirm simulation'));await tester.pumpAndSettle();
    await click(tester,find.text('Track simulated status'));
    expect(find.text('Practice submission rejected'),findsOneWidget);
    expect(find.text('Tax reporting: Not reported (simulated)'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
