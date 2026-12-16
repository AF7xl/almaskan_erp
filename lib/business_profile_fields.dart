import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'einvoice_party_profile.dart';
import 'document_editor_shell.dart';
import 'erp_theme.dart';

const businessProfileLabels=<String,String>{
  'tin':'Tax identification number (TIN)',
  'street':'Street / building / area',
  'city':'City',
  'licence_number':'Trade licence number',
  'licence_authority':'Licensing authority',
  'website':'Website (optional)',
  'billing_email':'Accounts / billing email (optional)',
  'po_box':'PO Box (optional)',
};
const businessProfileKeys=['tin','street','city','emirate','licence_number','licence_authority','website','billing_email','po_box'];

String? businessFieldError(String key,String value){
  final v=value.trim();
  if(key=='website'&&v.length>250)return 'Maximum 250 characters';
  if(key=='billing_email'&&v.isNotEmpty&&(v.length>254||!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v)))return 'Enter a valid email or leave blank';
  if(key=='po_box'&&v.length>30)return 'Maximum 30 characters';
  if(key=='website'||key=='billing_email'||key=='po_box')return null;
  return partyFieldError(key,v);
}

class BusinessProfileDraft{
  final fields={for(final key in businessProfileLabels.keys)key:TextEditingController()};
  String emirate='';
  int? revision;
  void populate(Map<String,dynamic>? row){
    for(final e in fields.entries){e.value.text=row?[e.key]?.toString()??'';}
    emirate=emirates.containsKey(row?['emirate'])?row!['emirate'] as String:'';
    revision=row?['revision'] as int?;
  }
  Map<String,dynamic> get values=>{for(final e in fields.entries)e.key:e.value.text.trim(),'emirate':emirate};
  String? get licenceError=>(fields['licence_number']!.text.trim().isEmpty)!=(fields['licence_authority']!.text.trim().isEmpty)?'Enter both trade licence number and licensing authority, or leave both blank.':null;
  void dispose(){for(final field in fields.values){field.dispose();}}
}
Future<Map<String,dynamic>?> readBusinessProfile(int companyId,{String? customerId}) async{
  final client=Supabase.instance.client;
  var q=client.from(customerId==null?'erp_einvoice_company_profiles':'erp_einvoice_customer_profiles').select([...businessProfileKeys,'revision'].join(',')).eq('company_id',companyId);
  if(customerId!=null)q=q.eq('customer_id',customerId);
  return await q.maybeSingle();
}
Future<Map<String,dynamic>> saveBusinessProfile({required int companyId,String? customerId,required bool create,required Map<String,dynamic> base,required Map<String,dynamic> party,required Map<String,dynamic>? expectedBase,required int? revision}) async{
  final response=await Supabase.instance.client.rpc('erp_save_business_profile',params:{
    'p_company':companyId,'p_customer':customerId,'p_create':create,'p_base':base,'p_party':party,'p_expected_base':expectedBase,'p_expected_revision':revision,
  });
  return Map<String,dynamic>.from(response as Map);
}
List<String> businessReadiness(String trn,Map<String,dynamic> values,{required bool company}){
  if(!company)return ['Individual customer — business e-invoice workflow requires separate scope review'];
  final expected=suggestTinFromTrn(trn);
  final tin=values['tin']?.toString()??'';
  return [
    if(expected==null)'Ordinary UAE VAT TRN format requires review',
    if(tin.isNotEmpty&&tin!=expected)'TIN differs from the suggested ordinary registration TIN',
    if((values['street']?.toString()??'').trim().isEmpty)'Street / building address missing',
    if((values['city']?.toString()??'').trim().isEmpty)'City missing',
    if((values['emirate']?.toString()??'').isEmpty||!emirates.containsKey(values['emirate']))'Emirate missing',
  ];
}

class BusinessProfileFields extends StatefulWidget{
  const BusinessProfileFields({super.key,required this.draft,required this.trn,required this.printAddress,required this.enabled,this.company=true});
  final BusinessProfileDraft draft;
  final TextEditingController trn,printAddress;
  final bool enabled,company;
  @override
  State<BusinessProfileFields> createState()=>_BusinessProfileFieldsState();
}
class _BusinessProfileFieldsState extends State<BusinessProfileFields>{
  @override
  void initState(){super.initState();widget.trn.addListener(refresh);}
  @override
  void didUpdateWidget(covariant BusinessProfileFields oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.trn!=widget.trn){oldWidget.trn.removeListener(refresh);widget.trn.addListener(refresh);}
  }
  @override
  void dispose(){widget.trn.removeListener(refresh);super.dispose();}
  void refresh(){if(mounted)setState((){});}
  BusinessProfileDraft get d=>widget.draft;
  Widget field(String key)=>TextFormField(controller:d.fields[key],enabled:widget.enabled,
    decoration:InputDecoration(labelText:businessProfileLabels[key],helperText:key=='tin'?'10 digits; not the 15-digit VAT TRN':null),
    keyboardType:key=='tin'?TextInputType.number:key=='billing_email'?TextInputType.emailAddress:TextInputType.text,
    validator:(v)=>businessFieldError(key,v??''),onChanged:(_)=>refresh());
  Widget grid(List<Widget> children)=>LayoutBuilder(builder:(context,c){
    final width=c.maxWidth>=600?(c.maxWidth-14)/2:c.maxWidth;
    return Wrap(spacing:14,runSpacing:14,children:[for(final child in children)SizedBox(width:width,child:child)]);
  });
  @override
  Widget build(BuildContext context){
    final issues=businessReadiness(widget.trn.text,d.values,company:widget.company);
    final suggested=suggestTinFromTrn(widget.trn.text);
    final actual=d.fields['tin']!.text.trim();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFFE5F1DF),borderRadius:BorderRadius.circular(12)),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(issues.isEmpty?Icons.fact_check_outlined:Icons.info_outline,color:ErpStyle.brand),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(issues.isEmpty?'Basic e-invoice details complete':'E-invoice readiness',style:const TextStyle(fontWeight:FontWeight.w700,color:ErpStyle.brand)),
          const SizedBox(height:6),
          if(issues.isEmpty)const Text('Local format checks passed. Identity is not verified by an ASP.')
          else for(final issue in issues)Text('• $issue'),
          const SizedBox(height:6),
          const Text('Optional for saving a business profile. Resolve missing details before electronic invoice preparation.'),
        ])),
      ])),
      const SizedBox(height:16),
      EditorPanel(title:'Tax & business registration',description:'UAE registration identifiers and licensing information. Use actual verified business documents.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        grid([field('tin'),field('licence_number'),field('licence_authority')]),
        if(widget.company&&suggested!=null&&actual!=suggested)...[
          const SizedBox(height:8),
          Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:widget.enabled?(){d.fields['tin']!.text=suggested;refresh();}:null,icon:const Icon(Icons.auto_fix_high),label:const Text('Use suggested TIN from TRN'))),
          const Text('For ordinary registration only. Tax groups require separate review.'),
        ],
        if(widget.company&&(actual.isNotEmpty&&partyFieldError('tin',actual)==null||actual.isEmpty&&suggested!=null))...[
          const SizedBox(height:8),
          SelectableText('${actual.isEmpty?'Suggested e-invoicing address':'E-invoicing address'}: 0235:${actual.isEmpty?suggested:actual}'),
          const SizedBox(height:4),
          Text(actual.isEmpty?'Generated from the suggested TIN. Confirm your TIN before use. 0235 is the UAE identification code.':'Automatically generated from your TIN. 0235 is the UAE identification code. Network registration is not yet verified.',style:Theme.of(context).textTheme.bodySmall),
        ],
      ])),
      const SizedBox(height:16),
      EditorPanel(title:'Registered address',description:'Structured UAE address for electronic invoices. The printed address stays unchanged unless you choose to update it.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        grid([field('street'),field('city'),DropdownButtonFormField<String>(key:ValueKey('business-emirate-${d.emirate}'),value:d.emirate,isExpanded:true,decoration:const InputDecoration(labelText:'Emirate'),items:[for(final e in emirates.entries)DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))],onChanged:widget.enabled?(v)=>setState(()=>d.emirate=v??''):null),field('po_box')]),
        const SizedBox(height:8),const Text('Country: United Arab Emirates (AE)'),
        const SizedBox(height:8),
        Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:!widget.enabled||d.fields['street']!.text.trim().isEmpty||d.fields['city']!.text.trim().isEmpty||d.emirate.isEmpty?null:() async{
          final formatted=[d.fields['street']!.text.trim(),d.fields['city']!.text.trim(),if(d.fields['city']!.text.trim().toLowerCase()!=emirates[d.emirate]!.toLowerCase())emirates[d.emirate]!,if(d.fields['po_box']!.text.trim().isNotEmpty)'PO Box ${d.fields['po_box']!.text.trim()}','United Arab Emirates'].join('\n');
          final confirmed=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:const Text('Update printed address?'),content:Text(formatted),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep current address')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Use this address'))]));
          if(confirmed==true&&mounted&&widget.enabled){widget.printAddress.text=formatted;}
        },icon:const Icon(Icons.copy_outlined),label:const Text('Use structured address on documents'))),
      ])),
      const SizedBox(height:16),
      EditorPanel(title:'Digital contact details',description:'Optional business website and dedicated accounts email.',child:grid([field('website'),field('billing_email')])),
    ]);
  }
}
