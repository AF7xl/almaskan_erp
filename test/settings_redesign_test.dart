import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/company_settings.dart';
import 'package:almaskan_erp/auth_gate.dart';
import 'package:almaskan_erp/erp_theme.dart';

void main(){
  testWidgets('settings preserve profile edits across numbering and year changes',(tester) async{
    tester.view.physicalSize=const Size(1440,1000);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final years=<int>[];
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:SingleChildScrollView(child:CompanySettings(
      companyId:1,onSaved:(_){},
      profileLoader:(_) async=>{'short_name':'Example','legal_name':'Example LLC'},
      sequenceLoader:(_,year) async{years.add(year);return [{'kind':'invoice','next_number':12,'last_issued':11}];},
    )))));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField,'Company display name'),'Edited name');
    await tester.tap(find.text('Document numbering'));await tester.pumpAndSettle();
    final original=years.single;
    expect(find.text(numberPreview('invoice',original,12)),findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));await tester.pumpAndSettle();
    await tester.tap(find.text('${original-1}').last);await tester.pumpAndSettle();
    expect(years.last,original-1);
    await tester.tap(find.text('Company profile'));await tester.pumpAndSettle();
    expect(find.text('Edited name'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('login validates required fields and responds to narrow viewport',(tester) async{
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:const LoginPage()));
    await tester.tap(find.text('Sign in'));await tester.pumpAndSettle();
    expect(find.text('Enter your email'),findsOneWidget);expect(find.text('Enter your password'),findsOneWidget);
    await tester.tap(find.byTooltip('Show password'));await tester.pumpAndSettle();
    expect(find.byTooltip('Hide password'),findsOneWidget);
    tester.view.physicalSize=const Size(1440,900);await tester.pumpAndSettle();
    expect(find.text('One workspace.\nEvery project.'),findsOneWidget);expect(tester.takeException(),isNull);
  });
}
