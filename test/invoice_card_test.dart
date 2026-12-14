import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/invoices_workspace.dart';
import 'package:almaskan_erp/erp_theme.dart';

void main(){
  testWidgets('invoice heading shows number, amount, status and billing metadata',(tester) async{
    tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final row=<String,dynamic>{'invoice_number':'INV-26-01','subject':'With reference to above project','total_fils':14175,'status':'issued','issued_at':'2026-12-10T04:00:00Z','quote_number':'QT-26-01','billing_mode':'installment','installment_percent':30};
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:ExpansionTile(
      title:InvoiceCardHeading(row:row),subtitle:InvoiceCardMetadata(row:row),children:[Text(row['subject'] as String)],
    ))));
    await tester.pumpAndSettle();
    expect(find.text('INV-26-01'),findsOneWidget);
    expect(find.text('AED 141.75'),findsOneWidget);
    expect(find.text('Saved'),findsOneWidget);
    expect(find.text('Saved 10/12/2026 · QT-26-01 · 30% installment'),findsOneWidget);
    expect(find.text(row['subject'] as String),findsNothing);
    await tester.tap(find.text('INV-26-01'));await tester.pumpAndSettle();
    expect(find.text(row['subject'] as String),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:InvoiceCardHeading(row:row,creditedFils:4175))));
    expect(find.text('Partially credited'),findsOneWidget);
    expect(find.text('After credits AED 100.00'),findsOneWidget);
  });
}
