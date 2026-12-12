import 'dart:js_interop';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Browser-native viewer, fed with a short-lived local blob, never a public URL.
class PrivatePdfPreview extends StatefulWidget{
  const PrivatePdfPreview({super.key,required this.bytes});
  final Uint8List bytes;
  @override
  State<PrivatePdfPreview> createState()=>_PrivatePdfPreviewState();
}
class _PrivatePdfPreviewState extends State<PrivatePdfPreview>{
  late final url=web.URL.createObjectURL(web.Blob(<JSAny>[widget.bytes.toJS].toJS,web.BlobPropertyBag(type:'application/pdf')));
  @override
  void dispose(){web.URL.revokeObjectURL(url);super.dispose();}
  @override
  Widget build(BuildContext context)=>Column(children:[
    const Padding(padding:EdgeInsets.all(8),child:Text('Use the browser PDF controls to navigate and zoom. If your browser does not support PDF preview, use Download file.')),
    Expanded(child:HtmlElementView.fromTagName(tagName:'iframe',onElementCreated:(element){
      final frame=element as web.HTMLIFrameElement;
      frame.src=url;
      frame.title='Private PDF preview';
      frame.style.width='100%';
      frame.style.height='100%';
      frame.style.border='0';
      frame.referrerPolicy='no-referrer';
    })),
  ]);
}
