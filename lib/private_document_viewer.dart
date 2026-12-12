import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'pdf_export_dialog.dart';
import 'private_pdf_preview_native.dart' if (dart.library.js_interop) 'private_pdf_preview_web.dart' as pdf;

class PrivateDocumentViewer extends StatelessWidget{
  const PrivateDocumentViewer({super.key,required this.name,required this.extension,required this.bytes,required this.mimeType});
  final String name,extension,mimeType;
  final Uint8List bytes;
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(name,overflow:TextOverflow.ellipsis),actions:[
      IconButton(tooltip:'Download file',onPressed:()=>showFileExport(context,name,bytes,extension:extension,mimeType:mimeType),icon:const Icon(Icons.download_outlined)),
      const SizedBox(width:8),
    ]),
    body:extension=='pdf'?pdf.PrivatePdfPreview(bytes:bytes):PrivateImagePreview(bytes:bytes),
  );
}

/// The bytes stay in the authenticated client's memory; do not persist previews.
class PrivateImagePreview extends StatefulWidget{
  const PrivateImagePreview({super.key,required this.bytes});
  final Uint8List bytes;
  @override
  State<PrivateImagePreview> createState()=>_PrivateImagePreviewState();
}
class _PrivateImagePreviewState extends State<PrivateImagePreview>{
  late final image=MemoryImage(widget.bytes);
  final transform=TransformationController();
  @override
  void dispose(){image.evict();transform.dispose();super.dispose();}
  void zoom(double factor){
    final scale=transform.value.getMaxScaleOnAxis();
    final next=(scale*factor).clamp(1.0,8.0).toDouble();
    transform.value=Matrix4.diagonal3Values(next,next,1);
  }
  @override
  Widget build(BuildContext context)=>Column(children:[
    Row(mainAxisAlignment:MainAxisAlignment.center,children:[
      IconButton(tooltip:'Zoom out',onPressed:()=>zoom(.8),icon:const Icon(Icons.zoom_out)),
      IconButton(tooltip:'Fit to window',onPressed:()=>transform.value=Matrix4.identity(),icon:const Icon(Icons.fit_screen)),
      IconButton(tooltip:'Zoom in',onPressed:()=>zoom(1.25),icon:const Icon(Icons.zoom_in)),
    ]),
    Expanded(child:ColoredBox(color:Theme.of(context).colorScheme.surfaceContainerHighest,child:InteractiveViewer(
      transformationController:transform,minScale:1,maxScale:8,
      child:SizedBox.expand(child:Image(image:image,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Center(child:Text('This image could not be opened. Use Download file.')))),
    ))),
  ]);
}
