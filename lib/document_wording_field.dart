import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Search reusable wording from the active company's recent saved documents.
Future<List<Map<String,dynamic>>> loadDocumentWording(int companyId,String kind) async{
  final quotation=kind=='quotation'||kind=='variation';
  final rows=await Supabase.instance.client
    .from(quotation?'erp_quotes':'erp_invoices')
    .select(quotation?'subject,terms':'subject')
    .eq('company_id',companyId).eq('kind',kind)
    .inFilter('status',quotation?['issued','approved','rejected']:['issued'])
    .order('issued_at',ascending:false).order('id').limit(100);
  return rows;
}
List<String> wordingOptions(Iterable<Object?> values){
  final seen=<String>{};
  return [for(final v in values) if(v is String&&v.trim().isNotEmpty&&seen.add(v.trim().toLowerCase()))v.trim()];
}
List<String> matchDocumentWording(Iterable<String> values,String query){
  final normalized=query.trim().toLowerCase();
  if(normalized.isEmpty)return const [];
  final words=normalized.split(RegExp(r'\s+'));
  final matches=wordingOptions(values).where((v)=>words.every(v.toLowerCase().contains)).toList();
  return [...matches.where((v)=>v.toLowerCase().startsWith(normalized)),...matches.where((v)=>!v.toLowerCase().startsWith(normalized))].take(8).toList();
}
class DocumentWordingField extends StatefulWidget{
  const DocumentWordingField({super.key,this.fieldKey,required this.controller,required this.suggestions,required this.label,required this.onChanged,this.enabled=true,this.maxLines=1});
  final Key? fieldKey;
  final TextEditingController controller;
  final List<String> suggestions;
  final String label;
  final VoidCallback onChanged;
  final bool enabled;
  final int maxLines;
  @override
  State<DocumentWordingField> createState()=>_DocumentWordingFieldState();
}
class _DocumentWordingFieldState extends State<DocumentWordingField>{
  final focus=FocusNode();
  @override
  void dispose(){focus.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,constraints)=>RawAutocomplete<String>(
    textEditingController:widget.controller,focusNode:focus,
    optionsViewOpenDirection:widget.maxLines>1?OptionsViewOpenDirection.up:OptionsViewOpenDirection.down,
    optionsBuilder:(value)=>widget.enabled?matchDocumentWording(widget.suggestions,value.text):const <String>[],
    onSelected:(_){if(widget.enabled)widget.onChanged();},
    fieldViewBuilder:(context,controller,focusNode,submit)=>TextField(
      key:widget.fieldKey,controller:controller,focusNode:focusNode,enabled:widget.enabled,maxLines:widget.maxLines,
      decoration:InputDecoration(labelText:widget.label,alignLabelWithHint:widget.maxLines>1),
      onChanged:(_)=>widget.onChanged(),onSubmitted:widget.maxLines==1?(_)=>submit():null,
    ),
    optionsViewBuilder:(context,select,options)=>Align(alignment:widget.maxLines>1?Alignment.bottomLeft:Alignment.topLeft,child:Material(
      elevation:5,borderRadius:BorderRadius.circular(10),clipBehavior:Clip.antiAlias,
      child:SizedBox(width:constraints.maxWidth,child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:250),
        child:ListView.builder(padding:EdgeInsets.zero,shrinkWrap:true,itemCount:options.length,itemBuilder:(context,index){
          final value=options.elementAt(index);
          return InkWell(onTap:()=>select(value),child:Container(
            color:AutocompleteHighlightedOption.of(context)==index?Theme.of(context).colorScheme.primary.withValues(alpha:.08):null,
            padding:const EdgeInsets.all(12),child:Text(value,maxLines:widget.maxLines>1?5:2,overflow:TextOverflow.ellipsis),
          ));
        }),
      )),
    )),
  ));
}
