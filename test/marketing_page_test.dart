import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/marketing_page.dart';
import 'package:almaskan_erp/demo_main.dart';

void main(){
  testWidgets('Branded desktop preview switches real sample metrics and FAQ',(tester)async{
    tester.view.physicalSize=const Size(1440,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ErpDemoApp());
    await tester.pumpAndSettle();
    expect(find.text('FICTIONAL WORKSPACE'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('preview-2')));
    await tester.pumpAndSettle();
    expect(find.text('Total issued tax invoices'),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('preview-3')));
    await tester.pumpAndSettle();
    expect(find.text('Received payments'),findsOneWidget);
    expect(find.text('Outstanding issued invoices'),findsOneWidget);
    await tester.tap(find.text('FAQ'));
    await tester.pumpAndSettle();
    final q=find.text('Can I subscribe today?');
    await tester.ensureVisible(q);
    await tester.tap(q);
    await tester.pumpAndSettle();
    expect(find.textContaining('only after launch acceptance'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Landing page opens the fictional workspace and returns',(tester)async{
    await tester.pumpWidget(const ErpDemoApp());
    await tester.pumpAndSettle();
    expect(find.text('DEMONSTRATION ONLY — Fictional data. Do not enter real business information.'),findsOneWidget);
    await tester.ensureVisible(find.text('Try interactive demo'));
    await tester.tap(find.text('Try interactive demo'));
    await tester.pumpAndSettle();
    expect(find.text('Back to website'),findsOneWidget);
    await tester.tap(find.text('Back to website'));
    await tester.pumpAndSettle();
    expect(find.text('Try interactive demo'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Narrow preview pricing and guided tour do not collect data',(tester)async{
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:MarketingPage(openWorkspace:(){})));
    await tester.pumpAndSettle();
    await tester.tap(find.text('How it works'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Next step'));
    await tester.tap(find.text('Next step'));
    await tester.pumpAndSettle();
    expect(find.text('Sample project progress'),findsOneWidget);
    await tester.ensureVisible(find.text('Request trial access'));
    await tester.tap(find.text('Request trial access'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No personal details or payments are collected.'),findsOneWidget);
    expect(find.byType(TextField),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
