import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/record_actions.dart';
void main(){
  testWidgets('cancellation requires a reason and returns it on confirmation',(tester) async{
    String? reason;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:() async{reason=await showDialog<String>(context:context,builder:(_)=>const CancelExpenseDialog());},child:const Text('Cancel expense'),
    )))));
    await tester.tap(find.text('Cancel expense'));await tester.pumpAndSettle();
    final confirm=find.widgetWithText(FilledButton,'Confirm cancellation');
    expect(tester.widget<FilledButton>(confirm).onPressed,isNull);
    await tester.enterText(find.byType(TextField),'Duplicate entry');await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed,isNotNull);
    await tester.tap(confirm);await tester.pumpAndSettle();
    expect(reason,'Duplicate entry');
  });
}
