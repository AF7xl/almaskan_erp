import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'pdf_export_dialog.dart';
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
  pw.Widget signatureBlock({bool compact=false})=>pw.Row(mainAxisAlignment:pw.MainAxisAlignment.start,children:[
    if(signature!=null)pw.Image(signature!,width:compact?80:100,height:compact?36:45,fit:pw.BoxFit.contain),
    if(stamp!=null)pw.Image(stamp!,width:compact?60:75,height:compact?60:75,fit:pw.BoxFit.contain),
    if(signature==null&&stamp==null)pw.SizedBox(height:compact?30:42),
  ]);
}
bool isPdfBytes(Uint8List bytes)=>bytes.length>=5&&bytes[0]==37&&bytes[1]==80&&bytes[2]==68&&bytes[3]==70&&bytes[4]==45;

// Preserves the first successfully exported client-rendered copy. Storage policy
// prohibits authenticated replacement/deletion. It is not a server attestation.
Future<void> exportArchivedPdf(BuildContext context,Map row,String kind,String number,Future<Uint8List> Function() render,{bool allowUpdatedLayout=false}) async{
  final storage=Supabase.instance.client.storage.from('erp-issued-pdfs');
  final folder='${row['company_id']}/$kind',file='${row['id']}.pdf',path='$folder/$file';
  final existing=await storage.list(path:folder,searchOptions:SearchOptions(search:file,limit:100));
  Uint8List bytes;
  if(existing.any((f)=>f.name==file&&f.id!=null)){
    if(allowUpdatedLayout){
      if(!context.mounted)return;
      final updated=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
        title:const Text('Export PDF'),
        content:const Text('Choose the current document format or the original archived PDF. The original archived file will not be changed.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
          OutlinedButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Original archived PDF')),
          FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Updated layout')),
        ],
      ));
      if(updated==null||!context.mounted)return;
      if(updated){
        final generated=await render();
        if(!isPdfBytes(generated)||generated.length>15728640)throw StateError('Invalid PDF');
        if(!context.mounted)return;
        await showPdfExport(context,'$number-updated-layout',generated);
        return;
      }
    }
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
  if(!context.mounted)return;
  await showPdfExport(context,number,bytes);
}
