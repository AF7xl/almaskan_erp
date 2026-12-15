import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/lpo_workspace.dart';

void main(){
  test('cancellation hides the entire superseded LPO chain from active register',(){
    final rows=<LpoRow>[
      {'id':'r3','previous_id':'r2','direction':'received','status':'cancelled'},
      {'id':'r2','previous_id':'r1','direction':'received','status':'recorded'},
      {'id':'r1','previous_id':null,'direction':'received','status':'recorded'},
      {'id':'r4','previous_id':null,'direction':'received','status':'recorded'},
      {'id':'s1','previous_id':null,'direction':'issued','status':'recorded'},
    ];
    expect(visibleLpoOrders(rows,'received').map((r)=>r['id']),['r4']);
    expect(visibleLpoOrders(rows,'received',history:true).map((r)=>r['id']),['r3','r2','r1']);
    expect(visibleLpoOrders(rows,'issued').map((r)=>r['id']),['s1']);
  });
  test('only latest active revision is shown in normal register',(){
    final rows=<LpoRow>[
      {'id':'s2','previous_id':'s1','direction':'issued','status':'recorded'},
      {'id':'s1','previous_id':null,'direction':'issued','status':'recorded'},
    ];
    expect(visibleLpoOrders(rows,'issued').map((r)=>r['id']),['s2']);
    expect(visibleLpoOrders(rows,'issued',history:true).map((r)=>r['id']),['s1']);
  });
}
