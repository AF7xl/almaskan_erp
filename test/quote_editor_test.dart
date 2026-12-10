import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/quotations_workspace.dart';

void main(){
  const service={'name':'Gypsum ceiling','description':'Gypsum ceiling works','unit':'SQM','rate_fils':6500};
  testWidgets('full page quotation editor copies service, supports override and draft save',(tester) async{
    tester.view.physicalSize=const Size(1440,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    QuoteRow? saved;
    bool? result;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:() async{
      result=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>QuoteEditor(
        companyId:1,projectId:'test',kind:'quotation',defaultTerms:'Standard terms',revise:false,services:const [service],
        draftSaver:(_,payload) async{saved=payload;},
      )));
    },child:const Text('Open editor'))))));
    await tester.tap(find.text('Open editor'));await tester.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(find.byKey(const ValueKey('document-summary-scroll')),findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('quote-subject')),'Ceiling works');
    await tester.ensureVisible(find.text('Choose saved service'));
    await tester.tap(find.text('Choose saved service'));await tester.pumpAndSettle();
    await tester.tap(find.text('Gypsum ceiling'));await tester.pumpAndSettle();
    final rate=find.widgetWithText(TextField,'Rate AED');
    await tester.ensureVisible(rate);
    await tester.enterText(rate,'60');
    final qty=find.widgetWithText(TextField,'Qty');
    await tester.enterText(qty,'100');await tester.pumpAndSettle();
    expect(find.text('AED 6,300.00'),findsOneWidget);
    await tester.tap(find.byTooltip('Duplicate item 1'));await tester.pumpAndSettle();
    expect(find.text('2 / 200 items'),findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Remove item 2'));
    await tester.tap(find.byTooltip('Remove item 2'));await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));await tester.pumpAndSettle();
    expect(find.text('Preview · number assigned when saved'),findsOneWidget);
    await tester.tap(find.text('Back to editing'));await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));await tester.pumpAndSettle();
    expect(result,true);
    expect((saved!['lines'] as List).single['rate'],'60');
    expect((saved!['lines'] as List).single['quantity'],'100');
    expect(service['rate_fils'],6500);
    expect(tester.takeException(),isNull);
  });
  testWidgets('narrow variation editor protects unsaved changes',(tester) async{
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:(){
      Navigator.of(context).push(MaterialPageRoute(builder:(_)=>QuoteEditor(
        companyId:1,projectId:'test',kind:'variation',defaultTerms:'',revise:false,draftSaver:(_,__) async{},
      )));
    },child:const Text('Open variation'))))));
    await tester.tap(find.text('Open variation'));await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('quote-subject')),'Extra works');
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'),findsOneWidget);
    await tester.tap(find.text('Keep editing'));await tester.pumpAndSettle();
    expect(find.text('Extra works'),findsOneWidget);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));await tester.pumpAndSettle();
    expect(find.text('Open variation'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
