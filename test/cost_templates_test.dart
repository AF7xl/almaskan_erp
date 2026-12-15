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
  test('zero and fractional AED cost rates are represented exactly',(){
    expect(templateRate(0),'0.00');
    expect(templateRate(1),'0.01');
    expect(templateRate(1999),'19.99');
  });
}
