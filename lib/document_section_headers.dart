import 'package:flutter/material.dart';
import 'erp_theme.dart';

class DocumentSectionHeading{
  DocumentSectionHeading(this.before,this.text);
  int before;
  String text;
}
class DocumentSectionHeaders{
  DocumentSectionHeaders(Object? source){
    for(final h in source as List? ?? []){
      if(h is Map&&h['before'] is int&&h['text'] is String){
        headings.add(DocumentSectionHeading(h['before'] as int,h['text'] as String));
      }
    }
  }
  final headings=<DocumentSectionHeading>[];
  List<DocumentSectionHeading> at(int before)=>headings.where((h)=>h.before==before).toList();
  List<Map<String,dynamic>> get payload=>[for(final h in headings) {'before':h.before,'text':h.text}];
  void add(int before,String text,{DocumentSectionHeading? after}){
    final h=DocumentSectionHeading(before,text);
    if(after!=null){headings.insert(headings.indexOf(after)+1,h);return;}
    final i=headings.indexWhere((e)=>e.before>=before);
    headings.insert(i<0?headings.length:i,h);
  }
  void insertItem(int index,{DocumentSectionHeading? after}){
    final anchor=after==null?-1:headings.indexOf(after);
    for(var i=0;i<headings.length;i++){
      final h=headings[i];
      if(h.before>index||(h.before==index&&i>anchor))h.before++;
    }
  }
  void removeItem(int index){for(final h in headings){if(h.before>index)h.before--;}}
}
Future<String?> editDocumentHeading(BuildContext context,{String initial=''}) async{
  var value=initial;
  return showDialog<String>(context:context,builder:(context)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
    title:Text(initial.isEmpty?'Add header':'Edit header'),
    content:TextFormField(initialValue:initial,autofocus:true,maxLength:200,decoration:const InputDecoration(labelText:'Section header',hintText:'Ground Floor'),onChanged:(v)=>update(()=>value=v)),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:value.trim().isEmpty?null:()=>Navigator.pop(context,value.trim()),child:const Text('Save header')),
    ],
  )));
}
class InsertDocumentRowActions extends StatelessWidget{
  const InsertDocumentRowActions({super.key,this.onRow,this.onHeader});
  final VoidCallback? onRow,onHeader;
  @override
  Widget build(BuildContext context)=>Wrap(spacing:8,runSpacing:4,children:[
    TextButton.icon(onPressed:onRow,icon:const Icon(Icons.add,size:17),label:const Text('Add row')),
    TextButton.icon(onPressed:onHeader,icon:const Icon(Icons.title,size:17),label:const Text('Add header')),
  ]);
}
class DocumentHeadingRow extends StatelessWidget{
  const DocumentHeadingRow({super.key,required this.heading,this.onEdit,this.onRemove,this.onRow,this.onHeader});
  final DocumentSectionHeading heading;
  final VoidCallback? onEdit,onRemove,onRow,onHeader;
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),decoration:BoxDecoration(color:const Color(0xFFF5EAED),borderRadius:BorderRadius.circular(8)),child:Row(children:[
      Expanded(child:Text(heading.text,style:const TextStyle(fontWeight:FontWeight.w800,color:ErpStyle.brand))),
      IconButton(tooltip:'Edit header',onPressed:onEdit,icon:const Icon(Icons.edit_outlined,size:18)),
      IconButton(tooltip:'Remove header',onPressed:onRemove,icon:const Icon(Icons.delete_outline,size:18)),
    ])),
    InsertDocumentRowActions(onRow:onRow,onHeader:onHeader),
  ]);
}
