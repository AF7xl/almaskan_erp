import 'dart:typed_data';
import 'package:file_saver/file_saver.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';

class DocumentAssets {
  const DocumentAssets({this.logo,this.stamp,this.signature});
  final pw.MemoryImage? logo,stamp,signature;
  static Future<DocumentAssets> fromSnapshot(Map company) async{
    final paths=Map<String,dynamic>.from(company['document_assets'] as Map? ?? {});
    final storage=Supabase.instance.client.storage.from('erp-company-assets');
    Future<pw.MemoryImage?> image(String slot) async{
      final path=paths[slot] as String?;
      if(path==null)return null;
      return pw.MemoryImage(await storage.download(path));
    }
    return DocumentAssets(logo:await image('logo'),stamp:await image('stamp'),signature:await image('signature'));
  }
  pw.Widget signatureBlock()=>pw.Row(mainAxisAlignment:pw.MainAxisAlignment.start,children:[
    if(signature!=null)pw.Image(signature!,width:100,height:45,fit:pw.BoxFit.contain),
    if(stamp!=null)pw.Image(stamp!,width:75,height:75,fit:pw.BoxFit.contain),
    if(signature==null&&stamp==null)pw.SizedBox(height:42),
  ]);
}
bool isPdfBytes(Uint8List bytes)=>bytes.length>=5&&bytes[0]==37&&bytes[1]==80&&bytes[2]==68&&bytes[3]==70&&bytes[4]==45;

// Preserves the first successfully exported client-rendered copy. Storage policy
// prohibits authenticated replacement/deletion. It is not a server attestation.
Future<void> exportArchivedPdf(Map row,String kind,String number,Future<Uint8List> Function() render) async{
  final storage=Supabase.instance.client.storage.from('erp-issued-pdfs');
  final folder='${row['company_id']}/$kind',file='${row['id']}.pdf',path='$folder/$file';
  final existing=await storage.list(path:folder,searchOptions:SearchOptions(search:file,limit:100));
  Uint8List bytes;
  if(existing.any((f)=>f.name==file&&f.id!=null)){
    bytes=await storage.download(path);
  }else{
    final generated=await render();
    if(!isPdfBytes(generated)||generated.length>15728640)throw StateError('Invalid archive PDF');
    try{
      await storage.uploadBinary(path,generated,fileOptions:const FileOptions(contentType:'application/pdf',upsert:false,cacheControl:'0'));
    }catch(_){
      // A simultaneous export or lost response may already have created it.
      // Download must succeed before we present an archived copy.
    }
    bytes=await storage.download(path);
  }
  if(!isPdfBytes(bytes))throw StateError('Archived PDF invalid');
  await FileSaver.instance.saveFile(name:number,bytes:bytes,fileExtension:'pdf',mimeType:MimeType.custom,customMimeType:'application/pdf');
}
