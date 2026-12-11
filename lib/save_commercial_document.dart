import 'package:supabase_flutter/supabase_flutter.dart';

class CommercialSaveRejected implements Exception {
  const CommercialSaveRejected(this.message,{this.draftVersion});
  final String message;
  final int? draftVersion;
}
String? taxInvoiceProfileError(Map<String,dynamic> company,Object? supplyDate){
  final missing=<String>[];
  if(!RegExp(r'^[0-9]{15} require a draft insert followed by a guarded
/// status transition. A failed finalization leaves a recoverable draft, never
/// an unconfirmed new document number. The editor reloads after any failure.
Future<void> saveCommercialDocument({required String table,required int companyId,required String projectId,required String id,required Map<String,dynamic> values,required Map<String,dynamic> identity,int? expectedVersion,required int expectedNet,required int expectedVat}) async{
  final client=Supabase.instance.client;
  if(table=='erp_invoices'&&identity['kind']=='tax_invoice'){
    final company=await client.from('erp_company').select('trn,address').eq('id',companyId).single();
    final error=taxInvoiceProfileError(company,values['supply_date']);
    if(error!=null)throw CommercialSaveRejected(error);
  }
  final current=await client.from(table).select('id,status,version,net_fils,vat_fils').eq('company_id',companyId).eq('project_id',projectId).eq('id',id).maybeSingle();
  if(current!=null&&current['status']!='draft'){
    throw StateError('Document already finalized. Refresh the register.');
  }
  Map<String,dynamic> draft;
  if(expectedVersion!=null){
    if(current==null||current['version']!=expectedVersion){throw StateError('Document changed. Refresh the register.');}
    draft=await client.from(table).update(values).eq('company_id',companyId).eq('project_id',projectId).eq('id',id).eq('version',expectedVersion).eq('status','draft').select('id,version,net_fils,vat_fils').single();
  }else{
    if(current!=null){throw StateError('A prior save exists. Refresh and reopen it.');}
    draft=await client.from(table).insert({...values,...identity,'id':id,'company_id':companyId,'project_id':projectId}).select('id,version,net_fils,vat_fils').single();
  }
  if(draft['net_fils']!=expectedNet||draft['vat_fils']!=expectedVat){
    throw StateError('Server calculation changed. Reopen the saved draft and review.');
  }
  try{
    await client.from(table).update({'status':'issued'}).eq('company_id',companyId).eq('project_id',projectId).eq('id',id).eq('version',draft['version'] as int).eq('status','draft').select('id').single();
  }on PostgrestException catch(e){
    // A database rejection rolls back the status change, but the earlier draft
    // remains. Preserve its exact version so retry cannot create a duplicate.
    throw CommercialSaveRejected('${e.message}. An incomplete draft was retained; correct the issue and retry, or delete it from the register.',draftVersion:draft['version'] as int);
  }
}
).hasMatch((company['trn']??'').toString().trim()))missing.add('valid 15-digit TRN');
  if((company['address']??'').toString().trim().isEmpty)missing.add('company address');
  if(supplyDate==null||DateTime.tryParse(supplyDate.toString())==null)missing.add('supply date');
  if(missing.isEmpty)return null;
  return 'Tax invoice requires: ${missing.join(', ')}. Complete Settings → Company profile and select a supply date. No new draft was created.';
}

/// Existing database guards require a draft insert followed by a guarded
/// status transition. A failed finalization leaves a recoverable draft, never
/// an unconfirmed new document number. The editor reloads after any failure.
Future<void> saveCommercialDocument({required String table,required int companyId,required String projectId,required String id,required Map<String,dynamic> values,required Map<String,dynamic> identity,int? expectedVersion,required int expectedNet,required int expectedVat}) async{
  final client=Supabase.instance.client;
  final current=await client.from(table).select('id,status,version,net_fils,vat_fils').eq('company_id',companyId).eq('project_id',projectId).eq('id',id).maybeSingle();
  if(current!=null&&current['status']!='draft'){
    throw StateError('Document already finalized. Refresh the register.');
  }
  Map<String,dynamic> draft;
  if(expectedVersion!=null){
    if(current==null||current['version']!=expectedVersion){throw StateError('Document changed. Refresh the register.');}
    draft=await client.from(table).update(values).eq('company_id',companyId).eq('project_id',projectId).eq('id',id).eq('version',expectedVersion).eq('status','draft').select('id,version,net_fils,vat_fils').single();
  }else{
    if(current!=null){throw StateError('A prior save exists. Refresh and reopen it.');}
    draft=await client.from(table).insert({...values,...identity,'id':id,'company_id':companyId,'project_id':projectId}).select('id,version,net_fils,vat_fils').single();
  }
  if(draft['net_fils']!=expectedNet||draft['vat_fils']!=expectedVat){
    throw StateError('Server calculation changed. Reopen the saved draft and review.');
  }
  await client.from(table).update({'status':'issued'}).eq('company_id',companyId).eq('project_id',projectId).eq('id',id).eq('version',draft['version'] as int).eq('status','draft').select('id').single();
}
