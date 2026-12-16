import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pdf/widgets.dart' as pw;
import 'document_archive.dart';
import 'document_design.dart';

const designKinds={'quotation':'Quotation','variation':'Variation quotation','invoice':'Invoice','tax_invoice':'Tax invoice','lpo':'Supplier LPO','receipt':'Receipt voucher','statement':'Statement of account'};
/// Gate editing during manual acceptance only. Reading persisted designs
/// must not depend on the build flag, or a normal build could archive the
/// wrong layout for a document already issued with a custom design.
const documentDesignExportsEnabled=bool.fromEnvironment('ERP_DOCUMENT_DESIGNS',defaultValue:false);

Future<DocumentDesign?> issuedDocumentDesign(Map row,String kind) async{
  final result=await Supabase.instance.client.from('erp_document_design_snapshots')
    .select('design').eq('company_id',row['company_id']).eq('kind',kind).eq('document_id',row['id']).maybeSingle();
  return result==null?null:DocumentDesign.fromSnapshot(result['design']);
}


Future<DocumentDesign?> currentReportDesign(Map company) async{
  if(company['id']==null)return null;
  final result=await Supabase.instance.client.from('erp_document_designs').select('preset,accent').eq('company_id',company['id']).eq('kind','statement').maybeSingle();
  return result==null?null:DocumentDesign.fromSnapshot({'version':1,...result});
}

bool validLetterheadPath(String path,int companyId)=>RegExp(r'^[1-9][0-9]{0,8}/letterhead/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]png$').hasMatch(path)&&path.startsWith('$companyId/');

Future<Uint8List> readLetterhead(String path,int companyId) async{
  if(!validLetterheadPath(path,companyId))throw StateError('Invalid letterhead reference');
  final bytes=await Supabase.instance.client.storage.from('erp-company-assets').download(path);
  if(!validLetterheadPreview(bytes))throw StateError('Invalid letterhead image');
  return bytes;
}
bool validLetterheadPreview(Uint8List bytes){
  if(bytes.length<33||bytes.length>2097152)return false;
  const signature=[137,80,78,71,13,10,26,10];
  for(var i=0;i<signature.length;i++){if(bytes[i]!=signature[i])return false;}
  final data=ByteData.sublistView(bytes);
  if(data.getUint32(8)!=13||String.fromCharCodes(bytes.sublist(12,16))!='IHDR')return false;
  final w=data.getUint32(16),h=data.getUint32(20);
  return w>=300&&w<=3000&&h>=30&&h<=1000&&w>=3*h&&w<=12*h;
}
Future<DocumentAssets> withIssuedLetterhead(DocumentAssets assets,DocumentDesign? design,int companyId) async{
  final path=design?.letterheadPath;
  if(path==null)return assets;
  return DocumentAssets(logo:assets.logo,stamp:assets.stamp,signature:assets.signature,letterhead:pw.MemoryImage(await readLetterhead(path,companyId)));
}

Future<DocumentDesign?> currentDocumentPreference(int companyId,String kind) async{
  final result=await Supabase.instance.client.from('erp_document_designs').select().eq('company_id',companyId).eq('kind',kind).maybeSingle();
  return result==null?null:DocumentDesign.fromSnapshot({'version':1,...result});
}

Future<DocumentDesign?> draftDocumentDesign(int companyId,String kind) async=>
  await currentDocumentPreference(companyId,kind)??DocumentDesign.classic;

/// Display preference only: never mutate the issued quotation or its archive.
class QuotationLayouts {
  const QuotationLayouts({required this.original,required this.preference});
  final DocumentDesign? original,preference;
  DocumentDesign get originalLayout=>original??DocumentDesign.classic;
  DocumentDesign get currentLayout=>preference??originalLayout;
  bool get changed=>currentLayout.preset!=originalLayout.preset||
    currentLayout.accentHex!=originalLayout.accentHex||
    currentLayout.letterheadPath!=originalLayout.letterheadPath;
}

Future<QuotationLayouts> loadQuotationLayouts(Map row) async{
  final companyId=row['company_id'];
  final kind=row['kind']?.toString()??'quotation';
  if(companyId is! int||!{'quotation','variation'}.contains(kind)){
    throw StateError('Quotation design unavailable');
  }
  final original=await issuedDocumentDesign(row,kind);
  final preference=await currentDocumentPreference(companyId,kind);
  return QuotationLayouts(original:original,preference:preference);
}
