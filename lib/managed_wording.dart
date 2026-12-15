import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'document_editor_shell.dart';

typedef WordingOption=Map<String,dynamic>;
const wordingCategories={
  'quotation_subject':'Quotation subjects','quotation_notes':'Quotation notes','quotation_terms':'Quotation terms & conditions',
  'invoice_subject':'Invoice subjects','invoice_notes':'Invoice notes','tax_subject':'Tax invoice billing descriptions','tax_notes':'Tax invoice notes',
};
int wordingLimit(String kind)=>kind.endsWith('_subject')?250:5000;
Future<List<WordingOption>> loadManagedWording(int companyId) async{
  final result=<WordingOption>[];
  for(var offset=0;;offset+=200){
    final page=await Supabase.instance.client.from('erp_document_wording_options').select().eq('company_id',companyId).order('created_at').order('id').range(offset,offset+199);
    result.addAll(page);if(page.length<200)break;
  }
  return result;
}
List<String> managedWords(List<WordingOption> rows,String kind)=>[for(final r in rows)if(r['kind']==kind)r['value'].toString()];

class ManagedWordingPanel extends StatefulWidget{
  const ManagedWordingPanel({super.key,required this.companyId,required this.enabled,required this.defaults,required this.onDefaultChanged});
  final int companyId;
  final bool enabled;
  final Map<String,TextEditingController> defaults;
  final VoidCallback onDefaultChanged;
  @override
  State<ManagedWordingPanel> createState()=>_ManagedWordingPanelState();
}
class _ManagedWordingPanelState extends State<ManagedWordingPanel>{
  List<WordingOption> rows=[];
  bool busy=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    setState((){busy=true;error=null;});
    try{final result=await loadManagedWording(widget.companyId);if(mounted)setState((){rows=result;busy=false;});}
    catch(_){if(mounted)setState((){busy=false;error='Saved wording library unavailable. Refresh to retry.';});}
  }
  Future<void> edit(String kind,[WordingOption? row]) async{
    var value=row?['value']?.toString()??'';
    final text=await showDialog<String>(context:context,builder:(context)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
      title:Text(row==null?'Add wording':'Edit wording'),
      content:SizedBox(width:560,child:TextFormField(initialValue:value,autofocus:true,maxLength:wordingLimit(kind),maxLines:kind.endsWith('_subject')?2:6,
        decoration:InputDecoration(labelText:wordingCategories[kind]),onChanged:(v)=>update(()=>value=v))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:value.trim().isEmpty?null:()=>Navigator.pop(context,value.trim()),child:const Text('Save'))],
    )));
    if(text==null||!mounted||busy||!widget.enabled)return;
    setState((){busy=true;error=null;});
    try{
      final table=Supabase.instance.client.from('erp_document_wording_options');
      if(row==null){await table.insert({'company_id':widget.companyId,'kind':kind,'value':text}).select('id').single();}
      else{await table.update({'value':text}).eq('company_id',widget.companyId).eq('id',row['id']).eq('value',row['value']).select('id').single();}
      if(mounted)await load();
    }catch(_){if(mounted)setState((){busy=false;error='Save not confirmed. Refresh and check for duplicates or concurrent edits.';});}
  }
  Future<void> remove(WordingOption row) async{
    final kind=row['kind'].toString();
    final current=widget.defaults[kind];
    final isDefault=current?.text.trim()==row['value'];
    final confirmed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Delete saved wording?'),
      content:Text(isDefault?'This wording is also the current default. It will be cleared from the default field; save document defaults to apply that change. Existing documents are unchanged.':'This removes the suggestion from future documents, not from existing documents.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Delete'))]));
    if(confirmed!=true||!mounted||busy||!widget.enabled)return;
    setState((){busy=true;error=null;});
    try{
      await Supabase.instance.client.from('erp_document_wording_options').delete().eq('company_id',widget.companyId).eq('id',row['id']).eq('value',row['value']).select('id').single();
      if(isDefault&&mounted&&current?.text.trim()==row['value']){current!.clear();widget.onDefaultChanged();}
      if(mounted)await load();
    }catch(_){if(mounted)setState((){busy=false;error='Deletion not confirmed. Refresh and retry.';});}
  }
  @override
  Widget build(BuildContext context)=>EditorPanel(title:'Saved wording',description:'Manage reusable autocomplete suggestions. Use as default copies a saved entry to the default field above; save document defaults separately.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(busy)const LinearProgressIndicator(),
    if(error!=null)...[Text(error!),TextButton(onPressed:busy?null:load,child:const Text('Refresh wording'))],
    for(final category in wordingCategories.entries)ExpansionTile(
      title:Text(category.value),subtitle:Text('${managedWords(rows,category.key).length} saved'),
      children:[
        Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy||!widget.enabled||error!=null?null:()=>edit(category.key),icon:const Icon(Icons.add),label:const Text('Add'))),
        for(final row in rows.where((r)=>r['kind']==category.key))ListTile(
          title:Text(row['value'].toString()),trailing:Wrap(spacing:4,children:[
            if(widget.defaults.containsKey(category.key))IconButton(tooltip:'Use as default',onPressed:busy||!widget.enabled?null:(){widget.defaults[category.key]!.text=row['value'].toString();widget.onDefaultChanged();},icon:const Icon(Icons.star_outline)),
            IconButton(tooltip:'Edit',onPressed:busy||!widget.enabled||error!=null?null:()=>edit(category.key,row),icon:const Icon(Icons.edit_outlined)),
            IconButton(tooltip:'Delete',onPressed:busy||!widget.enabled||error!=null?null:()=>remove(row),icon:const Icon(Icons.delete_outline)),
          ]),
        ),
      ],
    ),
  ]));
}
