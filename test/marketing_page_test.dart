import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/marketing_page.dart';
import 'package:almaskan_erp/demo_main.dart';

void main(){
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
