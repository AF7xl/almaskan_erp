import 'incident_monitor.dart';
import 'record_actions.dart';
import 'package:flutter/material.dart';
import 'customer_journey.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'private_files.dart';
import 'service_catalog.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';
import 'document_defaults.dart';
import 'managed_wording.dart';
import 'document_designer_panel.dart';
import 'business_profile_fields.dart';

const profileFields = <String,String>{
  'short_name':'Company display name', 'legal_name':'Legal company name',
  'address':'Address', 'trn':'TRN', 'phone':'Telephone', 'email':'Email',
  'bank_name':'Bank name', 'bank_account_name':'Account name',
  'bank_account_number':'Account number', 'iban':'IBAN', 'bank_branch':'Branch',
  'quotation_terms':'Default quotation terms',
  'quotation_subject':'Default quotation subject', 'quotation_notes':'Default quotation notes',
  'invoice_subject':'Default invoice subject', 'invoice_notes':'Default invoice notes',
  'additional_units':'Additional units (comma separated)',
};
const serviceDefaultKeys={'quotation_terms','quotation_subject','quotation_notes','invoice_subject','invoice_notes','additional_units'};

/// Keep the full existing RPC payload, but save only the fields belonging to
/// the selected settings section. Unsaved fields in another tab stay drafts.
Map<String,dynamic> settingsSectionPayload(Map<String,dynamic> saved,Map<String,String> draft,{required bool defaultsOnly})=>{
  for(final key in profileFields.keys)
    key:serviceDefaultKeys.contains(key)==defaultsOnly?(draft[key]??'').trim():saved[key]??'',
};

const numberKinds = <String,String>{
  'quotation':'Quotation', 'invoice':'Invoice / Tax invoice', 'project':'Project', 'receipt':'Receipt voucher',
};
const numberPrefixes = <String,String>{'quotation':'QT','invoice':'INV','project':'PRJ','receipt':'RV'};
String numberPreview(String kind,int year,int number) =>
  '${numberPrefixes[kind]}-${(year%100).toString().padLeft(2,'0')}-${number.toString().padLeft(kind=='project'?3:2,'0')}';

typedef ProfileLoader=Future<Map<String,dynamic>> Function(int companyId);
typedef SequenceLoader=Future<List<Map<String,dynamic>>> Function(int companyId,int year);
const settingsSections=['Company profile','Document numbering','Services & rates','Branding','Document designer'];

class CompanySettings extends StatefulWidget {
  const CompanySettings({super.key,required this.companyId,required this.onSaved,this.profileLoader,this.sequenceLoader});
  final int companyId;
  final ProfileLoader? profileLoader;
  final SequenceLoader? sequenceLoader;
  final ValueChanged<Map<String,dynamic>> onSaved;
  @override
  State<CompanySettings> createState()=>_CompanySettingsState();
}

class _CompanySettingsState extends State<CompanySettings> {
  SupabaseClient get client=>Supabase.instance.client;
  final fields={for(final key in profileFields.keys) key:TextEditingController()};
  final numbers={for(final key in numberKinds.keys) key:TextEditingController()};
  final form=GlobalKey<FormState>();
  final business=BusinessProfileDraft();
  Map<String,dynamic> expectedBase={},savedParty={};
  int servicesRefresh=0;
  final floor=<String,int>{};
  final existing=<String>{};
  late int year=DateTime.now().toUtc().add(const Duration(hours:4)).year;
  bool loading=true,busy=false,ready=false;
  String? message;
  bool failed=false,sequenceLoading=false;
  String? sequenceError;
  String section=settingsSections.first;
  int sequenceGeneration=0;
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){
    for(final c in [...fields.values,...numbers.values]) {c.dispose();}
    business.dispose();
    super.dispose();
  }
  Future<void> load() async {
    setState(() {loading=true;ready=false;message=null;});
    try {
      final profile=widget.profileLoader!=null?await widget.profileLoader!(widget.companyId):await client.from('erp_company').select(profileFields.keys.join(',')).eq('id',widget.companyId).single();
      final party=widget.profileLoader==null?await readBusinessProfile(widget.companyId):null;
      if(!mounted)return;
      expectedBase={for(final key in profileFields.keys)key:profile[key]?.toString()??''};
      business.populate(party);
      savedParty=Map<String,dynamic>.from(business.values);
      for(final entry in fields.entries){entry.value.text=expectedBase[entry.key] as String;}
      setState((){loading=false;ready=true;failed=false;});
      await loadSequences();
    }catch(failure, stack){
      reportFailure(ErpOperation.settingsLoad, failure, stack);
      if(mounted) setState((){loading=false;failed=true;message='Could not load settings. Retry.';});
    }
  }
  Future<void> loadSequences() async{
    final run=++sequenceGeneration;
    final selectedYear=year;
    setState((){sequenceLoading=true;sequenceError=null;});
    try{
      final rows=widget.sequenceLoader!=null?await widget.sequenceLoader!(widget.companyId,selectedYear):await client.from('erp_numbering').select('kind,next_number,last_issued').eq('company_id',widget.companyId).eq('document_year',selectedYear);
      if(!mounted||run!=sequenceGeneration)return;
      floor.clear();existing.clear();
      for(final key in numberKinds.keys){numbers[key]!.text='1';floor[key]=0;}
      for(final row in rows){
        final key=row['kind'] as String;
        if(!numberKinds.containsKey(key)){continue;}
        existing.add(key);floor[key]=(row['last_issued'] as num).toInt();
        numbers[key]!.text=row['next_number'].toString();
      }
      setState(()=>sequenceLoading=false);
    }catch(failure, stack){
      reportFailure(ErpOperation.settingsLoad, failure, stack);
      if(mounted&&run==sequenceGeneration)setState((){sequenceLoading=false;sequenceError='Could not load numbering. Retry.';});}
  }
  Future<void> saveProfile({bool defaultsOnly=false}) async {
    if(busy || !ready || !(form.currentState?.validate()??false)) return;
    final licenceError=defaultsOnly?null:business.licenceError;
    if(licenceError!=null){setState((){failed=true;message=licenceError;});return;}
    final payload=settingsSectionPayload(expectedBase,{for(final e in fields.entries)e.key:e.value.text},defaultsOnly:defaultsOnly);
    final party=defaultsOnly?savedParty:business.values;
    setState((){busy=true;message=null;});
    try{
      final result=await saveBusinessProfile(companyId:widget.companyId,create:false,base:payload,party:party,expectedBase:expectedBase,revision:business.revision);
      if(!mounted)return;
      expectedBase=Map<String,dynamic>.from(payload);
      business.revision=result['revision'] as int?;
      savedParty=Map<String,dynamic>.from(party);
      widget.onSaved(result);
      setState((){failed=false;message=defaultsOnly?'Document defaults saved.':'Company details saved.';if(defaultsOnly)servicesRefresh++;});
      actionFeedback(context,defaultsOnly?'Document defaults saved successfully.':'Company details saved successfully.');
    }catch(failure, stack){
      reportFailure(ErpOperation.settingsSave, failure, stack);
      if(mounted)setState((){failed=true;message='We couldn’t confirm your changes. Refresh your company details, check the information and try again.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> saveNumber(String kind) async {
    final n=int.tryParse(numbers[kind]!.text.trim());
    if(busy || !ready || sequenceLoading || sequenceError!=null) return;
    if(n==null || n<1 || n>999999999 || n<=(floor[kind]??0)){
      setState((){failed=true;message='Enter a positive next number greater than the last issued number.';});
      return;
    }
    setState((){busy=true;message=null;});
    try{
      final Map<String,dynamic> row;
      if(existing.contains(kind)){
        row=await client.from('erp_numbering').update({'next_number':n})
          .eq('company_id',widget.companyId).eq('kind',kind).eq('document_year',year).select('next_number,last_issued').single();
      }else{
        row=await client.from('erp_numbering').insert({'company_id':widget.companyId,'kind':kind,'document_year':year,'next_number':n}).select('next_number,last_issued').single();
      }
      if(!mounted)return;
      setState((){
        existing.add(kind);floor[kind]=(row['last_issued'] as num).toInt();
        numbers[kind]!.text=row['next_number'].toString();
        failed=false;message='${numberKinds[kind]} numbering saved.';
      });
      actionFeedback(context,'${numberKinds[kind]} numbering saved successfully.');
    }catch(failure, stack){
      reportFailure(ErpOperation.settingsSave, failure, stack);
      if(mounted)setState((){failed=true;message='Could not save numbering. Reload settings; a number may already have been issued.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Widget profileField(String key)=>TextFormField(
    controller:fields[key],enabled:!busy,decoration:InputDecoration(labelText:profileFields[key]),maxLines:key=='address'||key=='quotation_terms'||key.endsWith('_notes')?3:1,
    validator:(v){
      if((key=='short_name'||key=='legal_name')&&(v??'').trim().isEmpty)return 'Required';
      if(key=='short_name'&&(v??'').trim().length>100)return 'Maximum 100 characters';
      if(key=='trn'&&(v??'').trim().isNotEmpty&&!RegExp(r'^\d{15}$').hasMatch(v!.trim()))return 'Enter 15 digits or leave blank';
      if(key.endsWith('_subject')&&(v??'').trim().length>250)return 'Maximum 250 characters';
      if(key.endsWith('_notes')&&(v??'').trim().length>5000)return 'Maximum 5000 characters';
      if(key=='additional_units'&&((v??'').length>1000||((v??'').trim().isNotEmpty&&v!.split(',').any((u)=>normalizeDocumentUnit(u)==null))))return 'Use comma-separated unit names, up to 20 characters each';
      return null;
    },
  );
  Widget fieldGrid(List<String> keys)=>LayoutBuilder(builder:(context,c){
    final wide=c.maxWidth>=640;
    final width=wide?(c.maxWidth-16)/2:c.maxWidth;
    return Wrap(spacing:16,runSpacing:18,children:[
      for(final key in keys)SizedBox(width:key=='address'||key=='quotation_terms'?c.maxWidth:width,child:profileField(key)),
    ]);
  });
  Widget profile()=>Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    EditorPanel(title:'Company identity',description:'Legal name, trading name and VAT registration used for future documents.',child:fieldGrid(['short_name','legal_name','trn'])),
    const SizedBox(height:18),
    EditorPanel(title:'Contact & document address',description:'Primary contact information and the exact address printed on new documents.',child:fieldGrid(['phone','email','address'])),
    const SizedBox(height:18),
    BusinessProfileFields(draft:business,trn:fields['trn']!,printAddress:fields['address']!,enabled:!busy),
    const SizedBox(height:18),
    EditorPanel(title:'Bank details',description:'Payment information printed on applicable documents.',child:fieldGrid(['bank_name','bank_account_name','bank_account_number','iban','bank_branch'])),
    const SizedBox(height:18),
    Align(alignment:Alignment.centerRight,child:FilledButton.icon(onPressed:busy?null:()=>saveProfile(),icon:const Icon(Icons.save_outlined),label:const Text('Save company details'))),
  ]));
  Widget defaultField(String key)=>Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Expanded(child:profileField(key)),
    IconButton(tooltip:'Clear default',onPressed:busy?null:()=>setState(()=>fields[key]!.clear()),icon:const Icon(Icons.delete_outline)),
  ]);
  Widget unitsPanel(){
    final custom=parseDocumentUnits(fields['additional_units']!.text).where((u)=>!standardDocumentUnits.contains(u)).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Wrap(spacing:8,runSpacing:8,children:[
        for(final u in standardDocumentUnits)Chip(label:Text(u)),
        for(final u in custom)InputChip(label:Text(u),onDeleted:busy?null:()=>setState((){custom.remove(u);fields['additional_units']!.text=custom.join(', ');})),
      ]),
      const SizedBox(height:12),
      OutlinedButton.icon(onPressed:busy?null:()async{
        var input='';
        final value=await showDialog<String>(context:context,builder:(context)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
          title:const Text('Add unit'),content:TextField(autofocus:true,maxLength:20,decoration:const InputDecoration(labelText:'Unit name'),onChanged:(v)=>update(()=>input=v)),
          actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:normalizeDocumentUnit(input)==null?null:()=>Navigator.pop(context,normalizeDocumentUnit(input)),child:const Text('Add'))],
        )));
        if(value==null||!mounted)return;
        final next={...custom,value}.where((u)=>!standardDocumentUnits.contains(u)).join(', ');
        if(next.length>1000){actionFeedback(context,'Custom units exceed the allowed length.');return;}
        setState(()=>fields['additional_units']!.text=next);
      },icon:const Icon(Icons.add),label:const Text('Add unit')),
      const SizedBox(height:8),const Text('Standard units stay available. Save document defaults to apply changes.'),
    ]);
  }
  Widget servicesAndDefaults()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    ServicesPanel(key:ValueKey('services-${widget.companyId}-$servicesRefresh'),companyId:widget.companyId),
    const SizedBox(height:18),
    Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      EditorPanel(title:'Quotation defaults',description:'Automatically filled when creating a new quotation. You can edit each document before issuing it.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        defaultField('quotation_subject'),const SizedBox(height:12),
        defaultField('quotation_notes'),const SizedBox(height:12),
        defaultField('quotation_terms'),
      ])),
      const SizedBox(height:18),
      EditorPanel(title:'Invoice defaults',description:'Automatically filled in new standalone invoices. Linked invoices retain the quotation subject.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        defaultField('invoice_subject'),const SizedBox(height:12),
        defaultField('invoice_notes'),
      ])),
      const SizedBox(height:18),
      EditorPanel(title:'Additional units',description:'Available for services and new documents.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        unitsPanel(),
      ])),
      const SizedBox(height:18),
      Align(alignment:Alignment.centerRight,child:FilledButton.icon(onPressed:busy?null:()=>saveProfile(defaultsOnly:true),icon:const Icon(Icons.save_outlined),label:const Text('Save document defaults'))),
    ])),
    const SizedBox(height:18),
    ManagedWordingPanel(key:ValueKey('wording-${widget.companyId}'),companyId:widget.companyId,enabled:!busy,defaults:{for(final k in serviceDefaultKeys)if(k!='additional_units')k:fields[k]!},onDefaultChanged:()=>setState((){})),
  ]);
  Widget sequenceCard(String key){
    final n=int.tryParse(numbers[key]!.text);
    final valid=n!=null&&n>0&&n<=999999999&&n>(floor[key]??0);
    return Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:Colors.white,border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(numberKinds[key]!,style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:12),
      TextField(controller:numbers[key],enabled:!busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Next number'),onChanged:(_)=>setState((){})),
      const SizedBox(height:12),
      Text('Next document',style:Theme.of(context).textTheme.bodySmall),
      Text(valid?numberPreview(key,year,n):'Enter a valid next number',style:const TextStyle(color:ErpStyle.brand,fontWeight:FontWeight.w700,fontSize:18)),
      const SizedBox(height:8),Text('Last issued: ${floor[key]??0}'),
      const SizedBox(height:14),Align(alignment:Alignment.centerRight,child:OutlinedButton(onPressed:busy||!valid?null:()=>saveNumber(key),child:const Text('Save sequence'))),
    ]));
  }
  Widget numbering()=>EditorPanel(title:'Document numbering',description:'Separate sequences per company and year. Invoice and tax invoice share one sequence. Drafts do not reserve document numbers.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Align(alignment:Alignment.centerLeft,child:SizedBox(width:220,child:InputDecorator(decoration:const InputDecoration(labelText:'Document year'),child:DropdownButtonHideUnderline(child:DropdownButton<int>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:year,isExpanded:true,isDense:true,
      items:[for(var y=2000;y<=2099;y++)DropdownMenuItem(value:y,child:Text('$y'))],
      onChanged:busy||sequenceLoading?null:(v){if(v!=null){setState(()=>year=v);loadSequences();}},
    ))))),
    const SizedBox(height:20),
    if(sequenceLoading)const LinearProgressIndicator()
    else if(sequenceError!=null)Column(children:[Text(sequenceError!),OutlinedButton(onPressed:loadSequences,child:const Text('Reload numbering'))])
    else LayoutBuilder(builder:(context,c){
      final columns=c.maxWidth>=640?2:1;
      return Wrap(spacing:16,runSpacing:16,children:[
        for(final key in numberKinds.keys)SizedBox(width:(c.maxWidth-16*(columns-1))/columns,child:sequenceCard(key)),
      ]);
    }),
  ]));
  @override
  Widget build(BuildContext context){
    if(loading)return const WorkspaceLoadingPanel(title:'Loading company settings');
    if(!ready)return EditorPanel(title:'Settings unavailable',child:Column(children:[Text(message??'Settings unavailable'),OutlinedButton(onPressed:load,child:const Text('Retry'))]));
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      EditorPanel(title:'Company settings',description:'Changes apply only to the active company.',child:Wrap(spacing:10,runSpacing:8,children:[
        for(final t in settingsSections)ChoiceChip(showCheckmark:false,label:Text(t),selected:section==t,onSelected:busy?null:(_)=>setState((){section=t;message=null;})),
      ])),
      if(busy)const LinearProgressIndicator(),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800))),
      const SizedBox(height:18),
      if(section=='Company profile')profile()
      else if(section=='Document numbering')numbering()
      else if(section=='Services & rates')servicesAndDefaults()
      else if(section=='Document designer')DocumentDesignerPanel(key:ValueKey(widget.companyId),companyId:widget.companyId)
      else PrivateFilesPanel(key:ValueKey(widget.companyId),companyId:widget.companyId),
    ]);
  }
}

