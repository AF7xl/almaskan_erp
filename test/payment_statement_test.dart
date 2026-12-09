import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/payments_workspace.dart';

void main(){
  test('statement running balances include opening and each debit and credit',(){
    final statement=<String,dynamic>{
      'opening_fils':10000,
      'entries':[
        {'debit_fils':5000,'credit_fils':0},
        {'debit_fils':0,'credit_fils':18000},
      ],
    };
    final rows=statementRunningBalances(statement);
    expect(rows.map((r)=>r['running_fils']).toList(),[15000,-3000]);
    expect(statementRunningBalances(statement).last['running_fils'],-3000);
  });
}
