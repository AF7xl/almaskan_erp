typedef StatementRow=Map<String,dynamic>;
int statementFils(Object? v)=>(v as num?)?.toInt()??0;

/// Current invoice balances, after credits and payment allocation reversals.
/// Never include paid invoices, unallocated customer credit, or ledger events.
List<StatementRow> outstandingStatementRows(Iterable<StatementRow> balances,Iterable<StatementRow> projects,{required String customerId,String? projectId}){
  final names={for(final p in projects)p['id']:p['name']?.toString()??''};
  final seen=<Object>{};
  final rows=<StatementRow>[];
  for(final b in balances){
    if(b['customer_id']!=customerId||(projectId!=null&&b['project_id']!=projectId)||statementFils(b['outstanding_fils'])<=0||b['id']==null||!seen.add(b['id']!))continue;
    rows.add({'invoice_number':b['invoice_number'],'project':names[b['project_id']]??'Project ${b['project_id']}',
      'invoice_fils':statementFils(b['effective_total_fils']),'received_fils':statementFils(b['paid_fils']),'balance_fils':statementFils(b['outstanding_fils'])});
  }
  rows.sort((a,b){final p=a['project'].toString().compareTo(b['project'].toString());return p==0?a['invoice_number'].toString().compareTo(b['invoice_number'].toString()):p;});
  return rows;
}
StatementRow statementTotals(Iterable<StatementRow> rows)=>{for(final key in ['invoice_fils','received_fils','balance_fils'])key:rows.fold<int>(0,(sum,r)=>sum+statementFils(r[key]))};
