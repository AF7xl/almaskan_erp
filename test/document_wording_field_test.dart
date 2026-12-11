import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/document_wording_field.dart';

void main(){
  test('wording matches case-insensitively, removes duplicates and retains full terms',(){
    final terms='Payment: 30% advance\nBalance on completion';
    expect(wordingOptions([' Gypsum Works ','gypsum works','',null]),['Gypsum Works']);
    expect(matchDocumentWording(['Gypsum partition','Gypsum ceiling','Painting'],'GYPSUM CEIL'),['Gypsum ceiling']);
    expect(matchDocumentWording([terms],'payment advance'),[terms]);
    expect(matchDocumentWording([terms],'').isEmpty,true);
  });
  testWidgets('subject suggestions populate field and allow custom text',(tester)async{
    final controller=TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Padding(padding:const EdgeInsets.all(16),
      child:DocumentWordingField(controller:controller,suggestions:const ['Gypsum Works','Painting Works'],label:'Subject',onChanged:(){}),
    ))));
    await tester.enterText(find.byType(TextField),'gyp');await tester.pumpAndSettle();
    expect(find.text('Gypsum Works'),findsOneWidget);
    await tester.tap(find.text('Gypsum Works'));await tester.pumpAndSettle();
    expect(controller.text,'Gypsum Works');
    await tester.enterText(find.byType(TextField),'Custom subject');await tester.pumpAndSettle();
    expect(controller.text,'Custom subject');
    expect(find.text('Gypsum Works'),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
