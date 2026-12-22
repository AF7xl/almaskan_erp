import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/marketing_page.dart';
import 'package:almaskan_erp/demo_main.dart';

void main(){
  testWidgets('Desktop product navigation, module details and e-invoicing education',(tester)async{
    tester.view.physicalSize=const Size(1440,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ErpDemoApp());
    await tester.pumpAndSettle();
    expect(find.textContaining('From projects'),findsWidgets);
    expect(find.text('Try interactive demo'),findsNothing);
    expect(find.text('Open the demo'),findsNothing);
    expect(find.text('View every feature in detail'),findsNothing);
    expect(find.text('Spend less time on paperwork'),findsOneWidget);
    expect(find.text('Stay on top of cash flow'),findsOneWidget);
    await tester.tap(find.text('Features'));
    await tester.pumpAndSettle();
    final billing=find.byKey(const ValueKey('module-2'));
    await tester.ensureVisible(billing);
    await tester.tap(billing);
    await tester.pumpAndSettle();
    expect(find.text('Bill according to the way you work.'),findsOneWidget);
    final provider=find.text('HOW THE UAE MODEL WORKS');
    await tester.ensureVisible(provider);
    await tester.pumpAndSettle();
    expect(find.text('Tax reporting to the FTA'),findsOneWidget);
    expect(find.textContaining('not an accredited service provider'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Narrow website only offers Standard free trial and safe login gating',(tester)async{
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ErpDemoApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pricing'));
    await tester.pumpAndSettle();
    expect(find.text('STANDARD PLAN'),findsOneWidget);
    expect(find.text('Free trial'),findsOneWidget);
    final trial=find.text('Start free trial').at(2);
    await tester.ensureVisible(trial);
    await tester.tap(trial);
    await tester.pumpAndSettle();
    expect(find.text('Start your free trial'),findsOneWidget);
    expect(find.textContaining('No personal details or payments are collected'),findsOneWidget);
    expect(find.byType(TextField),findsNothing);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Trial and login invoke their distinct callbacks',(tester)async{
    var trials=0,logins=0;
    await tester.pumpWidget(MaterialApp(home:MarketingPage(onTrial:()=>trials++,onLogin:()=>logins++)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log in'));
    await tester.ensureVisible(find.text('Start free trial').first);
    await tester.tap(find.text('Start free trial').first);
    expect(trials,1);
    expect(logins,1);
    expect(tester.takeException(),isNull);
  });
}
