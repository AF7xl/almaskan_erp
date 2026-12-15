import 'package:supabase_flutter/supabase_flutter.dart';
import 'document_design.dart';

const designKinds={'quotation':'Quotation','variation':'Variation quotation','invoice':'Invoice','tax_invoice':'Tax invoice','lpo':'Supplier LPO'};
/// Keep production exports on the existing renderer until the migration,
/// snapshot integration and manual visual acceptance are verified.
const documentDesignExportsEnabled=bool.fromEnvironment('ERP_DOCUMENT_DESIGNS',defaultValue:false);

Future<DocumentDesign?> issuedDocumentDesign(Map row,String kind) async{
  if(!documentDesignExportsEnabled)return null;
  final result=await Supabase.instance.client.from('erp_document_design_snapshots')
    .select('design').eq('company_id',row['company_id']).eq('kind',kind).eq('document_id',row['id']).maybeSingle();
  return result==null?null:DocumentDesign.fromSnapshot(result['design']);
}

