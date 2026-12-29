import 'package:supabase_flutter/supabase_flutter.dart';
import 'operation_recovery.dart';
import 'incident_monitor.dart';

class CommercialSaveRejected implements Exception {
  const CommercialSaveRejected(this.message,{this.draftVersion});
  final String message;
  final int? draftVersion;
}

String? taxInvoiceProfileError(Map<String,dynamic> company,Object? supplyDate){
  final missing=<String>[];
  if(!RegExp(r'^[0-9]{15}$').hasMatch((company['trn']??'').toString().trim())){
    missing.add('valid 15-digit TRN');
  }
  if((company['address']??'').toString().trim().isEmpty){
    missing.add('company address');
  }
  if(supplyDate==null||DateTime.tryParse(supplyDate.toString())==null){
    missing.add('supply date');
  }
  if(missing.isEmpty)return null;
  return 'Tax invoice requires: ${missing.join(', ')}. Complete Settings → Company profile and select a supply date. No new draft was created.';
}

/// The existing database guards require a draft insert followed by a guarded
/// status transition. A failed finalization leaves a recoverable draft.
Future<void> saveCommercialDocument({required String table,required int companyId,required String projectId,required String id,required Map<String,dynamic> values,required Map<String,dynamic> identity,int? expectedVersion,required int expectedNet,required int expectedVat}) async{
  if(!const {'erp_invoices','erp_quotes'}.contains(table))throw ArgumentError('Unsupported document');
  final client=Supabase.instance.client;
  final user=client.auth.currentUser?.id;
  bool active()=>user!=null&&client.auth.currentUser?.id==user;
  final operation=table=='erp_invoices'?ErpOperation.invoiceSave:ErpOperation.quoteSave;
  if(!active())throw StateError('Sign-in required');
  Future<Map<String,dynamic>?> lookup() async {
    if(!active())throw StateError('Session changed');
    return await client.from(table).select().eq('company_id',companyId).eq('project_id',projectId).eq('id',id).maybeSingle();
  }
  if(table=='erp_invoices'&&identity['kind']=='tax_invoice'){
    final company=await recoverRead(()async=>await client.from('erp_company').select('trn,address').eq('id',companyId).single(),operation:operation,stillActive:active);
    final error=taxInvoiceProfileError(company,values['supply_date']);
    if(error!=null)throw CommercialSaveRejected(error);
  }
  final current=await recoverRead(lookup,operation:operation,stillActive:active);
  if(current!=null&&current['status']!='draft')throw StateError('Document already finalized. Refresh the register.');
  Map<String,dynamic> draft;
  if(!active())throw StateError('Session changed');
  if(expectedVersion!=null){
    if(current==null||current['version']!=expectedVersion)throw StateError('Document changed. Refresh the register.');
    draft=await client.from(table).update(values).eq('company_id',companyId).eq('project_id',projectId).eq('id',id).eq('version',expectedVersion).eq('status','draft').select().single().timeout(requestLimit);
  }else{
    if(current!=null)throw StateError('A prior save exists. Refresh and reopen it.');
    draft=await client.from(table).insert({...values,...identity,'id':id,'company_id':companyId,'project_id':projectId}).select().single().timeout(requestLimit);
  }
  if(draft['net_fils']!=expectedNet||draft['vat_fils']!=expectedVat||
      draft['total_fils']!=expectedNet+expectedVat){
    throw CommercialSaveRejected('The saved totals differ from your preview. Review the draft before issuing.',draftVersion:draft['version'] as int);
  }
  final keys={...values.keys,...identity.keys}..removeWhere((key)=>!draft.containsKey(key));
  // Some write-only inputs are transformed by the database. Compare the
  // persisted line structure as well, and require every available input field.
  keys.addAll(['lines','subject','notes','total_fils']);
  final outcome=await issueWithRecovery(draft:draft,contentKeys:keys,lookup:lookup,stillActive:active,
    issue:()async{
      if(!active())throw StateError('Session changed');
      await client.from(table).update({'status':'issued'}).eq('company_id',companyId).eq('project_id',projectId).eq('id',id).eq('version',draft['version'] as int).eq('status','draft').select('id').single();
    });
  if(outcome==IssueOutcome.issued)return;
  if(outcome==IssueOutcome.draftRetained)throw CommercialSaveRejected('Your draft was saved, but could not be issued. Review it and try again.',draftVersion:draft['version'] as int);
  throw StateError('Save outcome unconfirmed');
}
