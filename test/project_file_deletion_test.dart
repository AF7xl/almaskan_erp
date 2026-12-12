import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/private_files.dart';
void main(){
  test('deletion is confined to project files',(){
    expect(canDeletePrivateFile(projectId:'p'),isTrue);
    expect(canDeletePrivateFile(expenseId:'e'),isFalse);
    expect(canDeletePrivateFile(),isFalse);
    expect(canDeletePrivateFile(projectId:'p',expenseId:'e'),isFalse);
  });
  testWidgets('deleting a file requires explicit confirmation',(tester)async{
    bool? result;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:()async{result=await confirmProjectFileDeletion(context,'ceiling.pdf');},
      child:const Text('Remove'),
    )))));
    await tester.tap(find.text('Remove'));await tester.pumpAndSettle();
    expect(find.textContaining('ceiling.pdf'),findsOneWidget);
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
    expect(result,isFalse);
    await tester.tap(find.text('Remove'));await tester.pumpAndSettle();
    await tester.tap(find.text('Delete permanently'));await tester.pumpAndSettle();
    expect(result,isTrue);
  });
}
