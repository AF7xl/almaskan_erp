import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/cost_templates.dart';
import 'package:almaskan_erp/estimate_math.dart';

void main(){
  Map<String,dynamic> template()=> {
    'id':'internal-template','company_id':1,'name':'Gypsum ceiling',
    'description':'Gypsum ceiling installation','unit':'SQM','material_fils':2200,
    'labour_fils':1200,'transport_fils':300,'subcontract_fils':500,'other_fils':200,
  };
  test('copy only accepted BOQ inputs and retain editable unit costs',(){
    final t=template();
    final row=templateBoqLine(t);
    expect(row,{'description':'Gypsum ceiling installation','unit':'SQM','quantity':'1','section':'',
      'material':'22.00','labour':'12.00','transport':'3.00','subcontract':'5.00','other':'2.00'});
    expect(templateUnitCost(t),4400);
    t['material_fils']=2500;
    expect(row['material'],'22.00');
    row['quantity']='500';
    row['labour']='13.00';
    expect(t['labour_fils'],1200);
    final estimate=calculateEstimate([EstimateLine(description:row['description']!,quantity:row['quantity']!,unit:row['unit']!,material:row['material']!,labour:row['labour']!,transport:row['transport']!,subcontract:row['subcontract']!,other:row['other']!)],'20')!;
    expect(estimate.costFils,2250000);
    expect(estimate.sellingFils,2700000);
    expect(estimate.lines.single.toQuoteLine().keys.toSet(),{'description','quantity','unit','rate'});
  });
  test('autocomplete searches name, description and unit; excludes archived entries',(){
    final base=template();
    final other={...base,'id':'other','name':'Partition','description':'Gypsum partition installation'};
    final archived={...base,'id':'old','name':'Gypsum archived','archived':true};
    expect(matchingCostTemplates([other,archived,base],' GYPSUM  ceil ').map((t)=>t['id']),['internal-template']);
    expect(matchingCostTemplates([base,other],'partition sqm').map((t)=>t['id']),['other']);
    expect(matchingCostTemplates([base],'unknown'),isEmpty);
    expect(matchingCostTemplates([base],'   '),isEmpty);
  });
  test('selecting template fills rates without replacing project quantity or section',(){
    final original={'quantity':'55.125','section':'First floor','description':'manual','material':'3.00'};
    final result=applyCostTemplate(original,template());
    expect(result['quantity'],'55.125');
    expect(result['section'],'First floor');
    expect(result['description'],'Gypsum ceiling installation');
    expect(result['material'],'22.00');
    expect(result['unit'],'SQM');
    expect(original['material'],'3.00');
  });
  testWidgets('typing suggests matching templates; selection is explicit',(tester) async{
    String typed='';
    CostTemplate? selected;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Padding(
      padding:const EdgeInsets.all(24),
      child:CostTemplateDescriptionField(value:'',templates:[template()],onChanged:(v)=>typed=v,onSelected:(t)=>selected=t),
    ))));
    await tester.enterText(find.byType(TextFormField),'gyp');
    await tester.pumpAndSettle();
    expect(typed,'gyp');
    expect(selected,isNull);
    expect(find.text('Gypsum ceiling'),findsOneWidget);
    await tester.tap(find.text('Gypsum ceiling'));
    await tester.pumpAndSettle();
    expect(selected?['id'],'internal-template');
    expect(find.text('Gypsum ceiling installation'),findsOneWidget);
  });
  test('zero and fractional AED cost rates are represented exactly',(){
    expect(templateRate(0),'0.00');
    expect(templateRate(1),'0.01');
    expect(templateRate(1999),'19.99');
  });
}
