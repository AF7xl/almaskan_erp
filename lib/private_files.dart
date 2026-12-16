import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'pdf_export_dialog.dart';
import 'record_actions.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';
import 'private_document_viewer.dart';

const projectFilesBucket = 'erp-project-files';
const expenseFilesBucket = 'erp-expense-files';
const companyAssetsBucket = 'erp-company-assets';
const _types = {'pdf':'application/pdf','png':'image/png','jpg':'image/jpeg','jpeg':'image/jpeg'};
const companyAssetExtensions = ['png','jpg','jpeg','webp'];
const companyAssetMaxBytes = 2097152;
const assetSlots = {'logo':'Logo','stamp':'Company stamp','signature':'Authorized signature'};

String _uuid() {
  final r=Random.secure();
  final b=List<int>.generate(16,(_)=>r.nextInt(256));
  b[6]=(b[6]&15)|64;
  b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}

String projectFileName(String original,String id) {
  final dot=original.lastIndexOf('.');
  if(dot<=0)throw const FormatException('File extension required.');
  final ext=original.substring(dot+1).toLowerCase();
  if(!_types.containsKey(ext))throw const FormatException('Only PDF, PNG or JPEG files are allowed.');
  var base=original.substring(0,dot).replaceAll(RegExp(r'[^A-Za-z0-9_.-]'),'_');
  if(base.length>120)base=base.substring(0,120);
  if(base.isEmpty)base='document';
  return '${id}_$base.$ext';
}

bool validFileHeader(Uint8List bytes,String extension) {
  bool starts(List<int> prefix)=>bytes.length>=prefix.length&&List.generate(prefix.length,(i)=>bytes[i]==prefix[i]).every((v)=>v);
  return switch(extension){
    'pdf'=>starts([37,80,68,70,45]),
    'png'=>starts([137,80,78,71,13,10,26,10]),
    'jpg'||'jpeg'=>starts([255,216,255]),
    'webp'=>bytes.length>=12&&starts([82,73,70,70])&&bytes[8]==87&&bytes[9]==69&&bytes[10]==66&&bytes[11]==80,
    _=>false,
  };
}

/// Check dimensions before decoding to avoid allocating huge image surfaces.
/// This is client-side validation, not a malware scanner or server trust boundary.
bool boundedImageDimensions(int width,int height)=>width>0&&height>0&&width<=8192&&height<=8192&&width*height<=16000000;

Future<bool> validPrivateFileContent(Uint8List bytes,String extension,{required int maxBytes}) async{
  if(bytes.isEmpty||bytes.length>maxBytes||!validFileHeader(bytes,extension))return false;
  if(extension=='pdf'){
    // Require a plausible end marker. Full PDF parsing remains the viewer's job.
    final tail=String.fromCharCodes(bytes.skip(bytes.length>2048?bytes.length-2048:0));
    return tail.contains('%%EOF');
  }
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try{
    buffer=await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor=await ui.ImageDescriptor.encoded(buffer);
    if(!boundedImageDimensions(descriptor.width,descriptor.height))return false;
    codec=await descriptor.instantiateCodec();
    if(codec.frameCount!=1)return false;
    final frame=await codec.getNextFrame();
    frame.image.dispose();
    return true;
  }catch(_){return false;}
  finally{codec?.dispose();descriptor?.dispose();buffer?.dispose();}
}

/// Decode and normalize a single company branding image to a PNG. Keep the
/// existing storage format, size limit and versioned document references.
/// This client-side check is not a substitute for server-side access control.
Future<Uint8List> normalizeCompanyAsset(Uint8List bytes,String extension) async{
  final ext=extension.toLowerCase();
  if(!companyAssetExtensions.contains(ext)){
    throw const FormatException('Choose a PNG, JPG, JPEG or WebP image.');
  }
  if(bytes.isEmpty){
    throw const FormatException('This image is empty. Choose another image.');
  }
  if(bytes.length>companyAssetMaxBytes){
    throw const FormatException('This image is larger than 2 MB. Choose a smaller image.');
  }
  if(!validFileHeader(bytes,ext)){
    throw const FormatException('The image does not match its file format. Choose the original PNG, JPG, JPEG or WebP file.');
  }
  // Extended WebP declares animation in its VP8X flags. Reject it even
  // on platforms whose decoder might expose only a single frame.
  if(ext=='webp'&&bytes.length>=21&&
      bytes[12]==86&&bytes[13]==80&&bytes[14]==56&&bytes[15]==88&&
      (bytes[20]&2)!=0){
    throw const FormatException('Animated images are not supported. Choose a still image.');
  }
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try{
    buffer=await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor=await ui.ImageDescriptor.encoded(buffer);
    if(!boundedImageDimensions(descriptor.width,descriptor.height)){
      throw const FormatException('This image has very large dimensions. Resize it before uploading.');
    }
    codec=await descriptor.instantiateCodec();
    if(codec.frameCount!=1){
      throw const FormatException('Animated images are not supported. Choose a still image.');
    }
    image=(await codec.getNextFrame()).image;
    final encoded=await image.toByteData(format:ui.ImageByteFormat.png);
    if(encoded==null||encoded.lengthInBytes==0){
      throw const FormatException('We couldn’t prepare this image. Choose another image.');
    }
    if(encoded.lengthInBytes>companyAssetMaxBytes){
      throw const FormatException('The image exceeds 2 MB after conversion to PNG. Resize it and try again.');
    }
    final png=encoded.buffer.asUint8List(encoded.offsetInBytes,encoded.lengthInBytes);
    if(!validFileHeader(png,'png')){
      throw const FormatException('We couldn’t prepare this image. Choose another image.');
    }
    return png;
  }on FormatException{
    rethrow;
  }catch(_){
    throw const FormatException('We couldn’t open this image. It may be damaged. Choose another image.');
  }finally{
    image?.dispose();codec?.dispose();descriptor?.dispose();buffer?.dispose();
  }
}

/// Deletion is deliberately limited to ordinary project attachments.
bool canDeletePrivateFile({String? projectId,String? expenseId})=>projectId!=null&&expenseId==null;

Future<bool> confirmProjectFileDeletion(BuildContext context,String name) async =>
  await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
    title:const Text('Delete file?'),
    content:Text('Permanently delete "$name" from this project? This cannot be undone.'),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
      FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:()=>Navigator.pop(context,true),child:const Text('Delete permanently')),
    ],
  ))??false;

class PrivateFilesPanel extends StatefulWidget {
  const PrivateFilesPanel({super.key,required this.companyId,this.projectId,this.expenseId}) : assert(projectId == null || expenseId == null);
  final int companyId;
  final String? projectId, expenseId;
  @override
  State<PrivateFilesPanel> createState()=>_PrivateFilesPanelState();
}

class _PrivateFilesPanelState extends State<PrivateFilesPanel> {
  final client=Supabase.instance.client;
  bool loading=true,busy=false,failed=false,ready=false;
  String? message;
  List<String> names=[];
  Map<String,String> currentAssets={};
  bool get assets=>widget.projectId==null&&widget.expenseId==null;
  String get folder=>assets?'${widget.companyId}':'${widget.companyId}/${widget.expenseId??widget.projectId}';
  String get bucket=>assets?companyAssetsBucket:widget.expenseId!=null?expenseFilesBucket:projectFilesBucket;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async {
    if(!mounted)return;
    setState((){loading=true;ready=false;});
    try{
      if(assets){
        final response=await client.rpc('erp_current_document_assets',params:{'p_company':widget.companyId});
        if(response==null)throw StateError('Asset access unavailable');
        if(mounted)setState((){currentAssets=Map<String,String>.from(response as Map);loading=false;failed=false;ready=true;});
        return;
      }
      final list=<String>[];
      for(var offset=0;;offset+=100){
        final page=await client.storage.from(bucket).list(path:folder,searchOptions:SearchOptions(limit:100,offset:offset));
        list.addAll(page.where((f)=>f.id!=null).map((f)=>f.name));
        if(page.length<100)break;
      }
      if(!mounted)return;
      list.sort();
      setState((){names=list;loading=false;ready=true;failed=false;});
    }catch(_){
      if(mounted)setState((){loading=false;failed=true;message='Could not load private files. Retry.';});
    }
  }
  Future<void> upload([String? slot]) async {
    if(busy)return;
    setState((){busy=true;message=null;});
    try{
      final picked=await FilePicker.platform.pickFiles(type:FileType.custom,
        allowedExtensions:assets?companyAssetExtensions:['pdf','png','jpg','jpeg'],withData:true);
      if(picked==null||!mounted)return;
      final file=picked.files.single;
      final bytes=file.bytes;
      final maxBytes=assets?companyAssetMaxBytes:6291456;
      if(bytes==null||bytes.isEmpty){
        throw const FormatException('This file is empty or could not be read. Choose another file.');
      }
      if(bytes.length>maxBytes){
        throw FormatException('This file is larger than ${assets?2:6} MB. Choose a smaller file.');
      }
      final ext=file.extension?.toLowerCase()??'';
      late final Uint8List uploadBytes;
      late final String mimeType;
      if(assets){
        if(!assetSlots.containsKey(slot)){
          throw const FormatException('Choose the logo, stamp or signature to upload.');
        }
        uploadBytes=await normalizeCompanyAsset(bytes,ext);
        mimeType='image/png';
      }else{
        if(!_types.containsKey(ext)){
          throw const FormatException('Choose a PDF, PNG or JPEG document.');
        }
        if(!validFileHeader(bytes,ext)){
          throw const FormatException('The file does not match its file format.');
        }
        if(!await validPrivateFileContent(bytes,ext,maxBytes:maxBytes)){
          throw const FormatException('We couldn’t open this document. It may be damaged or exceed the supported image dimensions.');
        }
        uploadBytes=bytes;
        mimeType=_types[ext]!;
      }
      if(!mounted)return;
      final name=assets?'$slot/${_uuid()}.png':projectFileName(file.name,_uuid());
      await client.storage.from(bucket).uploadBinary('$folder/$name',uploadBytes,fileOptions:FileOptions(contentType:mimeType,upsert:false,cacheControl:'0'));
      if(!mounted)return;
      setState((){failed=false;message='File uploaded.';});
      actionFeedback(context,'File uploaded successfully.');
      await load();
    }on FormatException catch(e){
      if(mounted)setState((){failed=true;message=e.message;});
    }catch(_){
      if(mounted){setState((){failed=true;message='Upload could not be confirmed. Refresh before trying again.';});await load();}
    }finally{if(mounted)setState(()=>busy=false);}
  }
  String displayName(String name)=>!assets&&name.length>37?name.substring(37):name;
  Future<void> view(String name) async {
    if(busy)return;
    setState((){busy=true;message=null;});
    try{
      final file=assets?'${name.split('/')[1]}.png':displayName(name);
      final ext=file.split('.').last.toLowerCase();
      final bytes=await client.storage.from(bucket).download(assets?name:'$folder/$name');
      if(!mounted)return;
      if(!await validPrivateFileContent(bytes,ext,maxBytes:assets?2097152:6291456)){
        throw const FormatException('Invalid or unsupported document.');
      }
      if(!mounted)return;
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>PrivateDocumentViewer(
        name:file,extension:ext,bytes:bytes,mimeType:_types[ext]!,
      )));
    }catch(_){
      if(mounted)setState((){failed=true;message='Could not preview this file. Check access or try Download.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> deleteFile(String name) async {
    if(busy||!ready||!canDeletePrivateFile(projectId:widget.projectId,expenseId:widget.expenseId)||!names.contains(name))return;
    setState((){busy=true;message=null;});
    try{
      if(!await confirmProjectFileDeletion(context,displayName(name))||!mounted)return;
      // Use Storage API to remove the object bytes as well as its metadata.
      // An empty response (including a denied operation) is not success.
      final removed=await client.storage.from(projectFilesBucket).remove(['$folder/$name']);
      if(removed.isEmpty)throw StateError('Deletion not confirmed');
      if(!mounted)return;
      await load();
      if(!mounted)return;
      if(!ready||names.contains(name))throw StateError('Deletion not confirmed');
      setState((){failed=false;message='File deleted.';});
      actionFeedback(context,'File deleted successfully.');
    }catch(_){
      if(mounted){
        await load();
        if(mounted)setState((){failed=true;message='Could not confirm file deletion. Refresh and check the file list before retrying.';});
      }
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> download(String name) async {
    if(busy)return;
    setState((){busy=true;message=null;});
    try{
      final bytes=await client.storage.from(bucket).download(assets?name:'$folder/$name');
      if(!mounted)return;
      final file=assets?'${name.split('/')[1]}.png':displayName(name);
      final dot=file.lastIndexOf('.');
      final ext=file.substring(dot+1).toLowerCase();
      if(!await validPrivateFileContent(bytes,ext,maxBytes:assets?2097152:6291456))throw const FormatException('Invalid or unsupported file.');
      if(!mounted)return;
      await showFileExport(context,file,bytes,extension:ext,mimeType:_types[ext]??'application/octet-stream');
    }catch(_){
      if(mounted)setState((){failed=true;message='Could not download this file.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> confirmAsset(String slot) async {
    if(currentAssets.containsKey(slot)){
      final replace=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
        title:Text('Replace ${assetSlots[slot]}?'),
        content:const Text('A new version will be used on future issued documents. Previous versions will be retained.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Replace'))],
      ));
      if(replace!=true||!mounted)return;
    }
    await upload(slot);
  }
  Widget assetCard(MapEntry<String,String> slot){
    final uploaded=currentAssets.containsKey(slot.key);
    final icon=switch(slot.key){'logo'=>Icons.image_outlined,'stamp'=>Icons.approval_outlined,_=>Icons.draw_outlined};
    return Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(height:80,decoration:BoxDecoration(color:ErpStyle.canvas,borderRadius:BorderRadius.circular(10)),child:Icon(icon,size:34,color:ErpStyle.brand)),
      const SizedBox(height:16),Text(slot.value,style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:6),Text(uploaded?'Uploaded · current version':'Not uploaded',style:Theme.of(context).textTheme.bodySmall),
      const SizedBox(height:14),
      Wrap(spacing:8,runSpacing:8,children:[
        FilledButton.icon(onPressed:busy?null:()=>confirmAsset(slot.key),icon:const Icon(Icons.upload_file,size:18),label:Text(uploaded?'Replace':'Upload')),
        if(uploaded)OutlinedButton.icon(onPressed:busy?null:()=>view(currentAssets[slot.key]!),icon:const Icon(Icons.visibility_outlined,size:18),label:const Text('View')),
        if(uploaded)OutlinedButton.icon(onPressed:busy?null:()=>download(currentAssets[slot.key]!),icon:const Icon(Icons.download,size:18),label:const Text('Download')),
      ]),
    ]));
  }
  @override
  Widget build(BuildContext context)=>EditorPanel(
    title:assets?'Company document assets':widget.expenseId!=null?'Expense invoice attachments':'Drawings & documents',
    description:assets?'PNG, JPG, JPEG or WebP, up to 2 MB. Images are saved as PNG. Replacements apply to future documents; previous versions are retained.':'Private PDF, PNG and JPEG files, up to 6 MB each.',
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(spacing:10,runSpacing:10,children:[
        OutlinedButton.icon(onPressed:busy||loading?null:load,icon:const Icon(Icons.refresh),label:const Text('Refresh files')),
        if(!assets&&ready)FilledButton.icon(onPressed:busy||loading?null:()=>upload(),icon:const Icon(Icons.upload_file),label:const Text('Upload file')),
      ]),
      const SizedBox(height:16),
      if(message!=null)Padding(padding:const EdgeInsets.only(bottom:12),child:Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800))),
      if(loading||busy)const LinearProgressIndicator(),
      if(!loading&&ready)...[
        if(assets)LayoutBuilder(builder:(context,c){
          final columns=c.maxWidth>=960?3:c.maxWidth>=610?2:1;
          return Wrap(spacing:16,runSpacing:16,children:[
            for(final slot in assetSlots.entries)SizedBox(width:(c.maxWidth-16*(columns-1))/columns,child:assetCard(slot)),
          ]);
        })else...[
          if(names.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:24),child:Column(children:[Icon(Icons.folder_open_outlined,size:44,color:ErpStyle.muted),SizedBox(height:12),Text('No files uploaded.')])),
          for(final name in names)...[
            ListTile(contentPadding:EdgeInsets.zero,leading:Icon(name.toLowerCase().endsWith('.pdf')?Icons.picture_as_pdf_outlined:Icons.image_outlined,color:ErpStyle.brand),title:Text(displayName(name)),subtitle:Text(name.split('.').last.toUpperCase()),onTap:busy?null:()=>view(name),trailing:Row(mainAxisSize:MainAxisSize.min,children:[
              IconButton(tooltip:'View file',onPressed:busy?null:()=>view(name),icon:const Icon(Icons.visibility_outlined)),
              IconButton(tooltip:'Download file',onPressed:busy?null:()=>download(name),icon:const Icon(Icons.download)),
              if(canDeletePrivateFile(projectId:widget.projectId,expenseId:widget.expenseId))IconButton(tooltip:'Delete file',onPressed:busy?null:()=>deleteFile(name),color:Theme.of(context).colorScheme.error,icon:const Icon(Icons.delete_outline)),
            ])),
            const Divider(),
          ],
        ],
      ],
    ]),
  );
}
