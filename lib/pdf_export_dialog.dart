import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'pdf_save_destination.dart' if (dart.library.js_interop) 'pdf_save_destination_web.dart' as destination;

typedef PdfDestinationSaver=Future<String?> Function(String name,Uint8List bytes);
String? exportFilename(String raw,String extension){
  var name=raw.trim();
  if(name.toLowerCase().endsWith('.$extension'))name=name.substring(0,name.length-extension.length-1).trim();
  if(name.isEmpty||name.length>180||name.endsWith('.')||RegExp(r'[<>:"/\\|?*\x00-\x1F]').hasMatch(name))return null;
  if(RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',caseSensitive:false).hasMatch(name))return null;
  return '$name.$extension';
}
String? pdfFilename(String raw)=>exportFilename(raw,'pdf');
String suggestedPdfFilename(String raw)=>suggestedExportFilename(raw,'pdf');

/// Local export name only: never change official document numbering or
/// server archive paths. Keep the document number first and trim long labels
/// to the same filename limit used by the Save As dialog.
String documentPdfFilename(String number,String? label){
  String clean(String input)=>input.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'),'_').replaceAll(RegExp(r'\s+'),' ').trim().replaceFirst(RegExp(r'[. ]+$'),'');
  final prefix=clean(number.replaceFirst(RegExp(r'\.pdf$',caseSensitive:false),''));
  final name=clean((label??'').toUpperCase());
  final base=prefix.isEmpty?'Document':prefix;
  final joined=name.isEmpty?base:'$base-$name';
  final limited=String.fromCharCodes(joined.runes.take(180)).replaceFirst(RegExp(r'[. ]+$'),'');
  // Windows counts UTF-16 units. Do not cut an astral character in half.
  var safe=limited;
  while(safe.length>180){safe=String.fromCharCodes(safe.runes.take(safe.runes.length-1));}
  safe=safe.replaceFirst(RegExp(r'[. ]+$'),'');
  return suggestedPdfFilename(safe);
}

/// Prefer the immutable project snapshot, otherwise use customer identity
/// for documents that span multiple projects, such as receipt vouchers.
String documentSnapshotLabel(Map row){
  final original=row['invoice_snapshot'];
  final source=original is Map?original:row;
  for(final key in ['project_snapshot','customer_snapshot']){
    final snapshot=source[key];
    if(snapshot is Map){
      final value=snapshot['name']?.toString().trim()??'';
      if(value.isNotEmpty)return value;
    }
  }
  return '';
}

String suggestedExportFilename(String raw,String extension){
  final clean=raw.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'),'_');
  return exportFilename(clean,extension)??'Document.$extension';
}
Future<void> showPdfExport(BuildContext context,String name,Uint8List bytes,{PdfDestinationSaver? saver,bool? folderPicker}) =>showFileExport(context,name,bytes,extension:'pdf',mimeType:'application/pdf',saver:saver,folderPicker:folderPicker);
Future<void> showFileExport(BuildContext context,String name,Uint8List bytes,{required String extension,required String mimeType,PdfDestinationSaver? saver,bool? folderPicker,PdfDestinationSaver? downloadSaver}) async{
  if(!context.mounted)return;
  final canChoose=folderPicker??destination.canChoosePdfDestination;
  final fallback=downloadSaver??(saver==null&&destination.canDownloadFile?((String n,Uint8List b)=>destination.downloadFile(n,b,mimeType:mimeType)):null);
  final result=await showDialog<({String name,bool downloaded})>(context:context,barrierDismissible:false,builder:(_)=>_PdfExportDialog(
    name:suggestedExportFilename(name,extension),bytes:bytes,saver:saver??((n,b)=>destination.savePdfDestination(n,b,extension:extension,mimeType:mimeType)),canChoose:canChoose,extension:extension,downloadSaver:fallback,
  ));
  if(!context.mounted)return;
  final label=extension=='xlsx'?'Excel':extension=='pdf'?'PDF':'File';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    behavior:SnackBarBehavior.floating,
    content:Row(children:[
      Icon(result==null?Icons.info_outline:result.downloaded?Icons.download_outlined:Icons.check_circle_outline,color:Colors.white),
      const SizedBox(width:10),
      Expanded(child:Text(result==null?'$label export cancelled.':result.downloaded?'Download requested: ${result.name}. Check your browser downloads.':'$label exported successfully: ${result.name}')),
    ]),
    duration:const Duration(seconds:5),
  ));
}
class _PdfExportDialog extends StatefulWidget{
  const _PdfExportDialog({required this.name,required this.bytes,required this.saver,required this.canChoose,required this.extension,required this.downloadSaver});
  final String name,extension;
  final Uint8List bytes;
  final PdfDestinationSaver saver;
  final PdfDestinationSaver? downloadSaver;
  final bool canChoose;
  @override
  State<_PdfExportDialog> createState()=>_PdfExportDialogState();
}
class _PdfExportDialogState extends State<_PdfExportDialog>{
  late final name=TextEditingController(text:widget.name);
  bool busy=false;
  String? error;
  @override
  void dispose(){name.dispose();super.dispose();}
  Future<void> save({bool download=false}) async{
    if(busy)return;
    final filename=exportFilename(name.text,widget.extension);
    if(filename==null){setState(()=>error='Enter a valid file name without folder separators.');return;}
    setState((){busy=true;error=null;});
    try{
      // No asynchronous work before opening the native/browser picker.
      final result=await (download?widget.downloadSaver!:widget.saver)(filename,widget.bytes);
      if(!mounted)return;
      if(result!=null){Navigator.pop(context,(name:result,downloaded:download||!widget.canChoose));}
      else {setState(()=>error='No destination selected. Choose a folder or cancel.');}
    }catch(_){if(mounted)setState(()=>error='${widget.extension=='pdf'?'PDF':'File'} could not be saved. ${widget.downloadSaver!=null?'Try Download instead or choose a permitted folder.':'Choose a permitted folder and try again.'}');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    icon:Icon(Icons.file_download_outlined,color:Theme.of(context).colorScheme.primary),
    title:Text('Export ${widget.extension=='xlsx'?'Excel':widget.extension=='pdf'?'PDF':'file'}'),
    scrollable:true,
    content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      TextField(controller:name,enabled:!busy,autofocus:true,decoration:const InputDecoration(labelText:'File name'),onSubmitted:(_)=>save()),
      const SizedBox(height:12),
      Text(widget.canChoose?'Choose Save As to select your own folder and confirm the file name.':'This browser downloads files to its configured download location. Enable Ask where to save each file in browser settings to choose a folder.'),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      if(busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
    ])),
    actions:[
      TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancel')),
      if(widget.canChoose&&widget.downloadSaver!=null) OutlinedButton(onPressed:busy?null:()=>save(download:true),child:const Text('Download instead')),
      FilledButton.icon(onPressed:busy?null:()=>save(),icon:const Icon(Icons.save_alt),label:Text(busy?'Saving…':widget.canChoose?'Save As':'Download ${widget.extension=='pdf'?'PDF':'file'}')),
    ],
  ));
}
