import 'package:supabase_flutter/supabase_flutter.dart';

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
