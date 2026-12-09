import 'dart:math';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const projectFilesBucket = 'erp-project-files';
const expenseFilesBucket = 'erp-expense-files';
const companyAssetsBucket = 'erp-company-assets';
const _types = {'pdf':'application/pdf','png':'image/png','jpg':'image/jpeg','jpeg':'image/jpeg'};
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
    _=>false,
  };
}

class PrivateFilesPanel extends StatefulWidget {
  const PrivateFilesPanel({super.key,required this.companyId,this.projectId,this.expenseId}) : assert(projectId == null || expenseId == null);
  final int companyId;
  final String? projectId, expenseId;
  @override
  State<PrivateFilesPanel> createState()=>_PrivateFilesPanelState();
}

class _PrivateFilesPanelState extends State<PrivateFilesPanel> {
  final client=Supabase.instance.client;
  bool loading=true,busy=false,failed=false;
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
    setState(()=>loading=true);
    try{
      if(assets){
        final response=await client.rpc('erp_current_document_assets',params:{'p_company':widget.companyId});
        if(response==null)throw StateError('Asset access unavailable');
        if(mounted)setState((){currentAssets=Map<String,String>.from(response as Map);loading=false;failed=false;});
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
      setState((){names=list;loading=false;});
    }catch(_){
      if(mounted)setState((){loading=false;failed=true;message='Could not load private files. Retry.';});
    }
  }
  Future<void> upload([String? slot]) async {
    if(busy)return;
    setState((){busy=true;message=null;});
    try{
      final picked=await FilePicker.platform.pickFiles(type:FileType.custom,
        allowedExtensions:assets?['png']:['pdf','png','jpg','jpeg'],withData:true);
      if(picked==null||!mounted)return;
      final file=picked.files.single;
      final bytes=file.bytes;
      final maxBytes=assets?2097152:6291456;
      if(bytes==null||bytes.isEmpty||bytes.length>maxBytes)throw FormatException('Select a non-empty file under ${assets?2:6} MB.');
      final ext=file.extension?.toLowerCase()??'';
      if(assets&&ext!='png'||!_types.containsKey(ext)||!validFileHeader(bytes,ext))throw const FormatException('File content does not match an allowed file type.');
      final name=assets?'$slot/${_uuid()}.png':projectFileName(file.name,_uuid());
      await client.storage.from(bucket).uploadBinary('$folder/$name',bytes,fileOptions:FileOptions(contentType:_types[ext],upsert:false,cacheControl:'0'));
      if(!mounted)return;
      setState((){failed=false;message='File uploaded.';});
      await load();
    }on FormatException catch(e){
      if(mounted)setState((){failed=true;message=e.message;});
    }catch(_){
      if(mounted){setState((){failed=true;message='Upload could not be confirmed. Refresh before trying again.';});await load();}
    }finally{if(mounted)setState(()=>busy=false);}
  }
  String displayName(String name)=>!assets&&name.length>37?name.substring(37):name;
  Future<void> download(String name) async {
    if(busy)return;
    setState((){busy=true;message=null;});
    try{
      final bytes=await client.storage.from(bucket).download(assets?name:'$folder/$name');
      if(!mounted)return;
      final file=assets?'${name.split('/')[1]}.png':displayName(name);
      final dot=file.lastIndexOf('.');
      final ext=file.substring(dot+1);
      await FileSaver.instance.saveFile(name:file.substring(0,dot),bytes:bytes,fileExtension:ext,mimeType:MimeType.custom,customMimeType:_types[ext]??'application/octet-stream');
      if(mounted)setState((){failed=false;message='Download requested.';});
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
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
      Text(assets?'Company document assets':widget.expenseId!=null?'Expense invoice attachments':'Drawings & documents',style:Theme.of(context).textTheme.titleLarge),
      IconButton(onPressed:busy||loading?null:load,icon:const Icon(Icons.refresh),tooltip:'Refresh files'),
    ]),
    Text(assets?'PNG only, up to 2 MB per asset.':'Private PDF, PNG and JPEG files, up to 6 MB each.'),
    const SizedBox(height:8),
    if(message!=null)Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800)),
    if(loading||busy)const LinearProgressIndicator(),
    if(!loading)...[
      if(assets)
        for(final slot in assetSlots.entries) ListTile(
          contentPadding:EdgeInsets.zero,
          title:Text(slot.value),subtitle:Text(currentAssets.containsKey(slot.key)?'Uploaded':'Not uploaded'),
          trailing:Wrap(children:[
            if(names.contains('${slot.key}.png'))IconButton(tooltip:'Download',onPressed:busy?null:()=>download(currentAssets[slot.key]!),icon:const Icon(Icons.download)),
            IconButton(tooltip:'Upload or replace',onPressed:busy?null:()=>confirmAsset(slot.key),icon:const Icon(Icons.upload_file)),
          ]),
        )
      else ...[
        FilledButton.icon(onPressed:busy?null:()=>upload(),icon:const Icon(Icons.upload_file),label:const Text('Upload file')),
        if(names.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('No files uploaded.')),
        for(final name in names)ListTile(
          contentPadding:EdgeInsets.zero,leading:const Icon(Icons.description_outlined),
          title:Text(displayName(name)),trailing:IconButton(tooltip:'Download file',onPressed:busy?null:()=>download(name),icon:const Icon(Icons.download)),
        ),
      ],
    ],
  ])));
}
