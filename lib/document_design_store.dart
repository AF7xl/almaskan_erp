import 'package:supabase_flutter/supabase_flutter.dart';
import 'document_design.dart';

const designKinds={'quotation':'Quotation','variation':'Variation quotation','invoice':'Invoice','tax_invoice':'Tax invoice','lpo':'Supplier LPO','receipt':'Receipt voucher','statement':'Statement of account'};
/// Keep production exports on the existing renderer until the migration,
/// snapshot integration and manual visual acceptance are verified.
const documentDesignExportsEnabled=bool.fromEnvironment('ERP_DOCUMENT_DESIGNS',defaultValue:false);

Future<DocumentDesign?> issuedDocumentDesign(Map row,String kind) async{
  if(!documentDesignExportsEnabled)return null;
  final result=await Supabase.instance.client.from('erp_document_design_snapshots')
    .select('design').eq('company_id',row['company_id']).eq('kind',kind).eq('document_id',row['id']).maybeSingle();
  return result==null?null:DocumentDesign.fromSnapshot(result['design']);
}


Future<DocumentDesign?> currentReportDesign(Map company) async{
  if(!documentDesignExportsEnabled||company['id']==null)return null;
  final result=await Supabase.instance.client.from('erp_document_designs').select('preset,accent').eq('company_id',company['id']).eq('kind','statement').maybeSingle();
  return result==null?null:DocumentDesign.fromSnapshot({'version':1,...result});
}
