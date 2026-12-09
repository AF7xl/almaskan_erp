import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/service_catalog.dart';
import 'package:almaskan_erp/quote_math.dart';

void main(){
  test('service default price is copied as exact decimal, not grouped currency',(){
    final row=<String,dynamic>{'rate_fils':125050};
    expect(serviceRateText(row),'1250.50');
    expect(quoteLineFils('2',serviceRateText(row),'SQM'),250100);
    expect(quoteLineFils('2','1200','SQM'),240000);
    expect(row['rate_fils'],125050);
  });
  testWidgets('saved service picker searches and returns default values',(tester) async{
    final row=<String,dynamic>{'name':'Gypsum ceiling','description':'Supply and install gypsum ceiling','unit':'SQM','rate_fils':6500};
    ServiceRow? chosen;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(onPressed:() async{
      chosen=await showDialog<ServiceRow>(context:context,builder:(_)=>ServicePicker(services:[row]));
    },child:const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'gypsum');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gypsum ceiling'));
    await tester.pumpAndSettle();
    expect(chosen?['rate_fils'],6500);
  });
}
