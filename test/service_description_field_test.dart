import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/service_description_field.dart';
import 'package:almaskan_erp/service_catalog.dart';

const services=<ServiceRow>[
  {'name':'Gypsum ceiling','description':'Supply and install gypsum ceiling','unit':'SQM','rate_fils':6500},
  {'name':'Gypsum partition','description':'Supply and install gypsum partition','unit':'SQM','rate_fils':8500},
  {'name':'Painting','description':'Wall paint','unit':'SQM','rate_fils':2500},
];
void main(){
  test('description matching is case insensitive and matches multiple words',(){
    expect(matchingServices(services,'GYPSUM').length,2);
    expect(matchingServices(services,'install partition').single['name'],'Gypsum partition');
    expect(matchingServices(services,'').isEmpty,true);
    expect(matchingServices(services,'not a service').isEmpty,true);
  });
  testWidgets('live suggestions select the full description and permit custom entry',(tester)async{
    final controller=TextEditingController();
    addTearDown(controller.dispose);
    ServiceRow? selected;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Padding(
      padding:const EdgeInsets.all(20),
      child:ServiceDescriptionField(controller:controller,services:services,onSelected:(s)=>selected=s,onChanged:(_){}),
    ))));
    await tester.enterText(find.byType(TextField),'gyp');await tester.pumpAndSettle();
    expect(find.text('Gypsum ceiling'),findsOneWidget);
    expect(find.text('Gypsum partition'),findsOneWidget);
    expect(find.text('Painting'),findsNothing);
    await tester.tap(find.text('Gypsum ceiling'));await tester.pumpAndSettle();
    expect(controller.text,'Supply and install gypsum ceiling');
    expect(selected?['rate_fils'],6500);
    await tester.enterText(find.byType(TextField),'Custom work');await tester.pumpAndSettle();
    expect(controller.text,'Custom work');
    expect(find.text('Gypsum ceiling'),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
