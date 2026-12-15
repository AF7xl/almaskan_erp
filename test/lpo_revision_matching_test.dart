import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/lpo_workspace.dart';

void main(){
  test('supplier matches remain visible after revision and do not include another company or project',(){
    final original=<String,dynamic>{'id':'one','company_id':1,'project_id':'p','direction':'issued','reference':'LPO-2026-1'};
    final revised=<String,dynamic>{...original,'id':'two','previous_id':'one'};
    final foreign=<String,dynamic>{...original,'id':'foreign','company_id':2};
    final otherProject=<String,dynamic>{...original,'id':'other','project_id':'different'};
    final orders=[original,revised,foreign,otherProject];
    final matches=<LpoRow>[
      {'lpo_id':'one','matched_net_fils':6000},
      {'lpo_id':'two','matched_net_fils':1000},
      {'lpo_id':'foreign','matched_net_fils':9999},
      {'lpo_id':'other','matched_net_fils':9999},
    ];
    expect(supplierOrderMatches(revised,orders,matches).map((m)=>m['matched_net_fils']),[6000,1000]);
    expect(supplierOrderMatches({...revised,'direction':'received'},orders,matches),isEmpty);
  });
}
