import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'estimate_math.dart';
import 'quote_math.dart';

const templateCostKeys=['material','labour','transport','subcontract','other'];
const templateCostLabels=['Material','Labour','Transportation','Subcontractor','Other'];
typedef CostTemplate=Map<String,dynamic>;

String _templateId(){
  final r=Random.secure();
  final b=List<int>.generate(16,(_)=>r.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
String templateRate(Object? fils){
  final n=(fils as num).toInt();
  return '${n~/100}.${(n%100).toString().padLeft(2,'0')}';
}
/// Copy values, not a live template reference. Later rate changes cannot
/// change an estimate or quotation already created from a template.
Map<String,String> templateBoqLine(CostTemplate row)=> {
  'description':row['description'].toString(),'unit':row['unit'].toString(),
  'quantity':'1','section':'',
  for(final k in templateCostKeys)k:templateRate(row['${k}_fils']),
};
int templateUnitCost(CostTemplate row)=>templateCostKeys.fold<int>(0,(sum,k)=>sum+(row['${k}_fils'] as num).toInt());

/// Search only the active templates loaded for this company. No costs are
/// applied until the user deliberately selects a matching suggestion.
Iterable<CostTemplate> matchingCostTemplates(List<CostTemplate> templates,String input){
  final words=input.trim().toLowerCase().split(RegExp(r'\s+')).where((w)=>w.isNotEmpty).toList();
  if(words.isEmpty)return const <CostTemplate>[];
  final matches=templates.where((t){
    if(t['archived']==true)return false;
    final text='${t['name']} ${t['description']} ${t['unit']}'.toLowerCase();
    return words.every(text.contains);
  }).toList();
  final query=words.join(' ');
  matches.sort((a,b){
    int rank(CostTemplate t)=>t['name'].toString().toLowerCase().startsWith(query)?0:1;
    final byRank=rank(a).compareTo(rank(b));
    return byRank!=0?byRank:a['name'].toString().toLowerCase().compareTo(b['name'].toString().toLowerCase());
  });
  return matches.take(8);
}

Map<String,String> applyCostTemplate(Map<String,String> existing,CostTemplate template)=> {
  ...templateBoqLine(template),
  'quantity':existing['quantity']??'1',
  'section':existing['section']??'',
};

Future<List<CostTemplate>> loadCompanyCostTemplates(int companyId) async{
  final result=<CostTemplate>[];
  final client=Supabase.instance.client;
  for(var offset=0;;offset+=200){
    final page=await client.from('erp_cost_templates').select().eq('company_id',companyId)
      .eq('archived',false).order('name').order('id').range(offset,offset+199);
    result.addAll(page);
    if(page.length<200)break;
  }
  return result;
}

/// Native keyboard navigation and selection, with work name and cost visible
/// in each option. Arbitrary work descriptions remain valid manual inputs.
class CostTemplateDescriptionField extends StatelessWidget{
  const CostTemplateDescriptionField({super.key,required this.value,required this.templates,required this.onChanged,required this.onSelected});
  final String value;
  final List<CostTemplate> templates;
  final ValueChanged<String> onChanged;
  final ValueChanged<CostTemplate> onSelected;
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,constraints)=>Autocomplete<CostTemplate>(
    initialValue:TextEditingValue(text:value),
    displayStringForOption:(t)=>t['description'].toString(),
    optionsBuilder:(v)=>matchingCostTemplates(templates,v.text),
    onSelected:onSelected,
    fieldViewBuilder:(context,controller,focusNode,submit)=>TextFormField(
      controller:controller,focusNode:focusNode,maxLength:1500,
      decoration:const InputDecoration(labelText:'Work description',hintText:'Type to find a saved cost template',counterText:''),
      onChanged:onChanged,onFieldSubmitted:(_)=>submit(),
    ),
    optionsViewBuilder:(context,select,options)=>Align(alignment:Alignment.topLeft,
      child:Material(elevation:5,borderRadius:BorderRadius.circular(8),clipBehavior:Clip.antiAlias,
        child:ConstrainedBox(constraints:BoxConstraints(maxWidth:constraints.maxWidth,maxHeight:280),
          child:ListView.builder(padding:EdgeInsets.zero,shrinkWrap:true,itemCount:options.length,itemBuilder:(context,i){
            final t=options.elementAt(i);
            return ListTile(
              selected:AutocompleteHighlightedOption.of(context)==i,
              title:Text(t['name'].toString()),
              subtitle:Text('${t['description']} · AED ${quoteMoney(templateUnitCost(t))} / ${t['unit']}',maxLines:2,overflow:TextOverflow.ellipsis),
              onTap:()=>select(t),
            );
          }),
        ),
      ),
    ),
  ));
}


Future<CostTemplate?> openCostTemplates(BuildContext context,int companyId,{bool pick=false})=>showDialog<CostTemplate>(
  context:context,builder:(_)=>_TemplateLibrary(companyId:companyId,pick:pick));

/// Save a copy of an already entered BOQ item's unit costs. Project-specific
/// quantity and section are intentionally not carried into the library.
Future<bool?> saveBoqItemAsTemplate(BuildContext context,int companyId,Map<String,String> line)=>showDialog<bool>(
  context:context,barrierDismissible:false,builder:(_)=>_TemplateEditor(companyId:companyId,draft:Map<String,String>.from(line)));

class _TemplateLibrary extends StatefulWidget{
  const _TemplateLibrary({required this.companyId,required this.pick});
  final int companyId;
  final bool pick;
  @override
  State<_TemplateLibrary> createState()=>_TemplateLibraryState();
}
class _TemplateLibraryState extends State<_TemplateLibrary>{
  final client=Supabase.instance.client;
  List<CostTemplate> rows=[];
  bool loading=true;
  String query='';
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    setState((){loading=true;error=null;});
    try{
      final result=await loadCompanyCostTemplates(widget.companyId);
      if(mounted)setState((){rows=result;loading=false;});
    }catch(_){
      if(mounted)setState((){rows=[];loading=false;error='Cost templates unavailable. Refresh after the database is ready.';});
    }
  }
  Future<void> edit([CostTemplate? row]) async{
    final changed=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>_TemplateEditor(companyId:widget.companyId,source:row));
    if(changed==true&&mounted)await load();
  }
  Future<void> archive(CostTemplate row) async{
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Remove cost template?'),
      content:const Text('The template will no longer be available for new estimates. Existing estimates are unchanged.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Remove'))]));
    if(ok!=true||!mounted)return;
    setState(()=>loading=true);
    try{
      final line=templateBoqLine(row);
      await client.rpc('erp_save_cost_template',params:{
        'p_company':widget.companyId,'p_id':row['id'],'p_version':row['version'],'p_name':row['name'],
        'p_description':row['description'],'p_unit':row['unit'],'p_rates':{for(final k in templateCostKeys)k:line[k]},'p_archive':true,
      });
      if(mounted)await load();
    }catch(_){
      if(mounted)setState((){loading=false;error='Removal not confirmed. Refresh before retrying.';});
    }
  }
  @override
  Widget build(BuildContext context){
    final filtered=rows.where((r)=>'${r['name']} ${r['description']} ${r['unit']}'.toLowerCase().contains(query.toLowerCase()));
    return AlertDialog(title:Text(widget.pick?'Choose cost template':'Cost templates'),
      content:SizedBox(width:640,height:440,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('Save your own current unit costs. Templates are shared across this company’s projects.'),
        const SizedBox(height:12),
        TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search work or unit'),onChanged:(v)=>setState(()=>query=v)),
        const SizedBox(height:8),
        if(loading)const LinearProgressIndicator(),
        if(error!=null)Text(error!),
        Expanded(child:ListView(children:[
          if(!loading&&error==null&&rows.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Create templates for gypsum ceiling, partition, bulkhead, painting or any other work. Enter your own verified costs.')),
          for(final r in filtered)Card(child:ListTile(
            title:Text(r['name'].toString()),
            subtitle:Text('${r['description']}\nAED ${quoteMoney(templateUnitCost(r))} / ${r['unit']}'),
            onTap:loading||error!=null?null:(){if(widget.pick){Navigator.pop(context,r);}else{edit(r);}},
            trailing:Wrap(spacing:4,children:[
              if(widget.pick)IconButton(tooltip:'Use template',onPressed:loading||error!=null?null:()=>Navigator.pop(context,r),icon:const Icon(Icons.add_circle_outline)),
              IconButton(tooltip:'Edit template',onPressed:loading||error!=null?null:()=>edit(r),icon:const Icon(Icons.edit_outlined)),
              IconButton(tooltip:'Remove template',onPressed:loading||error!=null?null:()=>archive(r),icon:const Icon(Icons.delete_outline)),
            ]),
          )),
        ])),
      ])),
      actions:[
        TextButton(onPressed:loading?null:load,child:const Text('Refresh')),
        FilledButton.icon(onPressed:loading||error!=null?null:()=>edit(),icon:const Icon(Icons.add),label:const Text('New template')),
        TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close')),
      ]);
  }
}

class _TemplateEditor extends StatefulWidget{
  const _TemplateEditor({required this.companyId,this.source,this.draft});
  final int companyId;
  final CostTemplate? source;
  final Map<String,String>? draft;
  @override
  State<_TemplateEditor> createState()=>_TemplateEditorState();
}
class _TemplateEditorState extends State<_TemplateEditor>{
  late final String id=widget.source?['id'] as String? ?? _templateId();
  late final name=TextEditingController(text:widget.source?['name']?.toString()??'');
  late final description=TextEditingController(text:widget.source?['description']?.toString()??widget.draft?['description']??'');
  late final unit=TextEditingController(text:widget.source?['unit']?.toString()??widget.draft?['unit']??'SQM');
  late final rates={for(final k in templateCostKeys)k:TextEditingController(text:widget.source==null?(widget.draft?[k]??'0'):templateRate(widget.source!['${k}_fils']))};
  bool busy=false,attempted=false;
  String? error;
  @override
  void dispose(){name.dispose();description.dispose();unit.dispose();for(final c in rates.values){c.dispose();}super.dispose();}
  EstimateTotals? get totals=>calculateEstimate([EstimateLine(description:description.text,quantity:'1',unit:unit.text.trim().toUpperCase(),material:rates['material']!.text,labour:rates['labour']!.text,transport:rates['transport']!.text,subcontract:rates['subcontract']!.text,other:rates['other']!.text)],'0');
  Future<void> save() async{
    final t=totals;
    if(busy)return;
    if(name.text.trim().isEmpty||name.text.trim().length>150||t==null||t.costFils<=0){
      setState(()=>error='Enter a name, description, unit and positive valid unit costs.');return;
    }
    setState((){busy=true;attempted=true;error=null;});
    try{
      final r=await Supabase.instance.client.rpc('erp_save_cost_template',params:{
        'p_company':widget.companyId,'p_id':id,'p_version':widget.source?['version']??0,
        'p_name':name.text.trim(),'p_description':description.text.trim(),'p_unit':unit.text.trim().toUpperCase(),
        'p_rates':{for(final k in templateCostKeys)k:optionalEstimateCost(rates[k]!.text)},'p_archive':false,
      });
      if(!mounted)return;
      if(r is! Map||r['id']!=id)throw StateError('Unconfirmed save');
      Navigator.pop(context,true);
    }catch(_){if(mounted)setState(()=>error='Save not confirmed. Retry the same values, or close and refresh before editing. Check for duplicate template names.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(String label,TextEditingController c,int length,{bool numeric=false})=>Padding(padding:const EdgeInsets.only(bottom:10),child:TextField(controller:c,enabled:!busy&&!attempted,maxLength:length,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label,counterText:''),onChanged:(_)=>setState((){})));
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:Text(widget.source==null?'New cost template':'Edit cost template'),
    content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      field('Template name',name,150),field('Work description',description,1500),field('Unit (e.g. SQM, RM, NOS)',unit,20),
      const Text('Estimated cost per unit (AED) · Blank costs count as zero'),
      const SizedBox(height:10),
      for(var i=0;i<templateCostKeys.length;i++)field(templateCostLabels[i],rates[templateCostKeys[i]]!,14,numeric:true),
      Text('Total unit cost: AED ${totals==null?'—':quoteMoney(totals!.costFils)}'),
      if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      if(busy)const LinearProgressIndicator(),
    ]))),
    actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,attempted),child:const Text('Close')),FilledButton(onPressed:busy?null:save,child:const Text('Save template'))],
  ));
}
