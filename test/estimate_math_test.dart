import 'package:almaskan_erp/estimate_math.dart';
import 'package:almaskan_erp/quote_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:almaskan_erp/estimation_workspace.dart';

void main() {
  EstimateLine line({
    String quantity = '100',
    String unit = 'SQM',
    String material = '22.00',
    String labour = '12.00',
    String transport = '3.00',
    String subcontract = '5.00',
    String other = '0',
  }) => EstimateLine(
    description: 'Ceiling installation',
    quantity: quantity,
    unit: unit,
    material: material,
    labour: labour,
    transport: transport,
    subcontract: subcontract,
    other: other,
  );

  test('category costs, markup, quote amount and actual estimated margin reconcile', () {
    final estimate = calculateEstimate([line()], '20')!;
    expect(estimate.categoryFils, [220000, 120000, 30000, 50000, 0]);
    expect(estimate.costFils, 420000);
    expect(estimate.sellingFils, 504000);
    expect(estimate.profitFils, 84000);
    expect(estimate.marginBasisPoints, 1667);
    expect(estimate.lines.single.toQuoteLine(), {
      'description': 'Ceiling installation',
      'quantity': '100',
      'unit': 'SQM',
      'rate': '50.40',
    });
  });

  test('fractional quantity rounds exactly like the quotation engine', () {
    final estimate = calculateEstimate([line(quantity: '1.125', material: '1.01')], '17.25')!;
    final row = estimate.lines.single.toQuoteLine();
    expect(estimate.sellingFils, quoteLineFils(row['quantity']!, row['rate']!, row['unit']!));
    expect(estimate.costFils, estimate.categoryFils.fold<int>(0, (a, b) => a + b));
    expect(estimate.profitFils, estimate.sellingFils - estimate.costFils);
    expect(row.keys.toSet(), {'description', 'quantity', 'unit', 'rate'});
  });

  test('multiple rows and optional other costs stay separate', () {
    final estimate = calculateEstimate([
      line(),
      line(quantity: '1', unit: 'L/S', material: '0', labour: '0',
        transport: '0', subcontract: '0', other: '500'),
    ], '20')!;
    expect(estimate.costFils, 470000);
    expect(estimate.sellingFils, 564000);
    expect(estimate.categoryFils.last, 50000);
  });

  test('rejects invalid values, invalid quantity precision and over-limit rates', () {
    expect(calculateEstimate([], '20'), isNull);
    expect(calculateEstimate([line()], '-1'), isNull);
    expect(calculateEstimate([line()], '1000.01'), isNull);
    expect(calculateEstimate([line(quantity: '0')], '20'), isNull);
    expect(calculateEstimate([line(quantity: '1.0001')], '20'), isNull);
    expect(calculateEstimate([line(quantity: '1.5', unit: 'NOS')], '20'), isNull);
    expect(calculateEstimate([line(material: '-1')], '20'), isNull);
    expect(calculateEstimate([line(material: '0.001')], '20'), isNull);
    expect(calculateEstimate([line(material: '10000000')], '20'), isNull);
  });

  test('unused blank cost inputs count as zero and match normalized save payload',(){
    final estimate=calculateEstimate([line(quantity:'500',material:'18.00',labour:'10.00',transport:'2.00',subcontract:'',other:'  ')],'25.00')!;
    expect(estimate.costFils,1500000);
    expect(estimate.sellingFils,1875000);
    expect(estimate.profitFils,375000);
    expect(estimate.lines.single.toQuoteLine()['rate'],'37.50');
    expect(normalizedEstimateLine({'description':'  Work  ','quantity':'500','section':'','unit':'SQM','subcontract':'','other':'  ','material':'18.00'}),{'description':'Work','quantity':'500','section':'','unit':'SQM','subcontract':'0','other':'0','material':'18.00'});
    expect(calculateEstimate([line(quantity:'',subcontract:'')],'25'),isNull);
    expect(calculateEstimate([line(subcontract:'abc')],'25'),isNull);
  });

  test('RM example and lowercase unit normalize without changing the arithmetic',(){
    final totals=calculateEstimate([line(quantity:'1000',unit:' rm ',material:'10.00',labour:'5.00',transport:'5.00',subcontract:'10',other:'10')],'20')!;
    expect(totals.costFils,4000000);
    expect(totals.sellingFils,4800000);
    expect(totals.profitFils,800000);
    expect(totals.lines.single.toQuoteLine()['unit'],'RM');
    expect(normalizedEstimateLine({'unit':' rm '})['unit'],'RM');
    expect(estimateLineIssue(line(material:'5.001')),contains('Material'));
    expect(estimateMarkupIssue(''),isNotNull);
  });
  testWidgets('BOQ entry journey displays totals, specific errors and reconciled save',(tester) async{
    await tester.binding.setSurfaceSize(const Size(1500,1000));
    addTearDown(()=>tester.binding.setSurfaceSize(null));
    Map<String,dynamic>? submitted;
    await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:FilledButton(
      onPressed:()=>Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>EstimateEditor(
        companyId:1,projectId:'synthetic',projectLabel:'Synthetic project',
        templateLoader:(_) async=>[],
        saveCall:(params) async{
          submitted=params;
          return {'id':params['p_id'],'cost_fils':4000000,'selling_fils':4800000};
        },
      ))),child:const Text('Open estimate'),
    )))));
    await tester.tap(find.text('Open estimate'));
    await tester.pumpAndSettle();
    Future<void> enter(String label,String value) async{
      final field=find.widgetWithText(TextFormField,label);
      expect(field,findsOneWidget);
      await tester.ensureVisible(field);
      await tester.enterText(field,value);
      await tester.pumpAndSettle();
    }
    await enter('Subject','Synthetic shadow gap');
    await enter('Work description','Supply of 10×10mm shadow gap.');
    await enter('Quantity','1000');
    await enter('Unit (e.g. SQM)','rm');
    await enter('Material','10.00');
    await enter('Labour','5.00');
    await enter('Transportation','5.00');
    await enter('Subcontractor','10');
    await enter('Other','10');
    expect(find.text('Estimated cost: AED 40,000.00'),findsOneWidget);
    expect(find.text('Proposed quotation (excl. VAT): AED 48,000.00'),findsOneWidget);
    expect(find.text('Estimated profit: AED 8,000.00'),findsOneWidget);
    await enter('Other','bad');
    expect(find.textContaining('Other: enter a nonnegative amount'),findsWidgets);
    await tester.tap(find.text('Save estimate'));
    await tester.pumpAndSettle();
    expect(submitted,isNull);
    await enter('Other','10');
    await tester.tap(find.text('Save estimate'));
    await tester.pumpAndSettle();
    expect(submitted?['p_subject'],'Synthetic shadow gap');
    expect((submitted?['p_lines'] as List).single['unit'],'RM');
    expect(find.text('Open estimate'),findsOneWidget);
  });

  test('zero sales has no defined margin', () {
    final estimate = calculateEstimate([
      line(material: '0', labour: '0', transport: '0', subcontract: '0'),
    ], '0')!;
    expect(estimate.sellingFils, 0);
    expect(estimate.marginBasisPoints, isNull);
  });
}
