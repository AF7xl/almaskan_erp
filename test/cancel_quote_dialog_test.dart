import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/record_actions.dart';
void main(){
 testWidgets('saved quotation cancellation requires a reason',(tester) async{
  String? reason;
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(onPressed:()async{reason=await showDialog<String>(context:context,builder:(_)=>const CancelQuoteDialog(number:'QT-26-01'));},child:const Text('Delete'))))));
  await tester.tap(find.text('Delete'));await tester.pumpAndSettle();
  final confirm=find.widgetWithText(FilledButton,'Confirm cancellation');
  expect(tester.widget<FilledButton>(confirm).onPressed,isNull);
  await tester.enterText(find.byType(TextField),'Duplicate quotation');await tester.pumpAndSettle();
  await tester.tap(confirm);await tester.pumpAndSettle();expect(reason,'Duplicate quotation');
 });
}
