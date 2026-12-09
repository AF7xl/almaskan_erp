import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'private_files.dart';
import 'service_catalog.dart';

const profileFields = <String,String>{
  'short_name':'Company display name', 'legal_name':'Legal company name',
  'address':'Address', 'trn':'TRN', 'phone':'Telephone', 'email':'Email',
  'bank_name':'Bank name', 'bank_account_name':'Account name',
  'bank_account_number':'Account number', 'iban':'IBAN', 'bank_branch':'Branch',
  'quotation_terms':'Default quotation terms',
};
const numberKinds = <String,String>{
  'quotation':'Quotation', 'invoice':'Invoice / Tax invoice', 'project':'Project', 'receipt':'Receipt voucher',
};
const numberPrefixes = <String,String>{'quotation':'QT','invoice':'INV','project':'PRJ','receipt':'RV'};
String numberPreview(String kind,int year,int number) =>
  '${numberPrefixes[kind]}-${(year%100).toString().padLeft(2,'0')}-${number.toString().padLeft(kind=='project'?3:2,'0')}';

class CompanySettings extends StatefulWidget {
  const CompanySettings({super.key,required this.companyId,required this.onSaved});
  final int companyId;
  final ValueChanged<Map<String,dynamic>> onSaved;
  @override
  State<CompanySettings> createState()=>_CompanySettingsState();
}

class _CompanySettingsState extends State<CompanySettings> {
  final client=Supabase.instance.client;
  final fields={for(final key in profileFields.keys) key:TextEditingController()};
  final numbers={for(final key in numberKinds.keys) key:TextEditingController()};
  final form=GlobalKey<FormState>();
  final floor=<String,int>{};
  final existing=<String>{};
  late int year=DateTime.now().toUtc().add(const Duration(hours:4)).year;
  bool loading=true,busy=false,ready=false;
  String? message;
  bool failed=false;
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){
    for(final c in [...fields.values,...numbers.values]) {c.dispose();}
    super.dispose();
  }
  Future<void> load() async {
    setState(() {loading=true;ready=false;message=null;});
    try {
      final profile=await client.from('erp_company').select(profileFields.keys.join(',')).eq('id',widget.companyId).single();
      final rows=await client.from('erp_numbering').select('kind,next_number,last_issued').eq('company_id',widget.companyId).eq('document_year',year);
      if(!mounted) return;
      for(final entry in fields.entries){entry.value.text=profile[entry.key] as String? ?? '';}
      floor.clear();existing.clear();
      for(final key in numberKinds.keys){numbers[key]!.text='1';floor[key]=0;}
      for(final row in rows){
        final key=row['kind'] as String;
        existing.add(key);floor[key]=(row['last_issued'] as num).toInt();
        numbers[key]!.text=row['next_number'].toString();
      }
      setState(() {loading=false;ready=true;});
    }catch(_){
      if(mounted) setState((){loading=false;failed=true;message='Could not load settings. Retry.';});
    }
  }
  Future<void> saveProfile() async {
    if(busy || !ready || !(form.currentState?.validate()??false)) return;
    final payload={for(final e in fields.entries)e.key:e.value.text.trim()};
    setState((){busy=true;message=null;});
    try{
      final result=await client.from('erp_company').update(payload).eq('id',widget.companyId).select('id,short_name,legal_name').single();
      if(!mounted)return;
      widget.onSaved(result);
      setState((){failed=false;message='Company details saved.';});
    }catch(_){
      if(mounted)setState((){failed=true;message='Could not save company details. Check permissions and values.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> saveNumber(String kind) async {
    final n=int.tryParse(numbers[kind]!.text.trim());
    if(busy || !ready) return;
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
    }catch(_){
      if(mounted)setState((){failed=true;message='Could not save numbering. Reload settings; a number may already have been issued.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Widget panel(Widget child)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:child));
  @override
  Widget build(BuildContext context){
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    if(!ready)return Column(children:[Text(message??'Settings unavailable'),OutlinedButton(onPressed:load,child:const Text('Retry'))]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(message!=null) Padding(padding:const EdgeInsets.only(bottom:12),child:Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800))),
      panel(Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Company profile',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:6),const Text('Saved separately for the selected company.'),
        for(final e in profileFields.entries) Padding(padding:const EdgeInsets.only(top:12),child:TextFormField(
          controller:fields[e.key],enabled:!busy,decoration:InputDecoration(labelText:e.value),
          maxLines:e.key=='address'||e.key=='quotation_terms'?3:1,
          validator:(v){
            if((e.key=='short_name'||e.key=='legal_name')&&(v??'').trim().isEmpty)return 'Required';
            if(e.key=='short_name'&&(v??'').trim().length>100)return 'Maximum 100 characters';
            if(e.key=='trn'&&(v??'').trim().isNotEmpty&&!RegExp(r'^\d{15}$').hasMatch(v!.trim()))return 'Enter 15 digits or leave blank';
            return null;
          },
        )),
        const SizedBox(height:16),FilledButton(onPressed:busy?null:saveProfile,child:const Text('Save company details')),
      ]))),
      const SizedBox(height:16),
      panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Document numbering',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:6),const Text('Invoice and tax invoice share one sequence. Numbers are reserved only when documents are issued in later milestones.'),
        const SizedBox(height:12),
        DropdownButton<int>(value:year,isExpanded:true,
          items:[for(var y=2000;y<=2099;y++)DropdownMenuItem(value:y,child:Text('$y'))],
          onChanged:busy?null:(v){if(v!=null){setState(()=>year=v);load();}}),
        for(final e in numberKinds.entries) ...[
          const SizedBox(height:14),
          Text(e.value,style:const TextStyle(fontWeight:FontWeight.w700)),
          const SizedBox(height:6),
          TextField(controller:numbers[e.key],enabled:!busy,keyboardType:TextInputType.number,
            decoration:const InputDecoration(labelText:'Next number'),onChanged:(_)=>setState((){})),
          const SizedBox(height:4),
          Text('Next: ${numberPreview(e.key,year,int.tryParse(numbers[e.key]!.text)??0)} · Last issued: ${floor[e.key]}'),
          Align(alignment:Alignment.centerRight,child:OutlinedButton(onPressed:busy?null:()=>saveNumber(e.key),child:const Text('Save sequence'))),
        ],
      ])),
      const SizedBox(height:12),ServicesPanel(key:ValueKey(widget.companyId),companyId:widget.companyId),
      const SizedBox(height:12),PrivateFilesPanel(companyId:widget.companyId),
    ]);
  }
}
