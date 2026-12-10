import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'private_files.dart';
import 'quotations_workspace.dart';
import 'invoices_workspace.dart';
import 'payments_workspace.dart';
import 'expenses_workspace.dart';
import 'report_workspace.dart';

typedef Record = Map<String, dynamic>;
const projectStatuses = <String,String>{
  'enquiry':'Enquiry','ongoing':'Ongoing','on_hold':'On hold','completed':'Completed','cancelled':'Cancelled',
};
const projectTabs = ['Overview','Quotations','Variations','Invoices','Tax invoices','Payments','Material expenses','Drawings & documents'];

String newRecordId() {
  final r=Random.secure();
  final bytes=List<int>.generate(16,(_)=>r.nextInt(256));
  bytes[6]=(bytes[6]&15)|64;
  bytes[8]=(bytes[8]&63)|128;
  final hex=bytes.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}

class RecordsWorkspace extends StatefulWidget {
  const RecordsWorkspace({super.key,required this.companyId,required this.projectsMode});
  final int companyId;
  final bool projectsMode;
  @override
  State<RecordsWorkspace> createState()=>_RecordsWorkspaceState();
}
class _RecordsWorkspaceState extends State<RecordsWorkspace> {
  final client=Supabase.instance.client;
  final search=TextEditingController();
  List<Record> customers=[],projects=[],contacts=[];
  String? selectedId,error;
  String activeTab='Overview';
  bool loading=true;
  int generation=0;
  int get companyId=>widget.companyId;
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<List<Record>> fetchAll(String table) async {
    final out=<Record>[];
    for(int offset=0;;offset+=500){
      final page=await client.from(table).select().eq('company_id',companyId).order('id').range(offset,offset+499);
      out.addAll(page);
      if(page.length<500)break;
    }
    return out;
  }
  Future<void> load() async {
    final run=++generation;
    setState((){loading=true;error=null;});
    try{
      final lists=await Future.wait([fetchAll('erp_customers'),fetchAll('erp_projects'),fetchAll('erp_customer_contacts')]);
      if(!mounted||run!=generation)return;
      for(final rows in lists){rows.sort((a,b)=>(a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase()));}
      setState((){customers=lists[0];projects=lists[1];contacts=lists[2];loading=false;});
    }catch(_){
      if(mounted&&run==generation)setState((){loading=false;error='Could not load company records. Retry.';});
    }
  }
  String customerName(Object? id){
    for(final c in customers){if(c['id']==id)return c['name'] as String;}
    return 'Customer unavailable';
  }
  Record? get selected {
    final list=widget.projectsMode?projects:customers;
    for(final row in list){if(row['id']==selectedId)return row;}
    return null;
  }
  Future<void> edit(String table,{Record? row,String? customerId}) async {
    final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>RecordEditor(
      companyId:companyId,table:table,customers:customers,row:row,customerId:customerId,
    ));
    if(saved==true&&mounted)await load();
  }
  Widget tile(Record row){
    final project=widget.projectsMode;
    final info=project?'${row['project_number']} · ${customerName(row['customer_id'])}':(row['customer_type']=='company'?'Company':'Individual');
    return Card(child:InkWell(borderRadius:BorderRadius.circular(12),onTap:()=>setState((){selectedId=row['id'] as String;activeTab='Overview';}),
      child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(project?Icons.folder_outlined:Icons.person_outline,color:const Color(0xFF853749)),
        const SizedBox(height:12),Text(row['name'] as String,style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:6),Text(info),
        const SizedBox(height:8),
        if(project)Text(projectStatuses[row['status']]??'Unknown',style:const TextStyle(fontWeight:FontWeight.w700))
        else Text('${projects.where((p)=>p['customer_id']==row['id']).length} projects'),
      ]))));
  }
  Widget grid(List<Record> rows)=>LayoutBuilder(builder:(context,c){
    final columns=c.maxWidth>=850?3:c.maxWidth>=520?2:1;
    return Wrap(spacing:12,runSpacing:12,children:[
      for(final row in rows)SizedBox(width:(c.maxWidth-(columns-1)*12)/columns,child:tile(row)),
    ]);
  });
  Widget details(Record row){
    final project=widget.projectsMode;
    final id=row['id'] as String;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:()=>setState(()=>selectedId=null),icon:const Icon(Icons.arrow_back),label:Text(project?'All projects':'All customers'))),
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:8,children:[
        Text(row['name'] as String,style:Theme.of(context).textTheme.headlineMedium),
        OutlinedButton.icon(onPressed:()=>edit(project?'erp_projects':'erp_customers',row:row),icon:const Icon(Icons.edit_outlined),label:const Text('Edit details')),
      ]),
      const SizedBox(height:12),
      if(project)...[
        Text('${row['project_number']} · ${customerName(row['customer_id'])}'),
        const SizedBox(height:12),
        Wrap(spacing:6,runSpacing:6,children:[
          for(final tab in projectTabs)ChoiceChip(label:Text(tab),selected:activeTab==tab,onSelected:(_)=>setState(()=>activeTab=tab)),
        ]),
        const SizedBox(height:14),
        if(activeTab=='Drawings & documents') PrivateFilesPanel(key:ValueKey(id),companyId:companyId,projectId:id)
        else if(activeTab=='Quotations'||activeTab=='Variations') QuotationsWorkspace(key:ValueKey('$id-$activeTab'),companyId:companyId,projectId:id,kind:activeTab=='Quotations'?'quotation':'variation',projectLabel:'${row['project_number']} · ${row['name']}',customerLabel:customerName(row['customer_id']))
        else if(activeTab=='Invoices'||activeTab=='Tax invoices') InvoicesWorkspace(key:ValueKey('$id-$activeTab'),companyId:companyId,projectId:id,kind:activeTab=='Invoices'?'invoice':'tax_invoice',projectLabel:'${row['project_number']} · ${row['name']}',customerLabel:customerName(row['customer_id']))
        else if(activeTab=='Payments') PaymentsWorkspace(key:ValueKey('$id-payments'),companyId:companyId,projectId:id,customerId:row['customer_id'] as String)
        else if(activeTab=='Material expenses') ExpensesWorkspace(key:ValueKey('$id-material'),companyId:companyId,projectId:id)
        else Card(child:Padding(padding:const EdgeInsets.all(20),child:activeTab=='Overview'?Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Status: ${projectStatuses[row['status']]}'),
          const SizedBox(height:8),Text('LPO: ${(row['lpo_number'] as String).isEmpty?'Not received / not required':row['lpo_number']}'),
          const SizedBox(height:8),FinancialWorkspace(key:ValueKey('$id-summary'),companyId:companyId,companyName:'',projectId:id),
        ]):Text('$activeTab will be enabled in its respective milestone.'))),
      ]else...[
        Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          for(final entry in const {'address':'Address','trn':'TRN','phone':'Phone','email':'Email'}.entries)
            Padding(padding:const EdgeInsets.only(bottom:6),child:Text('${entry.value}: ${(row[entry.key] as String).isEmpty?'—':row[entry.key]}')),
        ]))),
        const SizedBox(height:12),
        Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
          Text('Contact persons',style:Theme.of(context).textTheme.titleLarge),
          FilledButton.icon(onPressed:()=>edit('erp_customer_contacts',customerId:id),icon:const Icon(Icons.add),label:const Text('Add contact')),
        ]),
        for(final c in contacts.where((c)=>c['customer_id']==id))
          Card(child:ListTile(title:Text(c['name'] as String),subtitle:Text([c['designation'],c['phone'],c['email']].where((v)=>v.toString().isNotEmpty).join(' · ')),
            trailing:IconButton(icon:const Icon(Icons.edit_outlined),onPressed:()=>edit('erp_customer_contacts',row:c,customerId:id)))),
        const SizedBox(height:16),Text('Projects',style:Theme.of(context).textTheme.titleLarge),
        for(final p in projects.where((p)=>p['customer_id']==id))
          Card(child:ListTile(title:Text(p['name'] as String),subtitle:Text(p['project_number'] as String))),
        const SizedBox(height:16),PaymentsWorkspace(key:ValueKey('$id-statement'),companyId:companyId,customerId:id,statementOnly:true),
      ],
    ]);
  }
  @override
  Widget build(BuildContext context){
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    if(error!=null)return Column(children:[Text(error!),OutlinedButton(onPressed:load,child:const Text('Retry'))]);
    final row=selected;
    if(row!=null)return details(row);
    final list=widget.projectsMode?projects:customers;
    final query=search.text.trim().toLowerCase();
    final visible=list.where((r)=>'${r['name']} ${r['project_number']??''} ${widget.projectsMode?customerName(r['customer_id']):r['phone']??''}'.toLowerCase().contains(query)).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:12,children:[
        Text('${list.length} ${widget.projectsMode?'projects':'customers'}'),
        FilledButton.icon(onPressed:widget.projectsMode&&customers.isEmpty?null:()=>edit(widget.projectsMode?'erp_projects':'erp_customers'),
          icon:const Icon(Icons.add),label:Text(widget.projectsMode?'New project':'New customer')),
        IconButton(tooltip:'Refresh',onPressed:load,icon:const Icon(Icons.refresh)),
      ]),
      if(widget.projectsMode&&customers.isEmpty)const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('Create a customer in Customers before adding a project.')),
      const SizedBox(height:12),
      TextField(controller:search,decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Search'),onChanged:(_)=>setState((){})),
      const SizedBox(height:16),
      if(visible.isEmpty)Card(child:Padding(padding:const EdgeInsets.all(24),child:Text(list.isEmpty?'No records yet.':'No matching records.')))
      else grid(visible),
    ]);
  }
}

class RecordEditor extends StatefulWidget {
  const RecordEditor({super.key,required this.companyId,required this.table,required this.customers,this.row,this.customerId});
  final int companyId;
  final String table;
  final List<Record> customers;
  final Record? row;
  final String? customerId;
  @override
  State<RecordEditor> createState()=>_RecordEditorState();
}
class _RecordEditorState extends State<RecordEditor> {
  final client=Supabase.instance.client;
  final form=GlobalKey<FormState>();
  late final String id=widget.row?['id'] as String? ?? newRecordId();
  bool busy=false;
  String? error;
  String get table=>widget.table;
  bool get isProject=>table=='erp_projects';
  bool get isContact=>table=='erp_customer_contacts';
  late final fields=<String,String>{
    'name':isProject?'Project name':isContact?'Contact name':'Customer name',
    if(isProject)'lpo_number':'LPO number (optional)',
    if(!isProject&&!isContact)...{'address':'Address','trn':'TRN'},
    if(!isProject)...{'phone':'Phone','email':'Email'},
    if(isContact)'designation':'Designation',
  };
  late final controllers={for(final key in fields.keys)key:TextEditingController(text:widget.row?[key]?.toString()??'')};
  late String status=widget.row?['status'] as String? ?? 'enquiry';
  late String type=widget.row?['customer_type'] as String? ?? 'company';
  late String? customer=widget.row?['customer_id'] as String? ?? widget.customerId;
  @override
  void dispose(){for(final c in controllers.values){c.dispose();}super.dispose();}
  Future<void> save() async {
    if(busy||!(form.currentState?.validate()??false))return;
    if((isProject||isContact)&&customer==null){setState(()=>error='Select a customer.');return;}
    final payload=<String,dynamic>{for(final entry in controllers.entries)entry.key:entry.value.text.trim(),
      if(isProject)'status':status,if(!isProject&&!isContact)'customer_type':type};
    setState((){busy=true;error=null;});
    try{
      if(widget.row!=null){
        await client.from(table).update(payload).eq('company_id',widget.companyId).eq('id',id).select('id').single();
      }else{
        // Reuse the request ID after a failed response, so retry cannot create a duplicate project.
        final existing=await client.from(table).select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
        if(existing==null){
          await client.from(table).insert({...payload,'id':id,'company_id':widget.companyId,if(isProject||isContact)'customer_id':customer}).select('id').single();
        }
      }
      if(mounted)Navigator.pop(context,true);
    }catch(_){
      if(mounted)setState(()=>error='Save could not be confirmed. Retry to check the same record, or close and refresh.');
    }finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:Text('${widget.row==null?'New':'Edit'} ${isProject?'project':isContact?'contact':'customer'}'),
    content:SizedBox(width:480,child:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(isProject&&widget.row==null) DropdownButtonFormField<String>(
        value:customer, isExpanded:true, decoration:const InputDecoration(labelText:'Customer'),
        items:widget.customers.map((c)=>DropdownMenuItem<String>(value:c['id'] as String,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))).toList(),
        onChanged:busy?null:(v)=>setState(()=>customer=v),validator:(v)=>v==null?'Select customer':null,
      ),
      if(!isProject&&!isContact)DropdownButtonFormField<String>(
        value:type,decoration:const InputDecoration(labelText:'Customer type'),
        items:const [DropdownMenuItem(value:'company',child:Text('Company')),DropdownMenuItem(value:'individual',child:Text('Individual'))],
        onChanged:busy?null:(v)=>setState(()=>type=v!),
      ),
      for(final entry in fields.entries)Padding(padding:const EdgeInsets.only(top:12),child:TextFormField(
        controller:controllers[entry.key],enabled:!busy,decoration:InputDecoration(labelText:entry.value),
        maxLines:entry.key=='address'?2:1,
        validator:(v){
          final text=(v??'').trim();
          if(entry.key=='name'&&(text.isEmpty||text.length>(isContact?200:250)))return 'Enter a valid name';
          if(entry.key=='trn'&&text.isNotEmpty&&!RegExp(r'^\d{15}$').hasMatch(text))return 'TRN must contain 15 digits';
          return null;
        },
      )),
      if(isProject)...[
        const SizedBox(height:12),
        DropdownButtonFormField<String>(value:status,decoration:const InputDecoration(labelText:'Status'),
          items:projectStatuses.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:busy?null:(v)=>setState(()=>status=v!)),
        if(widget.row==null)const Padding(padding:EdgeInsets.only(top:8),child:Text('Project number is assigned automatically when saved.')),
      ],
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:const TextStyle(color:Colors.red))),
    ])))),
    actions:[
      TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),
      FilledButton(onPressed:busy?null:save,child:Text(busy?'Saving…':'Save')),
    ],
  ));
}
