import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'pdf_save_destination.dart' if (dart.library.js_interop) 'pdf_save_destination_web.dart' as destination;

typedef PdfDestinationSaver=Future<String?> Function(String name,Uint8List bytes);
String? pdfFilename(String raw){
  var name=raw.trim();
  if(name.toLowerCase().endsWith('.pdf'))name=name.substring(0,name.length-4).trim();
  if(name.isEmpty||name.length>180||name.endsWith('.')||RegExp(r'[<>:"/\\|?*\x00-\x1F]').hasMatch(name))return null;
  if(RegExp(r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)',caseSensitive:false).hasMatch(name))return null;
  return '$name.pdf';
}
String suggestedPdfFilename(String raw){
  final clean=raw.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'),'_');
  return pdfFilename(clean)??'Document.pdf';
}
Future<void> showPdfExport(BuildContext context,String name,Uint8List bytes,{PdfDestinationSaver? saver,bool? folderPicker}) async{
  if(!context.mounted)return;
  final canChoose=folderPicker??destination.canChoosePdfDestination;
  final result=await showDialog<String>(context:context,barrierDismissible:false,builder:(_)=>_PdfExportDialog(
    name:suggestedPdfFilename(name),bytes:bytes,saver:saver??destination.savePdfDestination,canChoose:canChoose,
  ));
  if(!context.mounted)return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    behavior:SnackBarBehavior.floating,
    content:Row(children:[
      Icon(result==null?Icons.info_outline:canChoose?Icons.check_circle_outline:Icons.download_outlined,color:Colors.white),
      const SizedBox(width:10),
      Expanded(child:Text(result==null?'PDF export cancelled.':canChoose?'PDF exported successfully: $result':'Download requested: $result. Check your browser downloads.')),
    ]),
    duration:const Duration(seconds:5),
  ));
}
class _PdfExportDialog extends StatefulWidget{
  const _PdfExportDialog({required this.name,required this.bytes,required this.saver,required this.canChoose});
  final String name;
  final Uint8List bytes;
  final PdfDestinationSaver saver;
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
  Future<void> save() async{
    if(busy)return;
    final filename=pdfFilename(name.text);
    if(filename==null){setState(()=>error='Enter a valid file name without folder separators.');return;}
    setState((){busy=true;error=null;});
    try{
      // No asynchronous work before opening the native/browser picker.
      final result=await widget.saver(filename,widget.bytes);
      if(!mounted)return;
      if(result!=null){Navigator.pop(context,result);}
      else {setState(()=>error='No destination selected. Choose a folder or cancel.');}
    }catch(_){if(mounted)setState(()=>error='PDF could not be saved. Choose a permitted folder and try again.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:const Text('Export PDF'),
    content:SizedBox(width:440,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      TextField(controller:name,enabled:!busy,autofocus:true,decoration:const InputDecoration(labelText:'File name'),onSubmitted:(_)=>save()),
      const SizedBox(height:12),
      Text(widget.canChoose?'Choose Save As to select your own folder and confirm the file name.':'This browser downloads files to its configured download location. Enable Ask where to save each file in browser settings to choose a folder.'),
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      if(busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
    ])),
    actions:[
      TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton.icon(onPressed:busy?null:save,icon:const Icon(Icons.save_alt),label:Text(busy?'Saving…':widget.canChoose?'Save As':'Download PDF')),
    ],
  ));
}
