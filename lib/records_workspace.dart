import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'private_files.dart';
import 'quotations_workspace.dart';
import 'invoices_workspace.dart';
import 'payments_workspace.dart';
import 'expenses_workspace.dart';
import 'report_workspace.dart';
import 'report_export.dart';
import 'quote_math.dart';
import 'estimation_workspace.dart';
import 'lpo_workspace.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';
import 'record_actions.dart';
import 'business_profile_fields.dart';
import 'infit_assistant.dart';

typedef Record = Map<String, dynamic>;
const projectStatuses = <String,String>{
  'enquiry':'Enquiry','ongoing':'Ongoing','on_hold':'On hold','completed':'Completed','cancelled':'Cancelled',
};
const smeModulesEnabled = bool.fromEnvironment('ERP_SME_MODULES', defaultValue: true);
const projectTabs = ['Overview',if(smeModulesEnabled)'Estimation & BOQ','Quotations',if(smeModulesEnabled)'LPOs','Variations','Invoices','Tax invoices','Payments','Material expenses','Drawings & documents'];

String newRecordId() {
  final r=Random.secure();
  final bytes=List<int>.generate(16,(_)=>r.nextInt(256));
  bytes[6]=(bytes[6]&15)|64;
  bytes[8]=(bytes[8]&63)|128;
  final hex=bytes.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}

/// PostgREST may expose the SQLSTATE or only the HTTP conflict status.
String recordDeletionError(bool project,PostgrestException error){
  final label=project?'project':'customer';
  final message=error.message.toLowerCase();
  if(error.code=='23503'||error.code=='409'||message.contains('linked documents')||message.contains('linked projects')||message.contains('foreign key constraint')){
    return project?'This project has linked quotations, invoices (including drafts), material expenses, expense history or files. Linked records must be retained to protect your accounts. Only unused projects can be deleted.':'This customer has linked projects or payments. Only unused customers can be deleted.';
  }
  if(error.code=='42501'||error.code=='401'||error.code=='403'||message.contains('company access denied')||message.contains('permission denied')){
    return 'You do not have permission to delete this $label in the selected company. Sign in with an active company administrator account.';
  }
  return 'Deletion was not confirmed. Refresh the list and check the record before trying again.';
}

typedef RecordDeleter=Future<void> Function(String table,int companyId,String id);
typedef RecordsLoader=Future<List<Record>> Function(String table,int companyId);
typedef RecordReportLoader=Future<ReportRow> Function(int companyId,String start,String end);
class RecordsWorkspace extends StatefulWidget {
  const RecordsWorkspace({super.key,required this.companyId,required this.projectsMode,this.loader,this.reportLoader=loadFinancialReport,this.initialProjectId,this.initialTab,this.onProjectSelection,this.onOpenProject,this.deleter});
  final int companyId;
  final bool projectsMode;
  final RecordsLoader? loader;
  final RecordDeleter? deleter;
  final RecordReportLoader reportLoader;
  final String? initialProjectId,initialTab;
  final ValueChanged<String?>? onProjectSelection;
  final ValueChanged<String>? onOpenProject;
  @override
  State<RecordsWorkspace> createState()=>_RecordsWorkspaceState();
}
class _RecordsWorkspaceState extends State<RecordsWorkspace> {
  final search=TextEditingController();
  List<Record> customers=[],projects=[],contacts=[];
  String? selectedId,error;
  String activeTab='Overview',statusFilter='all',typeFilter='all';
  bool gridMode=true,deleting=false,showRemoved=false;
  Set<String> removedProjects={},removedCustomers={};
  bool isRemoved(Record row)=>widget.projectsMode?(removedProjects.contains(row['id'])||removedCustomers.contains(row['customer_id'])):removedCustomers.contains(row['id']);
  Map<String,ReportRow> projectFinance={},customerFinance={};
  bool financialLoading=true,financialFailed=false;
  bool loading=true;
  int generation=0;
  int get companyId=>widget.companyId;
  @override
  void initState(){super.initState();selectedId=widget.initialProjectId;if(widget.projectsMode&&projectTabs.contains(widget.initialTab))activeTab=widget.initialTab!;load();}
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<List<Record>> fetchAll(String table) async {
    if(widget.loader!=null)return widget.loader!(table,companyId);
    final client=Supabase.instance.client;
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
    setState((){loading=true;error=null;financialLoading=true;financialFailed=false;projectFinance={};customerFinance={};});
    try{
      final lists=await Future.wait([fetchAll('erp_customers'),fetchAll('erp_projects'),fetchAll('erp_customer_contacts')]);
      final removed=widget.loader!=null?<Set<String>>[{},{}]:await Future.wait([loadRemovedRecords(companyId,'erp_projects'),loadRemovedRecords(companyId,'erp_customers')]);
      if(!mounted||run!=generation)return;
      removedProjects=removed[0];removedCustomers=removed[1];
      for(var i=0;i<lists.length;i++){lists[i]=List<Record>.of(lists[i]);}
      for(final rows in lists){rows.sort((a,b)=>(a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase()));}
      setState((){customers=lists[0];projects=lists[1];contacts=lists[2];loading=false;});
      await loadBalances(run);
    }catch(_){
      if(mounted&&run==generation)setState((){loading=false;error='We couldn’t load your records. Please try again.';});
    }
  }
  Future<void> loadBalances(int run) async{
    final d=DateTime.now().toUtc().add(const Duration(hours:4)).toIso8601String().split('T').first;
    try{
      final r=await widget.reportLoader(companyId,d,d);
      if(!mounted||run!=generation)return;
      setState((){
        projectFinance={for(final p in reportRows(r,'projects'))p['id'].toString():p};
        customerFinance={for(final c in reportRows(r,'customers'))c['id'].toString():c};
        financialLoading=false;
      });
    }catch(_){if(mounted&&run==generation)setState((){financialLoading=false;financialFailed=true;});}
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
      companyId:companyId,table:table,customers:customers.where((c)=>!removedCustomers.contains(c['id'])||c['id']==row?['customer_id']).toList(),row:row,customerId:customerId,
    ));
    if(saved==true&&mounted){await load();if(mounted)actionFeedback(context,'Record saved successfully.');}
  }
  Future<void> deleteRecord(Record row) async{
    if(deleting)return;
    final project=widget.projectsMode;
    final label=project?'project':'customer';
    final table=project?'erp_projects':'erp_customers';
    setState(()=>deleting=true);
    try{
      final confirm=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
        scrollable:true,icon:Icon(Icons.delete_outline,color:Theme.of(context).colorScheme.error),title:Text('Delete $label?'),
        content:Text('Permanently remove "${row['name']}" from the active register? Unused records are deleted. Linked records are archived, and removing a customer also hides its projects from active registers. Zero-value archived records are excluded from current reports. Actual financial history remains until properly corrected.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:()=>Navigator.pop(context,true),child:const Text('Delete permanently'))],
      ));
      if(confirm!=true||!mounted)return;
      final id=row['id'] as String;
      bool retained=false;
      if(widget.deleter!=null){
        await widget.deleter!(table,companyId,id);
      }else{
        try{
          final result=await Supabase.instance.client.from(table).delete().eq('company_id',companyId).eq('id',id).select('id').maybeSingle();
          if(result==null)throw StateError('Deletion not confirmed');
        }on PostgrestException catch(e){
          if(e.code!='23503'&&e.code!='409'&&!e.message.toLowerCase().contains('linked'))rethrow;
          await retainRemovedRecord(companyId,table,id);
          retained=true;
        }
      }
      if(!mounted)return;
      if(selectedId==id)setState(()=>selectedId=null);
      await load();
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(retained?'Removed from active register and counts. Actual financial history retained.':'${project?'Project':'Customer'} deleted successfully.')));
    }on PostgrestException catch(e){
      if(mounted){
        final explanation=recordDeletionError(project,e);
        await showDialog<void>(context:context,builder:(context)=>AlertDialog(
          title:Text('Cannot delete $label'),
          content:Text(explanation),
          actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('OK'))],
        ));
      }
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Deletion not confirmed. Refresh the register before retrying.')));
    }finally{if(mounted)setState(()=>deleting=false);}
  }
  Widget recordActions(Record row)=>PopupMenuButton<String>(
    tooltip:'Actions for ${row['name']}',enabled:!deleting,
    onSelected:(action){if(action=='edit'){edit(widget.projectsMode?'erp_projects':'erp_customers',row:row);}else if(action=='delete'){deleteRecord(row);}},
    itemBuilder:(context)=>[
      if(!isRemoved(row))const PopupMenuItem(value:'edit',child:Row(children:[Icon(Icons.edit_outlined,size:18),SizedBox(width:12),Text('Edit details')])),
      if(!isRemoved(row))PopupMenuItem(value:'delete',child:Row(children:[Icon(Icons.delete_outline,size:18,color:Theme.of(context).colorScheme.error),const SizedBox(width:12),Text(widget.projectsMode?'Delete project':'Delete customer',style:TextStyle(color:Theme.of(context).colorScheme.error))])),
    ],
  );
  String display(Object? value)=>value==null||value.toString().trim().isEmpty?'—':value.toString();
  String balance(Record row,String field,{required bool project}){
    final r=(project?projectFinance:customerFinance)[row['id'].toString()];
    if(r==null||r[field]==null)return '—';
    return 'AED ${quoteMoney(reportFils(r[field]))}';
  }
  List<Record> customerProjects(Record row)=>projects.where((p)=>p['customer_id']==row['id']&&(removedCustomers.contains(row['id'])||!removedProjects.contains(p['id']))).toList();
  void open(Record row){setState((){selectedId=row['id'] as String;activeTab=widget.projectsMode&&projectTabs.contains(widget.initialTab)?widget.initialTab!:'Overview';});if(widget.projectsMode)widget.onProjectSelection?.call(selectedId);}
  Widget statusChip(Object? value){
    final label=projectStatuses[value]??'Unknown';
    final color=switch(value){'ongoing'=>const Color(0xFF176D54),'completed'=>const Color(0xFF315D91),'on_hold'=>const Color(0xFF9A651B),'cancelled'=>const Color(0xFF8A4545),_=>ErpStyle.muted};
    return Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(8)),child:Text(label,style:TextStyle(color:color,fontSize:12,fontWeight:FontWeight.w700)));
  }
  Widget labelValue(String label,String value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
    Text(label,style:Theme.of(context).textTheme.bodySmall),const SizedBox(height:5),Text(value,style:const TextStyle(fontWeight:FontWeight.w700)),
  ]);
  Widget tile(Record row){
    final project=widget.projectsMode;
    return Card(child:InkWell(borderRadius:BorderRadius.circular(ErpStyle.radius),onTap:()=>open(row),child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Icon(project?Icons.folder_open_outlined:Icons.business_outlined,color:ErpStyle.brand),const Spacer(),if(project)statusChip(row['status']) else Text(row['customer_type']=='company'?'Company':'Individual',style:Theme.of(context).textTheme.bodySmall),if(!isRemoved(row))recordActions(row)]),
      const SizedBox(height:14),Text(display(row['name']),style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:5),Text(project?'${row['project_number']} · ${customerName(row['customer_id'])}':display(row['phone']),style:Theme.of(context).textTheme.bodySmall),
      const SizedBox(height:16),const Divider(),const SizedBox(height:14),
      Wrap(spacing:24,runSpacing:12,children:[
        if(project)labelValue('Contract (net)',balance(row,'contract_net_fils',project:true))
        else labelValue('Projects','${customerProjects(row).length}'),
        labelValue('Outstanding invoices',balance(row,project?'outstanding_fils':'invoice_outstanding_fils',project:project)),
      ]),
      const SizedBox(height:14),Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()=>open(row),icon:const Icon(Icons.arrow_forward,size:17),label:Text(project?'Open project':'Open customer'))),
    ]))));
  }
  Widget grid(List<Record> rows)=>LayoutBuilder(builder:(context,c){
    final columns=c.maxWidth>=1100?3:c.maxWidth>=660?2:1;
    return Wrap(spacing:16,runSpacing:12,children:[
      for(final row in rows)SizedBox(width:(c.maxWidth-(columns-1)*16)/columns,child:tile(row)),
    ]);
  });
  Widget register(List<Record> rows){
    final project=widget.projectsMode;
    return LayoutBuilder(builder:(context,c){
      if(c.maxWidth<700||gridMode)return grid(rows);
      return Card(clipBehavior:Clip.antiAlias,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:ConstrainedBox(
        constraints:BoxConstraints(minWidth:c.maxWidth),
        child:DataTable(
          columns:project?const [
            DataColumn(label:Text('Project')),DataColumn(label:Text('Customer')),DataColumn(label:Text('Status')),
            DataColumn(label:Text('Contract (net)'),numeric:true),DataColumn(label:Text('Outstanding invoices'),numeric:true),DataColumn(label:Text('')),
          ]:const [
            DataColumn(label:Text('Customer')),DataColumn(label:Text('Phone / email')),DataColumn(label:Text('Projects'),numeric:true),
            DataColumn(label:Text('Outstanding invoices'),numeric:true),DataColumn(label:Text('')),
          ],
          rows:[for(final row in rows)DataRow(cells:[
            DataCell(SizedBox(width:220,child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(display(row['name']),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700)),
              Text(project?display(row['project_number']):row['customer_type']=='company'?'Company':'Individual',style:Theme.of(context).textTheme.bodySmall),
            ])),onTap:()=>open(row)),
            if(project)...[
              DataCell(SizedBox(width:160,child:Text(customerName(row['customer_id']),maxLines:2,overflow:TextOverflow.ellipsis)),onTap:()=>open(row)),
              DataCell(statusChip(row['status'])),
              DataCell(Text(balance(row,'contract_net_fils',project:true))),
              DataCell(Text(balance(row,'outstanding_fils',project:true))),
            ]else...[
              DataCell(SizedBox(width:180,child:Text('${display(row['phone'])}\n${display(row['email'])}',maxLines:2,overflow:TextOverflow.ellipsis))),
              DataCell(Text('${customerProjects(row).length}')),
              DataCell(Text(balance(row,'invoice_outstanding_fils',project:false))),
            ],
            DataCell(Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Open ${row['name']}',onPressed:()=>open(row),icon:const Icon(Icons.arrow_forward)),recordActions(row)])),
          ])],
        ),
      )));
    });
  }
  Widget tabBar(List<String> tabs)=>Container(
    padding:const EdgeInsets.all(8),decoration:BoxDecoration(color:Colors.white,border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(12)),
    child:Wrap(spacing:8,runSpacing:8,children:[
      for(final tab in tabs)GuideHighlight(task:const {'Estimation & BOQ':'estimate','Quotations':'quote','LPOs':'approval','Invoices':'invoice','Tax invoices':'invoice'}[tab]??'',child:ChoiceChip(showCheckmark:false,label:Text(tab),selected:activeTab==tab,onSelected:(_)=>setState(()=>activeTab=tab))),
    ]),
  );
  Widget projectOverview(Record row){
    final id=row['id'] as String;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      EditorPanel(title:'Project information',child:Wrap(spacing:32,runSpacing:16,children:[
        labelValue('Project number',display(row['project_number'])),
        labelValue('Customer',customerName(row['customer_id'])),
        labelValue('Status',projectStatuses[row['status']]??'Unknown'),
        labelValue('LPO',display(row['lpo_number'])),
      ])),
      const SizedBox(height:16),
      FinancialWorkspace(key:ValueKey('$id-summary'),companyId:companyId,companyName:'',projectId:id,loader:widget.reportLoader),
      const SizedBox(height:18),
      EditorPanel(title:'Project documents',description:'Open the relevant register to create or review a document.',child:Wrap(spacing:10,runSpacing:10,children:[
        for(final t in projectTabs.skip(1))OutlinedButton.icon(onPressed:()=>setState(()=>activeTab=t),icon:const Icon(Icons.arrow_forward,size:17),label:Text(t)),
      ])),
    ]);
  }
  Widget customerOverview(Record row){
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      EditorPanel(title:'Customer information',child:Wrap(spacing:32,runSpacing:20,children:[
        labelValue('Type',row['customer_type']=='company'?'Company':'Individual'),
        for(final e in const {'address':'Address','trn':'TRN','phone':'Phone','email':'Email'}.entries)labelValue(e.value,display(row[e.key])),
      ])),
      const SizedBox(height:16),
      EditorPanel(title:'Account summary',description:'Current balances across all projects.',child:Wrap(spacing:32,runSpacing:20,children:[
        labelValue('Projects','${customerProjects(row).length}'),
        labelValue('Total invoiced',balance(row,'billed_gross_fils',project:false)),
        labelValue('Payments received',balance(row,'received_fils',project:false)),
        labelValue('Outstanding invoices',balance(row,'invoice_outstanding_fils',project:false)),
        labelValue('Account balance',balance(row,'account_balance_fils',project:false)),
      ])),
      const SizedBox(height:16),
      Wrap(spacing:10,runSpacing:10,children:[
         if(!isRemoved(row))OutlinedButton.icon(onPressed:()=>edit('erp_customers',row:row),icon:const Icon(Icons.fact_check_outlined),label:const Text('Business & e-invoicing profile')),
        OutlinedButton(onPressed:()=>setState(()=>activeTab='Statement'),child:const Text('View statement')),
        OutlinedButton(onPressed:()=>setState(()=>activeTab='Contacts'),child:const Text('View contacts')),
        OutlinedButton(onPressed:()=>setState(()=>activeTab='Projects'),child:const Text('View projects')),
      ]),
    ]);
  }
  Future<void> deleteContact(Record row) async{
    if(deleting)return;
    setState(()=>deleting=true);
    try{
      if(await deleteUnusedRecord(context,table:'erp_customer_contacts',companyId:companyId,id:row['id'] as String,label:'contact')&&mounted)await load();
    }finally{if(mounted)setState(()=>deleting=false);}
  }
  Widget contactsPanel(String id){
    final list=contacts.where((c)=>c['customer_id']==id).toList();
    return EditorPanel(title:'Contact persons',description:'Manage multiple contacts for this customer.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:removedCustomers.contains(id)?null:()=>edit('erp_customer_contacts',customerId:id),icon:const Icon(Icons.add),label:const Text('Add contact'))),
      const SizedBox(height:14),
      if(list.isEmpty)const Text('No contact persons yet.'),
      for(final c in list)...[
        ListTile(contentPadding:EdgeInsets.zero,leading:const CircleAvatar(child:Icon(Icons.person_outline)),title:Text(display(c['name'])),subtitle:Text([c['designation'],c['phone'],c['email']].where((v)=>v!=null&&v.toString().isNotEmpty).join(' · ')),
          trailing:Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Edit contact',icon:const Icon(Icons.edit_outlined),onPressed:deleting?null:()=>edit('erp_customer_contacts',row:c,customerId:id)),IconButton(tooltip:'Delete contact',icon:const Icon(Icons.delete_outline),onPressed:deleting?null:()=>deleteContact(c))])),
        const Divider(),
      ],
    ]));
  }
  Widget customerProjectPanel(Record row){
    final list=customerProjects(row);
    return EditorPanel(title:'Customer projects',description:'Projects linked to this customer.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:removedCustomers.contains(row['id'])?null:()=>edit('erp_projects',customerId:row['id'] as String),icon:const Icon(Icons.add),label:const Text('New project'))),
      const SizedBox(height:12),
      if(list.isEmpty)const Text('No projects yet.'),
      for(final p in list)...[
        ListTile(contentPadding:EdgeInsets.zero,title:Text(display(p['name'])),subtitle:Text('${p['project_number']} · ${projectStatuses[p['status']]??'Unknown'}'),
          trailing:widget.onOpenProject==null?null:const Icon(Icons.arrow_forward),
          onTap:widget.onOpenProject==null?null:()=>widget.onOpenProject!(p['id'] as String)),
        const Divider(),
      ],
    ]));
  }
  Widget details(Record row){
    final project=widget.projectsMode;
    final id=row['id'] as String;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:(){setState(()=>selectedId=null);if(project)widget.onProjectSelection?.call(null);load();},icon:const Icon(Icons.arrow_back),label:Text(project?'All projects':'All customers'))),
      EditorPanel(title:display(row['name']),description:project?'${row['project_number']} · ${customerName(row['customer_id'])}':'Customer account',child:Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:8,children:[
        if(project)statusChip(row['status']) else Text(row['customer_type']=='company'?'Company':'Individual'),
        Wrap(spacing:8,runSpacing:8,children:[OutlinedButton.icon(onPressed:deleting||isRemoved(row)?null:()=>edit(project?'erp_projects':'erp_customers',row:row),icon:const Icon(Icons.edit_outlined),label:const Text('Edit details')),OutlinedButton.icon(onPressed:deleting||isRemoved(row)?null:()=>deleteRecord(row),icon:const Icon(Icons.delete_outline),label:Text(project?'Delete project':'Delete customer'),style:OutlinedButton.styleFrom(foregroundColor:Theme.of(context).colorScheme.error))]),
      ])),
      const SizedBox(height:14),
      tabBar(project?projectTabs:const ['Overview','Contacts','Projects','Statement']),
      const SizedBox(height:18),
      if(project)...[
        if(activeTab=='Drawings & documents') PrivateFilesPanel(key:ValueKey(id),companyId:companyId,projectId:id)
        else if(activeTab=='LPOs') LpoWorkspace(key:ValueKey('$companyId-$id-lpo'),companyId:companyId,projectId:id,projectLabel:'${row['project_number']} · ${row['name']}',customerLabel:customerName(row['customer_id']),legacyReference:row['lpo_number']?.toString()??'')
        else if(activeTab=='Estimation & BOQ') EstimationWorkspace(key:ValueKey('$companyId-$id-estimate'),companyId:companyId,projectId:id,projectLabel:'${row['project_number']} · ${row['name']}')
        else if(activeTab=='Quotations'||activeTab=='Variations') QuotationsWorkspace(key:ValueKey('$id-$activeTab'),companyId:companyId,projectId:id,kind:activeTab=='Quotations'?'quotation':'variation',projectLabel:'${row['project_number']} · ${row['name']}',customerLabel:customerName(row['customer_id']))
        else if(activeTab=='Invoices'||activeTab=='Tax invoices') InvoicesWorkspace(key:ValueKey('$id-$activeTab'),companyId:companyId,projectId:id,kind:activeTab=='Invoices'?'invoice':'tax_invoice',projectLabel:'${row['project_number']} · ${row['name']}',customerLabel:customerName(row['customer_id']))
        else if(activeTab=='Payments') PaymentsWorkspace(key:ValueKey('$id-payments'),companyId:companyId,projectId:id,customerId:row['customer_id'] as String)
        else if(activeTab=='Material expenses') ExpensesWorkspace(key:ValueKey('$id-material'),companyId:companyId,projectId:id)
        else projectOverview(row),
      ]else...[
        if(activeTab=='Contacts')contactsPanel(id)
        else if(activeTab=='Projects')customerProjectPanel(row)
        else if(activeTab=='Statement')PaymentsWorkspace(key:ValueKey('$id-statement'),companyId:companyId,customerId:id,statementOnly:true)
        else customerOverview(row),
      ],
    ]);
  }
  @override
  Widget build(BuildContext context){
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    if(error!=null)return Column(children:[Text(error!),OutlinedButton(onPressed:load,child:const Text('Retry'))]);
    final project=widget.projectsMode;
    final row=selected;
    final allRecords=project?projects:customers;
    final list=allRecords.where((r)=>isRemoved(r)==showRemoved).toList();
    final query=search.text.trim().toLowerCase();
    final visible=list.where((r){
      if(project&&statusFilter!='all'&&r['status']!=statusFilter)return false;
      if(!project&&typeFilter!='all'&&r['customer_type']!=typeFilter)return false;
      return '${r['name']} ${r['project_number']??''} ${project?customerName(r['customer_id']):r['phone']??''} ${r['email']??''} ${r['lpo_number']??''}'.toLowerCase().contains(query);
    }).toList();
    final canCreate=!showRemoved&&(!project||customers.any((c)=>!removedCustomers.contains(c['id'])));
    final createLabel=project?'New project':'New customer';
    void create(){edit(project?'erp_projects':'erp_customers');}
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(financialLoading)const LinearProgressIndicator()
      else if(financialFailed)Padding(padding:const EdgeInsets.only(bottom:12),child:Wrap(crossAxisAlignment:WrapCrossAlignment.center,spacing:10,children:[
        const Text('Financial balances unavailable. Records are still accessible.'),TextButton(onPressed:()=>loadBalances(generation),child:const Text('Retry balances')),
      ])),
      if(row!=null)details(row)
      else...[
        EditorPanel(title:project?'Project register':'Customer register',description:project?'Manage projects by status, customer and billing position.':'Manage customer accounts, contact persons and linked projects.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:12,runSpacing:10,children:[
            Text('${list.length} ${project?'projects':'customers'}',style:Theme.of(context).textTheme.titleMedium),
            Wrap(spacing:8,runSpacing:8,children:[
              OutlinedButton.icon(onPressed:load,icon:const Icon(Icons.refresh,size:18),label:const Text('Refresh')),
              GuideHighlight(task:project?'project':'customer',child:FilledButton.icon(onPressed:canCreate?create:null,icon:const Icon(Icons.add),label:Text(createLabel))),
            ]),
          ]),
          const SizedBox(height:16),
          FilterChip(label:const Text('Removed records'),selected:showRemoved,onSelected:(v)=>setState((){showRemoved=v;statusFilter='all';typeFilter='all';})),
          const SizedBox(height:12),
          if(project)Wrap(spacing:8,runSpacing:8,children:[
            ChoiceChip(label:Text('All (${list.length})'),selected:statusFilter=='all',onSelected:(_)=>setState(()=>statusFilter='all')),
            for(final e in projectStatuses.entries)ChoiceChip(label:Text('${e.value} (${list.where((r)=>r['status']==e.key).length})'),selected:statusFilter==e.key,onSelected:(_)=>setState(()=>statusFilter=e.key)),
          ])else Wrap(spacing:8,runSpacing:8,children:[
            for(final e in const {'all':'All customers','company':'Companies','individual':'Individuals'}.entries)ChoiceChip(label:Text(e.value),selected:typeFilter==e.key,onSelected:(_)=>setState(()=>typeFilter=e.key)),
          ]),
          const SizedBox(height:16),
          LayoutBuilder(builder:(context,c){
            final searchField=TextField(controller:search,decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:project?'Search name, number, customer or LPO':'Search name, phone or email',suffixIcon:query.isEmpty?null:IconButton(tooltip:'Clear search',onPressed:()=>setState(()=>search.clear()),icon:const Icon(Icons.close))),onChanged:(_)=>setState((){}));
            if(c.maxWidth<500)return searchField;
            return Row(children:[Expanded(child:searchField),const SizedBox(width:12),
              IconButton(tooltip:'List view',isSelected:!gridMode,onPressed:()=>setState(()=>gridMode=false),icon:const Icon(Icons.view_list_outlined)),
              IconButton(tooltip:'Card view',isSelected:gridMode,onPressed:()=>setState(()=>gridMode=true),icon:const Icon(Icons.grid_view_outlined)),
            ]);
          }),
        ])),
        const SizedBox(height:12),
        if(!canCreate&&!showRemoved)const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('Create a customer in Customers before adding a project.')),
        Text('Showing ${visible.length} of ${list.length}',style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:8),
        if(visible.isEmpty)EditorPanel(title:list.isEmpty?'No ${project?'projects':'customers'} yet':'No matching records',child:Column(children:[
          Icon(project?Icons.folder_open_outlined:Icons.groups_outlined,size:44,color:ErpStyle.muted),const SizedBox(height:12),
          Text(showRemoved?'No matching removed records.':list.isEmpty?'Create your first ${project?'project':'customer'} to get started.':'Try another search or reset the filters.'),
          const SizedBox(height:16),
          if(list.isEmpty&&canCreate)FilledButton.icon(onPressed:create,icon:const Icon(Icons.add),label:Text(createLabel))
          else if(list.isNotEmpty)OutlinedButton(onPressed:()=>setState((){search.clear();statusFilter='all';typeFilter='all';}),child:const Text('Reset filters')),
        ]))else register(visible),
      ],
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
  bool get isCustomer=>!isProject&&!isContact;
  final business=BusinessProfileDraft();
  bool profileLoading=false,profileReady=true;
  Map<String,dynamic>? expectedBase;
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
  void initState(){
    super.initState();
    if(isCustomer&&widget.row!=null){loadBusiness();}
  }
  Future<void> loadBusiness() async{
    setState((){profileLoading=true;profileReady=false;error=null;});
    try{
      final row=await client.from('erp_customers').select('name,customer_type,address,trn,phone,email').eq('company_id',widget.companyId).eq('id',id).single();
      final party=await readBusinessProfile(widget.companyId,customerId:id);
      if(!mounted)return;
      expectedBase=Map<String,dynamic>.from(row);
      for(final entry in controllers.entries){entry.value.text=row[entry.key]?.toString()??'';}
      type=row['customer_type'] as String;
      business.populate(party);
      setState((){profileLoading=false;profileReady=true;});
    }catch(_){if(mounted)setState((){profileLoading=false;error='Unable to load customer business details. Retry.';});}
  }
  @override
  void dispose(){for(final c in controllers.values){c.dispose();}business.dispose();super.dispose();}
  Future<void> save() async {
    if(busy||!profileReady||!(form.currentState?.validate()??false))return;
    if(isCustomer&&business.licenceError!=null){setState(()=>error=business.licenceError);return;}
    if((isProject||isContact)&&customer==null){setState(()=>error='Select a customer.');return;}
    final payload=<String,dynamic>{for(final entry in controllers.entries)entry.key:entry.value.text.trim(),
      if(isProject)'status':status,if(!isProject&&!isContact)'customer_type':type};
    setState((){busy=true;error=null;});
    try{
      if(isCustomer){
        await saveBusinessProfile(companyId:widget.companyId,customerId:id,create:widget.row==null,base:payload,party:business.values,expectedBase:expectedBase,revision:business.revision);
      }else if(widget.row!=null){
        await client.from(table).update(payload).eq('company_id',widget.companyId).eq('id',id).select('id').single();
      }else{
        // Reuse the request ID after a failed response, so retry cannot create a duplicate project.
        final existing=await client.from(table).select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
        if(existing==null){
          await client.from(table).insert({...payload,'id':id,'company_id':widget.companyId,if(isProject||isContact)'customer_id':customer}).select('id').single();
        }
      }
      if(mounted){if(widget.row==null&&(isProject||isCustomer))confirmGuideSave(context,widget.companyId,isProject?'project':'customer');Navigator.pop(context,true);}
    }catch(_){
      if(mounted)setState(()=>error='We couldn’t confirm your changes. Try saving again, or close and refresh to check the record.');
    }finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:Text('${widget.row==null?'New':'Edit'} ${isProject?'project':isContact?'contact':'customer'}'),
    content:SizedBox(width:isCustomer?820:640,child:SingleChildScrollView(child:Form(key:form,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      Text(isProject?'Link this project to a customer.':isContact?'Add a contact person for this customer.':'Create or update customer details.',style:Theme.of(context).textTheme.bodySmall),
      const SizedBox(height:20),
      if(profileLoading)const LinearProgressIndicator()
      else if(!profileReady)OutlinedButton(onPressed:loadBusiness,child:const Text('Retry profile')),
      if(isCustomer)const Text('1. Business identity & primary contact',style:TextStyle(fontWeight:FontWeight.w700)),
      if(isProject&&widget.row==null) DropdownButtonFormField<String>(
        value:customer, isExpanded:true, decoration:const InputDecoration(labelText:'Customer'),
        items:widget.customers.map((c)=>DropdownMenuItem<String>(value:c['id'] as String,child:Text(c['name'] as String,overflow:TextOverflow.ellipsis))).toList(),
        onChanged:busy?null:(v)=>setState(()=>customer=v),validator:(v)=>v==null?'Select customer':null,
      ),
      if(!isProject&&!isContact)DropdownButtonFormField<String>(
        value:type,isExpanded:true,decoration:const InputDecoration(labelText:'Customer type'),
        items:const [DropdownMenuItem(value:'company',child:Text('Company')),DropdownMenuItem(value:'individual',child:Text('Individual'))],
        onChanged:busy?null:(v)=>setState(()=>type=v!),
      ),
      for(final entry in fields.entries)Padding(padding:const EdgeInsets.only(top:12),child:TextFormField(
        controller:controllers[entry.key],enabled:!busy&&profileReady,decoration:InputDecoration(labelText:isCustomer&&entry.key=='address'?'Printed document address':isCustomer&&entry.key=='name'?'Legal / customer name':entry.value),
        maxLines:entry.key=='address'?2:1,
        validator:(v){
          final text=(v??'').trim();
          if(entry.key=='name'&&(text.isEmpty||text.length>(isContact?200:250)))return 'Enter a valid name';
          if(entry.key=='trn'&&text.isNotEmpty&&!RegExp(r'^\d{15}$').hasMatch(text))return 'TRN must contain 15 digits';
          return null;
        },
      )),
      if(isCustomer&&profileReady)...[
        const SizedBox(height:20),
        const Text('2. Registration, address & billing details',style:TextStyle(fontWeight:FontWeight.w700)),
        const SizedBox(height:12),
        BusinessProfileFields(draft:business,trn:controllers['trn']!,printAddress:controllers['address']!,enabled:!busy,company:type=='company'),
        const SizedBox(height:12),
        const Text('Additional contact persons can be managed in the customer Contacts tab. Saving this profile does not modify issued invoices.'),
      ],
      if(isProject)...[
        const SizedBox(height:12),
        DropdownButtonFormField<String>(value:status,isExpanded:true,decoration:const InputDecoration(labelText:'Status'),
          items:projectStatuses.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:busy?null:(v)=>setState(()=>status=v!)),
        if(widget.row==null)const Padding(padding:EdgeInsets.only(top:8),child:Text('Project number is assigned automatically when saved.')),
      ],
      if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:const TextStyle(color:Colors.red))),
    ])))),
    actions:[
      TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),
      FilledButton(onPressed:busy||!profileReady?null:save,child:Text(busy?'Saving…':isCustomer?'Save customer profile':'Save')),
    ],
  ));
}
