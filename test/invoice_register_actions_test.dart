import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/invoices_workspace.dart';

void main(){
  for(final kind in ['invoice','tax_invoice']){
    testWidgets('$kind expands to actions only',(tester) async{
      var clicks=0;
      final row=<String,dynamic>{
        'id':kind,'kind':kind,'invoice_number':'INV-26-01','status':'issued',
        'total_fils':10500,'net_fils':10000,'vat_fils':500,
        'subject':'Long subject must not appear',
        'lines':[{'description':'Hidden line item','quantity':10,'rate':10}],
      };
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:InvoiceRegisterCard(
        row:row,actions:[
          OutlinedButton(onPressed:()=>clicks++,child:const Text('Preview')),
          OutlinedButton(onPressed:(){},child:const Text('PDF')),
          OutlinedButton(onPressed:(){},child:const Text('Delete / cancel invoice')),
        ],
      ))));
      expect(find.text('Preview'),findsNothing);
      await tester.tap(find.text('INV-26-01'));
      await tester.pumpAndSettle();
      expect(find.text('Hidden line item'),findsNothing);
      expect(find.text('Long subject must not appear'),findsNothing);
      expect(find.textContaining('Net AED'),findsNothing);
      expect(find.text('PDF'),findsOneWidget);
      expect(find.text('Delete / cancel invoice'),findsOneWidget);
      await tester.tap(find.text('Preview'));await tester.pumpAndSettle();
      expect(clicks,1);
      expect(tester.takeException(),isNull);
    });
  }
}
