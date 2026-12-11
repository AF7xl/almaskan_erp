import 'package:flutter/material.dart';

const standardDocumentUnits=['SQM','RM','NOS','L/S'];
String? normalizeDocumentUnit(String value){
  final unit=value.trim().toUpperCase();
  return RegExp(r'^[A-Z0-9][A-Z0-9 ./_-]{0,19}$').hasMatch(unit)?unit:null;
}
List<String> parseDocumentUnits(String value)=>value.split(',').map(normalizeDocumentUnit).whereType<String>().toSet().toList();
const documentDefaultFields='quotation_subject,quotation_notes,invoice_subject,invoice_notes,additional_units';

class DocumentUnitField extends StatelessWidget{
  const DocumentUnitField({super.key,required this.value,required this.units,required this.onChanged});
  final String value;
  final Iterable<String> units;
  final ValueChanged<String>? onChanged;
  static const _add='__add_unit__';
  @override
  Widget build(BuildContext context){
    final choices={...standardDocumentUnits,...units,value};
    return InputDecorator(decoration:const InputDecoration(labelText:'Unit'),child:DropdownButtonHideUnderline(child:DropdownButton<String>(
      value:value,isDense:true,isExpanded:true,
      items:[for(final u in choices)DropdownMenuItem(value:u,child:Text(u,overflow:TextOverflow.ellipsis)),const DropdownMenuItem(value:_add,child:Text('Add unit…',overflow:TextOverflow.ellipsis))],
      onChanged:onChanged==null?null:(selected)async{
        if(selected==null)return;
        if(selected!=_add){onChanged!(selected);return;}
        String input='';
        final result=await showDialog<String>(context:context,builder:(context)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
          title:const Text('Add unit'),
          content:TextField(autofocus:true,maxLength:20,decoration:const InputDecoration(labelText:'Unit name',hintText:'PCS, SET, KG'),onChanged:(v)=>update(()=>input=v)),
          actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:normalizeDocumentUnit(input)==null?null:()=>Navigator.pop(context,normalizeDocumentUnit(input)),child:const Text('Add unit'))],
        )));
        if(context.mounted&&result!=null){onChanged!(result);}
      },
    )));
  }
}
