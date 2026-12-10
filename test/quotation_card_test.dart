import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/quotations_workspace.dart';
import 'package:almaskan_erp/erp_theme.dart';

void main(){
  testWidgets('quotation heading shows financial metadata rather than long subject',(tester) async{
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final row=<String,dynamic>{'quote_number':'QT-26-01','subject':'With reference to above project please find supply of materials','total_fils':14175,'status':'approved','issued_at':'2026-12-09T22:00:00Z','revision':0,'lines':[{}]};
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:ExpansionTile(
      title:QuotationCardHeading(row:row,accepted:true),subtitle:QuotationCardMetadata(row:row),children:[Text(row['subject'] as String)],
    ))));
    await tester.pumpAndSettle();
    expect(find.text('QT-26-01'),findsOneWidget);
    expect(find.text('AED 141.75'),findsOneWidget);
    expect(find.text('Approved · Current'),findsOneWidget);
    expect(find.text('Issued 10/12/2026 · Original · 1 item'),findsOneWidget);
    expect(find.text(row['subject'] as String),findsNothing);
    await tester.tap(find.text('QT-26-01'));await tester.pumpAndSettle();
    expect(find.text(row['subject'] as String),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('draft date and variation LPO are distinguished',(tester) async{
    final row=<String,dynamic>{'status':'issued','issued_at':'2026-12-10T04:00:00Z','revision':2,'lines':[{},{}]};
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:QuotationCardMetadata(row:row,variation:true))));
    expect(find.text('Issued 10/12/2026 · Revision 2 · 2 items · LPO pending'),findsOneWidget);
  });
}
