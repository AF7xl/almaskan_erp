import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'document_editor_shell.dart';

const emirates={'':'Not specified','AUH':'Abu Dhabi','DXB':'Dubai','SHJ':'Sharjah','AJM':'Ajman','UAQ':'Umm Al Quwain','RAK':'Ras Al Khaimah','FUJ':'Fujairah'};
const partyFields={'tin':'Tax identification number (TIN)','street':'Street / building address','city':'City','licence_number':'Trade licence number','licence_authority':'Licensing authority'};
const partyLimits={'tin':10,'street':250,'city':100,'licence_number':100,'licence_authority':200};

String? suggestTinFromTrn(String trn)=>RegExp(r'^1[0-9]{12}03$').hasMatch(trn.trim())?trn.trim().substring(0,10):null;

String? partyFieldError(String key,String value){
  final v=value.trim();
  if(key=='tin'&&v.isNotEmpty&&!RegExp(r'^1[0-9]{9}$').hasMatch(v))return 'Enter the actual 10-digit UAE TIN, or leave blank';
  if(v.length>(partyLimits[key]??250))return 'Value is too long';
  return null;
}
List<String> partyProfileGaps(Map<String,dynamic> row){
  return [
    if(!RegExp(r'^1[0-9]{9}$').hasMatch(row['tin']?.toString()??''))'TIN not recorded',
    if((row['street']?.toString().trim()??'').isEmpty)'Street address missing',
    if((row['city']?.toString().trim()??'').isEmpty)'City missing',
    if(row['emirate']==null||row['emirate']==''||!emirates.containsKey(row['emirate']))'Emirate missing',
  ];
}
typedef PartyProfileLoader=Future<Map<String,dynamic>?> Function();
typedef PartyProfileSaver=Future<Map<String,dynamic>> Function(Map<String,dynamic> values,int? revision);

class EInvoicePartyProfile extends StatefulWidget{
  const EInvoicePartyProfile({super.key,required this.companyId,this.customerId,this.existingTrn='',this.loader,this.saver});
  final int companyId;
  final String? customerId;
  final String existingTrn;
  final PartyProfileLoader? loader;
  final PartyProfileSaver? saver;
  @override
  State<EInvoicePartyProfile> createState()=>_EInvoicePartyProfileState();
}
class _EInvoicePartyProfileState extends State<EInvoicePartyProfile>{
  final fields={for(final key in partyFields.keys)key:TextEditingController()};
  final form=GlobalKey<FormState>();
  String emirate='';
  int? revision;
  bool busy=false,loading=true,ready=false;
  String? message;
  bool error=false;
  Map<String,dynamic> saved={};
  String get table=>widget.customerId==null?'erp_einvoice_company_profiles':'erp_einvoice_customer_profiles';
  SupabaseClient get client=>Supabase.instance.client;
  Map<String,dynamic> get identity=>{'company_id':widget.companyId,if(widget.customerId!=null)'customer_id':widget.customerId};
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){for(final c in fields.values){c.dispose();}super.dispose();}
  Map<String,dynamic> get values=>{for(final entry in fields.entries)entry.key:entry.value.text.trim(),'emirate':emirate};
  Future<Map<String,dynamic>?> fetchProfile() async{
    var q=client.from(table).select('tin,street,city,emirate,licence_number,licence_authority,revision').eq('company_id',widget.companyId);
    if(widget.customerId!=null)q=q.eq('customer_id',widget.customerId!);
    return await q.maybeSingle();
  }
  void populate(Map<String,dynamic>? row){
    saved=row??{};
    revision=row?['revision'] as int?;
    for(final entry in fields.entries){entry.value.text=saved[entry.key]?.toString()??'';}
    emirate=emirates.containsKey(saved['emirate'])?saved['emirate'] as String:'';
  }
  Future<void> load() async{
    if(busy)return;
    setState((){loading=true;ready=false;message=null;});
    try{
      final row=await (widget.loader?.call()??fetchProfile());
      if(!mounted)return;
      populate(row);setState((){ready=true;loading=false;error=false;});
    }catch(_){if(mounted)setState((){loading=false;error=true;message='Unable to load e-invoicing details. Retry.';});}
  }
  Future<Map<String,dynamic>> persist(Map<String,dynamic> data,int? old) async{
    if(old==null)return await client.from(table).insert({...identity,...data}).select().single();
    var q=client.from(table).update({...data,'revision':old+1}).eq('company_id',widget.companyId).eq('revision',old);
    if(widget.customerId!=null)q=q.eq('customer_id',widget.customerId!);
    return await q.select().single();
  }
  Future<void> save() async{
    if(busy||!ready||!(form.currentState?.validate()??false))return;
    final data=values;
    if((data['licence_number']=='')!=(data['licence_authority']=='')){
      setState((){message='Enter both trade licence number and authority, or leave both blank.';error=true;});return;
    }
    setState((){busy=true;message=null;});
    try{
      final result=await (widget.saver?.call(data,revision)??persist(data,revision));
      if(!mounted)return;
      populate(result);
      setState((){message='E-invoicing details saved.';error=false;});
    }catch(_){if(mounted)setState((){message='Save not confirmed. Reload before trying again; the details may have changed.';error=true;});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(String key)=>TextFormField(controller:fields[key],enabled:!busy,decoration:InputDecoration(labelText:partyFields[key],helperText:key=='tin'?'10 digits, not the 15-digit VAT TRN':null),keyboardType:key=='tin'?TextInputType.number:TextInputType.text,validator:(v)=>partyFieldError(key,v??''),onChanged:(_)=>setState((){}));
  @override
  Widget build(BuildContext context)=>EditorPanel(title:'E-invoicing details',description:widget.customerId==null?'Local UAE seller profile for future comparison with the registered ASP taxpayer.':'Structured UAE business buyer details for future electronic invoices.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(loading)const LinearProgressIndicator()
    else if(ready)...[
      const Text('Country: United Arab Emirates (AE)'),
      const SizedBox(height:8),
      const Text('Keep the VAT TRN in the existing profile. Use verified business records; never use the sandbox TIN for a real company.'),
      if(widget.customerId!=null&&suggestTinFromTrn(widget.existingTrn)!=null&&fields['tin']!.text.trim().isEmpty)...[
        const SizedBox(height:8),
        Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:()=>setState(()=>fields['tin']!.text=suggestTinFromTrn(widget.existingTrn)!),icon:const Icon(Icons.auto_fix_high),label:const Text('Use TIN from TRN (ordinary registration only)'))),
        const Text('Check that this is the buyer’s own VAT registration, not a tax group. This suggestion does not verify the identity.'),
      ],
      const SizedBox(height:12),
      Form(key:form,child:LayoutBuilder(builder:(context,c){
        final width=c.maxWidth>=650?(c.maxWidth-16)/2:c.maxWidth;
        return Wrap(spacing:16,runSpacing:16,children:[
          SizedBox(width:width,child:field('tin')),
          SizedBox(width:width,child:field('street')),
          SizedBox(width:width,child:field('city')),
          SizedBox(width:width,child:DropdownButtonFormField<String>(key:ValueKey(emirate),value:emirate,isExpanded:true,decoration:const InputDecoration(labelText:'Emirate'),items:[for(final e in emirates.entries)DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))],onChanged:busy?null:(v)=>setState(()=>emirate=v??''))),
          SizedBox(width:width,child:field('licence_number')),
          SizedBox(width:width,child:field('licence_authority')),
        ]);
      })),
      const SizedBox(height:16),
      if(values['tin'].toString().isNotEmpty&&partyFieldError('tin',values['tin'].toString())==null)SelectableText('Electronic address (format only): 0235:${values['tin']}'),
      const SizedBox(height:12),
      Text(partyProfileGaps(saved).isEmpty?'Saved basic details complete — identity not verified':'Saved details: ${partyProfileGaps(saved).join(' • ')}',style:const TextStyle(fontWeight:FontWeight.w700)),
      const SizedBox(height:12),
      Wrap(spacing:12,runSpacing:8,children:[
        FilledButton.icon(onPressed:busy?null:save,icon:const Icon(Icons.save_outlined),label:const Text('Save e-invoicing details')),
        OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Reload')),
      ]),
      if(busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
    ]else OutlinedButton(onPressed:load,child:const Text('Retry')),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:TextStyle(color:error?Colors.red.shade800:Colors.green.shade800))),
    const SizedBox(height:12),
    const Text('Local preparation only. Saving does not update issued invoices, register with Peppol, or transmit information to Wafeq. Non-UAE and non-trade-licence cases require separate review.'),
  ]));
}
).hasMatch(trn.trim())?trn.trim().substring(0,10):null;

String? partyFieldError(String key,String value){
  final v=value.trim();
  if(key=='tin'&&v.isNotEmpty&&!RegExp(r'^1[0-9]{9}$').hasMatch(v))return 'Enter the actual 10-digit UAE TIN, or leave blank';
  if(v.length>(partyLimits[key]??250))return 'Value is too long';
  return null;
}
List<String> partyProfileGaps(Map<String,dynamic> row){
  return [
    if(!RegExp(r'^1[0-9]{9}$').hasMatch(row['tin']?.toString()??''))'TIN not recorded',
    if((row['street']?.toString().trim()??'').isEmpty)'Street address missing',
    if((row['city']?.toString().trim()??'').isEmpty)'City missing',
    if(row['emirate']==null||row['emirate']==''||!emirates.containsKey(row['emirate']))'Emirate missing',
  ];
}
typedef PartyProfileLoader=Future<Map<String,dynamic>?> Function();
typedef PartyProfileSaver=Future<Map<String,dynamic>> Function(Map<String,dynamic> values,int? revision);

class EInvoicePartyProfile extends StatefulWidget{
  const EInvoicePartyProfile({super.key,required this.companyId,this.customerId,this.loader,this.saver});
  final int companyId;
  final String? customerId;
  final PartyProfileLoader? loader;
  final PartyProfileSaver? saver;
  @override
  State<EInvoicePartyProfile> createState()=>_EInvoicePartyProfileState();
}
class _EInvoicePartyProfileState extends State<EInvoicePartyProfile>{
  final fields={for(final key in partyFields.keys)key:TextEditingController()};
  final form=GlobalKey<FormState>();
  String emirate='';
  int? revision;
  bool busy=false,loading=true,ready=false;
  String? message;
  bool error=false;
  Map<String,dynamic> saved={};
  String get table=>widget.customerId==null?'erp_einvoice_company_profiles':'erp_einvoice_customer_profiles';
  SupabaseClient get client=>Supabase.instance.client;
  Map<String,dynamic> get identity=>{'company_id':widget.companyId,if(widget.customerId!=null)'customer_id':widget.customerId};
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){for(final c in fields.values){c.dispose();}super.dispose();}
  Map<String,dynamic> get values=>{for(final entry in fields.entries)entry.key:entry.value.text.trim(),'emirate':emirate};
  Future<Map<String,dynamic>?> fetchProfile() async{
    var q=client.from(table).select('tin,street,city,emirate,licence_number,licence_authority,revision').eq('company_id',widget.companyId);
    if(widget.customerId!=null)q=q.eq('customer_id',widget.customerId!);
    return await q.maybeSingle();
  }
  void populate(Map<String,dynamic>? row){
    saved=row??{};
    revision=row?['revision'] as int?;
    for(final entry in fields.entries){entry.value.text=saved[entry.key]?.toString()??'';}
    emirate=emirates.containsKey(saved['emirate'])?saved['emirate'] as String:'';
  }
  Future<void> load() async{
    if(busy)return;
    setState((){loading=true;ready=false;message=null;});
    try{
      final row=await (widget.loader?.call()??fetchProfile());
      if(!mounted)return;
      populate(row);setState((){ready=true;loading=false;error=false;});
    }catch(_){if(mounted)setState((){loading=false;error=true;message='Unable to load e-invoicing details. Retry.';});}
  }
  Future<Map<String,dynamic>> persist(Map<String,dynamic> data,int? old) async{
    if(old==null)return await client.from(table).insert({...identity,...data}).select().single();
    var q=client.from(table).update({...data,'revision':old+1}).eq('company_id',widget.companyId).eq('revision',old);
    if(widget.customerId!=null)q=q.eq('customer_id',widget.customerId!);
    return await q.select().single();
  }
  Future<void> save() async{
    if(busy||!ready||!(form.currentState?.validate()??false))return;
    final data=values;
    if((data['licence_number']=='')!=(data['licence_authority']=='')){
      setState((){message='Enter both trade licence number and authority, or leave both blank.';error=true;});return;
    }
    setState((){busy=true;message=null;});
    try{
      final result=await (widget.saver?.call(data,revision)??persist(data,revision));
      if(!mounted)return;
      populate(result);
      setState((){message='E-invoicing details saved.';error=false;});
    }catch(_){if(mounted)setState((){message='Save not confirmed. Reload before trying again; the details may have changed.';error=true;});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(String key)=>TextFormField(controller:fields[key],enabled:!busy,decoration:InputDecoration(labelText:partyFields[key],helperText:key=='tin'?'10 digits, not the 15-digit VAT TRN':null),keyboardType:key=='tin'?TextInputType.number:TextInputType.text,validator:(v)=>partyFieldError(key,v??''),onChanged:(_)=>setState((){}));
  @override
  Widget build(BuildContext context)=>EditorPanel(title:'E-invoicing details',description:widget.customerId==null?'Local UAE seller profile for future comparison with the registered ASP taxpayer.':'Structured UAE business buyer details for future electronic invoices.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(loading)const LinearProgressIndicator()
    else if(ready)...[
      const Text('Country: United Arab Emirates (AE)'),
      const SizedBox(height:8),
      const Text('Keep the VAT TRN in the existing profile. Use verified business records; never use the sandbox TIN for a real company.'),
      const SizedBox(height:12),
      Form(key:form,child:LayoutBuilder(builder:(context,c){
        final width=c.maxWidth>=650?(c.maxWidth-16)/2:c.maxWidth;
        return Wrap(spacing:16,runSpacing:16,children:[
          SizedBox(width:width,child:field('tin')),
          SizedBox(width:width,child:field('street')),
          SizedBox(width:width,child:field('city')),
          SizedBox(width:width,child:DropdownButtonFormField<String>(key:ValueKey(emirate),value:emirate,isExpanded:true,decoration:const InputDecoration(labelText:'Emirate'),items:[for(final e in emirates.entries)DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))],onChanged:busy?null:(v)=>setState(()=>emirate=v??''))),
          SizedBox(width:width,child:field('licence_number')),
          SizedBox(width:width,child:field('licence_authority')),
        ]);
      })),
      const SizedBox(height:16),
      if(values['tin'].toString().isNotEmpty&&partyFieldError('tin',values['tin'].toString())==null)SelectableText('Electronic address (format only): 0235:${values['tin']}'),
      const SizedBox(height:12),
      Text(partyProfileGaps(saved).isEmpty?'Saved basic details complete — identity not verified':'Saved details: ${partyProfileGaps(saved).join(' • ')}',style:const TextStyle(fontWeight:FontWeight.w700)),
      const SizedBox(height:12),
      Wrap(spacing:12,runSpacing:8,children:[
        FilledButton.icon(onPressed:busy?null:save,icon:const Icon(Icons.save_outlined),label:const Text('Save e-invoicing details')),
        OutlinedButton.icon(onPressed:busy?null:load,icon:const Icon(Icons.refresh),label:const Text('Reload')),
      ]),
      if(busy)const Padding(padding:EdgeInsets.only(top:12),child:LinearProgressIndicator()),
    ]else OutlinedButton(onPressed:load,child:const Text('Retry')),
    if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:TextStyle(color:error?Colors.red.shade800:Colors.green.shade800))),
    const SizedBox(height:12),
    const Text('Local preparation only. Saving does not update issued invoices, register with Peppol, or transmit information to Wafeq. Non-UAE and non-trade-licence cases require separate review.'),
  ]));
}
