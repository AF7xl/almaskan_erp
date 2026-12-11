import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/quotations_workspace.dart';

void main(){
  testWidgets('unapproval requires explicit confirmation',(tester) async{
    bool? result;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(onPressed:()async{
      result=await showDialog<bool>(context:context,builder:(_)=>const UnapproveQuoteDialog(number:'QT-26-01'));
    },child:const Text('Open'))))));
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    expect(find.text('Unapprove quotation?'),findsOneWidget);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
    expect(result,false);
    await tester.tap(find.text('Open'));await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton,'Unapprove'));await tester.pumpAndSettle();
    expect(result,true);
  });
}
