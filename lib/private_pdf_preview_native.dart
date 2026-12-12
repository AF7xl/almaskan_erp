import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'private_document_viewer.dart' show PrivateImagePreview;

const privatePdfChannel=MethodChannel('almaskan_erp/private_pdf_preview');
class PrivatePdfPreview extends StatefulWidget{
  const PrivatePdfPreview({super.key,required this.bytes});
  final Uint8List bytes;
  @override
  State<PrivatePdfPreview> createState()=>_PrivatePdfPreviewState();
}
class _PrivatePdfPreviewState extends State<PrivatePdfPreview>{
  int page=0,count=0,detail=2400;
  Uint8List? image;
  bool busy=true;
  String? error;
  @override
  void initState(){super.initState();render(0);}
  Future<void> render(int index) async{
    if(defaultTargetPlatform!=TargetPlatform.windows){
      setState((){busy=false;error='PDF preview is available on Windows and supported browsers. Use Download file.';});return;
    }
    setState((){busy=true;error=null;});
    try{
      final request=await privatePdfChannel.invokeMethod<int>('start',{'bytes':widget.bytes,'page':index,'detail':detail});
      if(request==null)throw StateError('Preview unavailable');
      Map<Object?,Object?>? result;
      while(mounted&&result==null){
        await Future<void>.delayed(const Duration(milliseconds:120));
        if(!mounted)return;
        result=await privatePdfChannel.invokeMapMethod<Object?,Object?>('poll',request);
      }
      if(!mounted)return;
      if(result==null||result['image'] is! Uint8List||result['count'] is! int)throw StateError('Invalid preview');
      setState((){image=result!['image'] as Uint8List;count=result['count'] as int;page=index;busy=false;});
    }catch(_){
      if(mounted)setState((){busy=false;error='Could not render this PDF page. Try again or use Download file.';});
    }
  }
  @override
  Widget build(BuildContext context)=>Column(children:[
    Wrap(alignment:WrapAlignment.center,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,children:[
      IconButton(tooltip:'Previous page',onPressed:busy||page<=0?null:()=>render(page-1),icon:const Icon(Icons.chevron_left)),
      Text(count==0?'PDF preview':'Page ${page+1} of $count'),
      IconButton(tooltip:'Next page',onPressed:busy||page+1>=count?null:()=>render(page+1),icon:const Icon(Icons.chevron_right)),
      DropdownButton<int>(value:detail,items:const [DropdownMenuItem(value:1200,child:Text('Standard')),DropdownMenuItem(value:2400,child:Text('High detail')),DropdownMenuItem(value:3600,child:Text('Drawing detail'))],onChanged:busy?null:(v){if(v!=null){setState(()=>detail=v);render(page);}}),
    ]),
    if(busy)const LinearProgressIndicator(),
    if(error!=null)Padding(padding:const EdgeInsets.all(12),child:Wrap(alignment:WrapAlignment.center,crossAxisAlignment:WrapCrossAlignment.center,children:[Text(error!),TextButton(onPressed:busy?null:()=>render(page),child:const Text('Retry'))])),
    Expanded(child:image==null?Center(child:busy?const CircularProgressIndicator():const Icon(Icons.picture_as_pdf_outlined,size:48)):PrivateImagePreview(key:ObjectKey(image),bytes:image!)),
  ]);
}
