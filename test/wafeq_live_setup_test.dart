import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/wafeq_live_setup.dart';
void main(){
  testWidgets('unconfigured live setup cannot connect or send',(tester) async{
    final actions=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:WafeqLiveSetup(companyId:1,call:(id,action) async{
      actions.add(action);expect(id,1);
      return {'configured':false,'identity_ready':true,'state':'not_connected','send_enabled':false};
    }))));
    await tester.pumpAndSettle();
    expect(actions,['status']);
    expect(find.text('Production sending: locked'),findsOneWidget);
    expect(find.text('Connect live — read only'),findsNothing);
    expect(find.text('Connect live — outgoing invoices'),findsNothing);
    expect(find.text('Verify live read access'),findsNothing);
  });
  testWidgets('connected production grant exposes read check, never a send action',(tester) async{
    final actions=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:WafeqLiveSetup(companyId:1,call:(id,action) async{
      actions.add(action);
      return action=='status'?{'configured':true,'identity_ready':true,'state':'authorized_read_only','send_enabled':false}:{'api_status':'verified_read_only','send_enabled':false};
    }))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Verify live read access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify live read access'));await tester.pumpAndSettle();
    expect(actions,['status','probe']);
    expect(find.text('Live read access verified. Sending remains disabled.'),findsOneWidget);
  });
}
