import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/payments_workspace.dart';
import 'package:almaskan_erp/outstanding_statement.dart';

void main(){
  test('removed invoice records are isolated from active payment filters without changing amounts',(){
    final row=<String,dynamic>{'_removed':true,'credited_fils':0,'outstanding_fils':31500};
    for(final filter in ['all','outstanding','paid','credited']){
      expect(paymentInvoiceVisible(row,filter),isFalse);
    }
    expect(paymentInvoiceVisible(row,'removed'),isTrue);
    expect(row['outstanding_fils'],31500);
    expect(paymentInvoiceVisible({...row,'_removed':false},'outstanding'),isTrue);
    expect(paymentInvoiceVisible({...row,'credited_fils':31500,'outstanding_fils':0},'all'),isFalse);
  });

  test('partial electronic credits remain payable and visible in both filters',(){
    final r=<String,dynamic>{'credited_fils':105000,'effective_total_fils':210000,'outstanding_fils':150000};
    expect(paymentInvoiceVisible(r,'outstanding'),isTrue);
    expect(paymentInvoiceVisible(r,'credited'),isTrue);
    expect(paymentInvoiceVisible(r,'paid'),isFalse);
    expect(paymentInvoiceVisible({...r,'outstanding_fils':0},'paid'),isTrue);
    expect(paymentInvoiceVisible({...r,'effective_total_fils':0,'outstanding_fils':0},'paid'),isFalse);
  });
  test('outstanding statement excludes fully paid and other customers, scopes project, and totals net balances',(){
    final balances=<StatementRow>[
      {'id':'a','customer_id':'c','project_id':'p','invoice_number':'INV-1','effective_total_fils':100000,'paid_fils':40000,'outstanding_fils':60000},
      {'id':'b','customer_id':'c','project_id':'q','invoice_number':'INV-2','effective_total_fils':50000,'paid_fils':0,'outstanding_fils':50000},
      {'id':'paid','customer_id':'c','project_id':'p','invoice_number':'INV-3','effective_total_fils':10000,'paid_fils':10000,'outstanding_fils':0},
      {'id':'other','customer_id':'other','project_id':'p','invoice_number':'INV-4','effective_total_fils':90000,'paid_fils':0,'outstanding_fils':90000},
    ];
    final projects=<StatementRow>[{'id':'p','name':'Villa A'},{'id':'q','name':'Villa B'}];
    final rows=outstandingStatementRows([...balances,balances.first],projects,customerId:'c');
    expect(rows.map((r)=>r['invoice_number']),['INV-1','INV-2']);
    expect(rows.first['project'],'Villa A');
    expect(statementTotals(rows),{'invoice_fils':150000,'received_fils':40000,'balance_fils':110000});
    expect(outstandingStatementRows(balances,projects,customerId:'c',projectId:'p').single['balance_fils'],60000);
    expect(outstandingStatementRows(balances,projects,customerId:'unknown'),isEmpty);
  });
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
