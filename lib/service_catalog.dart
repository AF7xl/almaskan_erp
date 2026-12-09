import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';

typedef ServiceRow=Map<String,dynamic>;
const serviceUnits=['SQM','RM','NOS','L/S'];
String serviceRateText(ServiceRow row){
  final fils=(row['rate_fils'] as num).toInt();
  return '${fils~/100}.${(fils%100).toString().padLeft(2,'0')}';
}
Future<List<ServiceRow>> loadServices(int companyId,{bool activeOnly=false}) async{
  final client=Supabase.instance.client;
  final out=<ServiceRow>[];
  for(var offset=0;;offset+=200){
    var query=client.from('erp_services').select().eq('company_id',companyId);
    if(activeOnly){query=query.eq('active',true);}
    final page=await query.order('name').order('id').range(offset,offset+199);
    out.addAll(page);
    if(page.length<200)break;
  }
  return out;
}
String _serviceId(){
  final random=Random.secure();
  final bytes=List<int>.generate(16,(_)=>random.nextInt(256));
  bytes[6]=(bytes[6]&15)|64;bytes[8]=(bytes[8]&63)|128;
  final h=bytes.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
class ServicesPanel extends StatefulWidget{
  const ServicesPanel({super.key,required this.companyId});
  final int companyId;
  @override
  State<ServicesPanel> createState()=>_ServicesPanelState();
}
class _ServicesPanelState extends State<ServicesPanel>{
  List<ServiceRow> rows=[];
  bool loading=true;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    setState((){loading=true;error=null;});
    try{
      final result=await loadServices(widget.companyId);
      if(mounted)setState((){rows=result;loading=false;});
    }catch(_){if(mounted)setState((){loading=false;error='Unable to load services.';});}
  }
  Future<void> edit([ServiceRow? row]) async{
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>ServiceEditor(companyId:widget.companyId,row:row));
    if(saved==true&&mounted)await load();
  }
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:8,children:[
      Text('Services & rates',style:Theme.of(context).textTheme.titleLarge),
      FilledButton.icon(onPressed:loading?null:()=>edit(),icon:const Icon(Icons.add),label:const Text('Add service')),
      IconButton(onPressed:loading?null:load,tooltip:'Refresh services',icon:const Icon(Icons.refresh)),
    ]),
    const Text('Save frequently used services. Default rates exclude VAT and can be changed on each quotation.'),
    if(loading)const LinearProgressIndicator(),
    if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    if(!loading&&error==null&&rows.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('No saved services.')),
    for(final r in rows)ListTile(
      title:Text(r['name'].toString()),
      subtitle:Text('${r['unit']} · AED ${quoteMoney((r['rate_fils'] as num).toInt())}${r['active']==true?'':' · Inactive'}'),
      trailing:IconButton(tooltip:'Edit service',onPressed:loading?null:()=>edit(r),icon:const Icon(Icons.edit_outlined)),
    ),
  ])));
}
class ServiceEditor extends StatefulWidget{
  const ServiceEditor({super.key,required this.companyId,this.row});
  final int companyId;
  final ServiceRow? row;
  @override
  State<ServiceEditor> createState()=>_ServiceEditorState();
}
class _ServiceEditorState extends State<ServiceEditor>{
  late final id=widget.row?['id'] as String? ?? _serviceId();
  late final name=TextEditingController(text:widget.row?['name']?.toString()??'');
  late final description=TextEditingController(text:widget.row?['description']?.toString()??'');
  late final rate=TextEditingController(text:widget.row==null?'0.00':serviceRateText(widget.row!));
  late String unit=widget.row?['unit'] as String? ?? 'SQM';
  late bool active=widget.row?['active'] as bool? ?? true;
  bool busy=false;
  String? error;
  @override
  void dispose(){name.dispose();description.dispose();rate.dispose();super.dispose();}
  Future<void> save() async{
    if(busy)return;
    final title=name.text.trim();
    final detail=description.text.trim().isEmpty?title:description.text.trim();
    final fils=decimalScaled(rate.text,2);
    if(title.isEmpty||title.length>250||detail.length>1500||fils==null||fils>1000000000){
      setState(()=>error='Enter a service name and valid rate with up to two decimal places.');return;
    }
    setState((){busy=true;error=null;});
    try{
      final client=Supabase.instance.client;
      final payload={'name':title,'description':detail,'unit':unit,'rate_fils':fils,'active':active};
      if(widget.row==null){
        final existing=await client.from('erp_services').select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
        if(existing==null)await client.from('erp_services').insert({...payload,'id':id,'company_id':widget.companyId}).select('id').single();
      }else{
        await client.from('erp_services').update(payload).eq('company_id',widget.companyId).eq('id',id).select('id').single();
      }
      if(mounted)Navigator.pop(context,true);
    }catch(_){if(mounted)setState(()=>error='Service save not confirmed. Retry or refresh.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:Text(widget.row==null?'Add service':'Edit service'),
    content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      TextField(controller:name,enabled:!busy,maxLength:250,decoration:const InputDecoration(labelText:'Service name')),
      TextField(controller:description,enabled:!busy,maxLines:3,maxLength:1500,decoration:const InputDecoration(labelText:'Quotation description (optional)')),
      const SizedBox(height:8),
      DropdownButtonFormField<String>(value:unit,decoration:const InputDecoration(labelText:'Unit'),items:serviceUnits.map((u)=>DropdownMenuItem(value:u,child:Text(u))).toList(),onChanged:busy?null:(v)=>setState(()=>unit=v!)),
      const SizedBox(height:12),
      TextField(controller:rate,enabled:!busy,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Default rate AED (excl. VAT)')),
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Available in quotations'),value:active,onChanged:busy?null:(v)=>setState(()=>active=v)),
      if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    ]))),
    actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:busy?null:save,child:Text(busy?'Saving…':'Save service'))],
  ));
}
class ServicePicker extends StatefulWidget{
  const ServicePicker({super.key,required this.services});
  final List<ServiceRow> services;
  @override
  State<ServicePicker> createState()=>_ServicePickerState();
}
class _ServicePickerState extends State<ServicePicker>{
  String search='';
  @override
  Widget build(BuildContext context){
    final matches=widget.services.where((s)=>'${s['name']} ${s['description']}'.toLowerCase().contains(search.toLowerCase())).toList();
    return AlertDialog(title:const Text('Select saved service'),
      content:SizedBox(width:520,height:360,child:Column(children:[
        TextField(decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Search services'),onChanged:(v)=>setState(()=>search=v.trim())),
        Expanded(child:matches.isEmpty?const Center(child:Text('No matching services.')):ListView.builder(itemCount:matches.length,itemBuilder:(context,i){
          final s=matches[i];
          return ListTile(title:Text(s['name'].toString()),subtitle:Text(s['unit'].toString()),trailing:Text('AED ${quoteMoney((s['rate_fils'] as num).toInt())}'),onTap:()=>Navigator.pop(context,s));
        })),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel'))],
    );
  }
}
