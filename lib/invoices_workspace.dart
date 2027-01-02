import 'incident_monitor.dart';
import 'operation_recovery.dart';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'invoice_pdf.dart';
import 'payment_pdf.dart';
import 'correction_editor.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';
import 'document_section_headers.dart';
import 'document_defaults.dart';
import 'document_wording_field.dart';
import 'managed_wording.dart';
import 'service_catalog.dart';
import 'service_description_field.dart';
import 'document_register.dart';
import 'record_actions.dart';
import 'commercial_document_format.dart';
import 'save_commercial_document.dart';
import 'einvoice_selection.dart';

typedef InvoiceRow=Map<String,dynamic>;
int _fils(Object? v)=>(v as num?)?.toInt()??0;
String _id(){
  final r=Random.secure();
  final b=List<int>.generate(16,(_)=>r.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
String _today(){
  final d=DateTime.now().toUtc().add(const Duration(hours:4));
  return '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
}
String invoiceLabel(String kind)=>kind=='tax_invoice'?'Tax invoice':'Invoice';
const billingModes={'full':'Full remaining value','installment':'Installment percentage','items':'Item-wise work percentage'};
List<InvoiceRow> effectiveQuotes(List<InvoiceRow> rows){
  final latest=<String,InvoiceRow>{};
  for(final r in rows.where((r)=>r['status']=='approved')){
    final key=r['family_id'] as String;
    if(!latest.containsKey(key)||_fils(r['revision'])>_fils(latest[key]!['revision']))latest[key]=r;
  }
  return latest.values.toList();
}
Future<List<InvoiceRow>> _projectRows(String table,int companyId,String projectId) async {
  final result=<InvoiceRow>[];
  final client=Supabase.instance.client;
  for(var offset=0;;offset+=200){
    final page=await client.from(table).select().eq('company_id',companyId).eq('project_id',projectId).order('created_at',ascending:false).order('id').range(offset,offset+199);
    result.addAll(page);
    if(page.length<200)break;
  }
  return result;
}
Future<List<InvoiceRow>> _projectBalances(int companyId,String projectId) async{
  final result=<InvoiceRow>[];
  for(var offset=0;;offset+=200){
    final page=await Supabase.instance.client.from('erp_invoice_balances').select('id,credited_fils,effective_total_fils,outstanding_fils').eq('company_id',companyId).eq('project_id',projectId).order('id').range(offset,offset+199);
    result.addAll(page);
    if(page.length<200)break;
  }
  return result;
}
Future<bool> openInvoiceEditor(BuildContext context,{required int companyId,required String projectId,required String kind,InvoiceRow? quote,InvoiceRow? draft,String projectLabel='',String customerLabel=''}) async {
  final settings=await Supabase.instance.client.from('erp_company').select(documentDefaultFields).eq('id',companyId).single();
  final services=kind=='tax_invoice'?<ServiceRow>[]:await loadServices(companyId,activeOnly:true);
  List<WordingOption> managed=[];
  try{managed=await loadManagedWording(companyId);}catch(_){if(context.mounted)actionFeedback(context,'Saved wording unavailable. You can still enter text manually.');}
  final noteOptions=wordingOptions([if(kind!='tax_invoice')settings['invoice_notes'],...managedWords(managed,kind=='tax_invoice'?'tax_notes':'invoice_notes')]);
  final subjects=wordingOptions([if(kind=='tax_invoice')...['Advance Amount','Progress Payment','Final Payment']else settings['invoice_subject'],...managedWords(managed,kind=='tax_invoice'?'tax_subject':'invoice_subject')]);
  final history=await _projectRows('erp_invoices',companyId,projectId);
  final credits=await _projectRows('erp_invoice_credits',companyId,projectId);
  final credited=credits.map((r)=>r['invoice_id']).toSet();
  if(!context.mounted)return false;
  final prior=quote==null?<InvoiceRow>[]:history.where((r)=>r['quote_id']==quote['id']&&r['status']=='issued'&&!credited.contains(r['id'])).toList();
  final legacy=draft!=null&&const ['full','installment','items'].contains(draft['billing_mode']);
  return await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog:true,builder:(_)=>legacy&&quote!=null
    ?InvoiceEditor(companyId:companyId,projectId:projectId,kind:kind,quote:quote,draft:draft,projectLabel:projectLabel,customerLabel:customerLabel,history:prior,subjectSuggestions:subjects,notesSuggestions:noteOptions)
    :SimpleInvoiceEditor(companyId:companyId,projectId:projectId,kind:kind,quote:quote,draft:draft,projectLabel:projectLabel,customerLabel:customerLabel,history:prior,services:services,subjectSuggestions:subjects,notesSuggestions:noteOptions,defaultSubject:settings['invoice_subject'] as String? ?? '',defaultNotes:settings['invoice_notes'] as String? ?? '',extraUnits:parseDocumentUnits(settings['additional_units'] as String? ?? '')),
  ))??false;
}

class InvoicesWorkspace extends StatefulWidget {
  const InvoicesWorkspace({super.key,required this.companyId,required this.projectId,required this.kind,this.projectLabel='',this.customerLabel=''});
  final int companyId;
  final String projectId,kind,projectLabel,customerLabel;
  @override
  State<InvoicesWorkspace> createState()=>_InvoicesWorkspaceState();
}
class _InvoicesWorkspaceState extends State<InvoicesWorkspace>{
  final client=Supabase.instance.client;
  List<InvoiceRow> rows=[],quotes=[],credits=[];
  Map<Object?,InvoiceRow> balances={};
  bool loading=true,busy=false,ready=false;
  final search=TextEditingController();
  String statusFilter='all';
  Set<String> removed={};
  @override
  void dispose(){search.dispose();super.dispose();}
  String? message;
  bool failed=false;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    if(!mounted)return;
    setState((){loading=true;ready=false;});
    try{
      final company=widget.companyId,project=widget.projectId;
      final user=Supabase.instance.client.auth.currentUser?.id;
      final data=await recoverRead(()=>Future.wait([_projectRows('erp_invoices',company,project),_projectRows('erp_quotes',company,project),_projectRows('erp_invoice_credits',company,project),_projectBalances(company,project)]),operation:ErpOperation.invoiceLoad,stillActive:()=>mounted&&widget.companyId==company&&widget.projectId==project&&Supabase.instance.client.auth.currentUser?.id==user);
      final archived=await loadRemovedRecords(widget.companyId,'erp_invoices');
      if(!mounted)return;
      setState((){removed=archived;rows=data[0];quotes=data[1];credits=data[2];balances={for(final r in data[3])r['id']:r};loading=false;ready=true;});
    }catch(failure, stack){
      reportFailure(ErpOperation.invoiceLoad, failure, stack);
      if(mounted)setState((){loading=false;failed=true;message='Could not load invoice records.';});}
  }
  Future<void> edit({InvoiceRow? row}) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      InvoiceRow? quote;
      if(row!=null){
        quote=quotes.where((q)=>q['id']==row['quote_id']).firstOrNull;
        if(row['quote_id']!=null&&quote==null){setState((){failed=true;message='Original quotation unavailable.';});return;}
      }else{
        final candidates=effectiveQuotes(quotes).where((q){
          final billed=rows.where((r)=>r['family_id']==q['family_id']&&r['status']=='issued'&&!credits.any((c)=>c['invoice_id']==r['id'])).fold<int>(0,(s,r)=>s+_fils(r['net_fils']));
          return billed<_fils(q['net_fils']);
        }).toList();
        final choice=await showDialog<String>(context:context,builder:(context)=>SimpleDialog(
          title:Text(widget.kind=='tax_invoice'?'New tax invoice':'Create invoice'),
          children:[
            for(final q in candidates)SimpleDialogOption(onPressed:()=>Navigator.pop(context,q['id'].toString()),child:ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.description_outlined),title:Text(visibleQuotationNumber(q)),subtitle:Text('Approved value AED ${quoteMoney(_fils(q['net_fils']))}'))),
            const Divider(),
            SimpleDialogOption(onPressed:()=>Navigator.pop(context,'manual'),child:ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.add),title:Text(widget.kind=='tax_invoice'?'Enter taxable amount manually':'Create invoice from scratch'),subtitle:const Text('For unquoted work only. Not a second claim for already billed work.'))),
          ],
        ));
        if(!mounted||choice==null)return;
        if(choice!='manual')quote=candidates.firstWhere((q)=>q['id']==choice);
      }
      if(!mounted)return;
      if(await openInvoiceEditor(context,companyId:widget.companyId,projectId:widget.projectId,kind:widget.kind,quote:quote,draft:row,projectLabel:widget.projectLabel,customerLabel:widget.customerLabel)&&mounted)await load();
    }catch(failure, stack){
      reportFailure(ErpOperation.invoiceEditor, failure, stack);
      if(mounted)setState((){failed=true;message='Could not open invoice editor.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> pdf(InvoiceRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{await saveInvoicePdf(context,row);}
    catch(failure, stack){
      reportFailure(ErpOperation.invoiceExport, failure, stack);
      if(mounted)setState((){failed=true;message='PDF export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> correctInvoice(InvoiceRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await openCorrectionEditor(context,companyId:widget.companyId,kind:'credit',original:row);
      if(saved&&mounted){await load();if(mounted)setState((){failed=false;message='Invoice cancelled by full credit.';});}
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> creditPdf(InvoiceRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{await saveInvoiceCreditPdf(context,row);}
    catch(failure, stack){
      reportFailure(ErpOperation.invoiceExport, failure, stack);
      if(mounted)setState((){failed=true;message='Credit PDF export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> deleteDraft(InvoiceRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final deleted=await deleteUnusedRecord(context,table:'erp_invoices',companyId:widget.companyId,id:row['id'] as String,label:'invoice draft',version:row['version'] as int);
      if(deleted&&mounted)await load();
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> removeDocument(InvoiceRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      if(await removeFromRegister(context,companyId:widget.companyId,entity:'erp_invoices',id:row['id'] as String,label:'invoice')&&mounted)await load();
    }finally{if(mounted)setState(()=>busy=false);}
  }
  int creditAmount(InvoiceRow row)=>_fils(balances[row['id']]?['credited_fils']);
  bool fullyCredited(InvoiceRow row)=>creditAmount(row)>0&&_fils(balances[row['id']]?['effective_total_fils'])==0;
  Widget invoiceCard(InvoiceRow row){
    final draft=row['status']=='draft';
    final credit=credits.where((c)=>c['invoice_id']==row['id']).firstOrNull;
    return InvoiceRegisterCard(
      key:PageStorageKey('invoice-${row['id']}'),
      row:row,credited:credit!=null||fullyCredited(row),creditedFils:creditAmount(row),
      onDeleteDraft:draft&&!busy?()=>deleteDraft(row):null,
      actions:[
        if(!draft&&creditAmount(row)==0&&!removed.contains(row['id']))OutlinedButton.icon(onPressed:busy?null:()=>removeDocument(row),icon:const Icon(Icons.delete_outline),label:const Text('Remove from register')),
          if(draft)...[
            OutlinedButton(onPressed:busy?null:()=>edit(row:row),child:const Text('Edit draft')),
            OutlinedButton.icon(onPressed:busy?null:()=>deleteDraft(row),icon:const Icon(Icons.delete_outline),label:const Text('Delete draft')),

          ]else ...[
            OutlinedButton.icon(onPressed:busy?null:()=>showCommercialPreview(context,CommercialDocument(row,invoice:true),saved:true),icon:const Icon(Icons.visibility_outlined),label:const Text('Preview')),
            OutlinedButton.icon(onPressed:busy?null:()=>pdf(row),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('PDF')),
            if(credit==null&&creditAmount(row)==0&&!removed.contains(row['id']))OutlinedButton.icon(onPressed:busy?null:()=>openEInvoicePreparation(context,companyId:widget.companyId,invoiceId:row['id'].toString()),icon:const Icon(Icons.fact_check_outlined),label:const Text('E-invoice review')),
            if(credit==null&&creditAmount(row)==0)OutlinedButton.icon(onPressed:busy?null:()=>correctInvoice(row),icon:const Icon(Icons.delete_outline),label:const Text('Delete / cancel invoice'))
            else if(credit!=null)OutlinedButton.icon(onPressed:busy?null:()=>creditPdf(credit),icon:const Icon(Icons.picture_as_pdf_outlined),label:Text(credit['credit_number'].toString()))
            else const Text('Electronic credit history is available in E-Invoicing > Credit Notes.'),
          ],
      ],
    );
  }
  @override
  Widget build(BuildContext context){
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    if(!ready)return EditorPanel(title:'Invoice register unavailable',child:Column(children:[Text(message??'Could not load invoices.'),OutlinedButton(onPressed:load,child:const Text('Retry'))]));
    final all=rows.where((r)=>r['kind']==widget.kind).toList();
    final activeRows=all.where((r)=>statusFilter=='removed'?removed.contains(r['id']):!removed.contains(r['id'])&&(statusFilter!='all'||!fullyCredited(r)&&!credits.any((c)=>c['invoice_id']==r['id']))).toList();
    final visible=filterDocuments(activeRows,search.text,statusFilter,searchable:(r)=>'${r['invoice_number']??''} ${r['quote_number']??''} ${r['subject']}',state:(r)=>removed.contains(r['id'])?'removed':fullyCredited(r)||credits.any((c)=>c['invoice_id']==r['id'])?'credited':creditAmount(r)>0?'partial_credit':r['status'].toString());
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      DocumentRegisterToolbar(title:'${invoiceLabel(widget.kind)} register',description:'Review saved invoices, incomplete saves and credited documents.',createLabel:'New ${invoiceLabel(widget.kind).toLowerCase()}',total:all.length,visible:visible.length,search:search,status:statusFilter,statuses:const {'all':'Active documents','draft':'Draft','issued':'Saved','credited':'Fully credited','partial_credit':'Partially credited','removed':'Removed records'},onSearch:(_)=>setState((){}),onStatus:(v)=>setState(()=>statusFilter=v),onRefresh:load,onCreate:()=>edit(),disabled:busy),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800))),
      if(busy)const LinearProgressIndicator(),
      const SizedBox(height:16),
      if(visible.isEmpty)EditorPanel(title:all.isEmpty?'No invoices yet':'No matching invoices',child:Text(all.isEmpty?'Convert an approved quotation or create an invoice from scratch.':'Try another search or status filter.'))
      else for(final row in visible)invoiceCard(row),
    ]);
  }
}

/// The register never renders document line items or long descriptions.
/// Full document content belongs to Preview and PDF, not the expanded card.
class InvoiceRegisterCard extends StatelessWidget{
  const InvoiceRegisterCard({super.key,required this.row,required this.actions,this.credited=false,this.creditedFils=0,this.onDeleteDraft});
  final InvoiceRow row;
  final List<Widget> actions;
  final bool credited;
  final int creditedFils;
  final VoidCallback? onDeleteDraft;
  @override
  Widget build(BuildContext context)=>Card(child:ExpansionTile(
    key:PageStorageKey('invoice-actions-${row['id']}'),
    title:InvoiceCardHeading(row:row,credited:credited,creditedFils:creditedFils),
    subtitle:InvoiceCardMetadata(row:row),
    trailing:row['status']=='draft'?Row(mainAxisSize:MainAxisSize.min,children:[
      IconButton(tooltip:'Delete draft',onPressed:onDeleteDraft,icon:const Icon(Icons.delete_outline)),
      const Icon(Icons.expand_more),
    ]):null,
    childrenPadding:const EdgeInsets.fromLTRB(16,4,16,16),
    children:[
      Align(alignment:Alignment.centerLeft,child:Wrap(spacing:8,runSpacing:8,children:actions)),
    ],
  ));
}

class InvoiceCardHeading extends StatelessWidget{
  const InvoiceCardHeading({super.key,required this.row,this.credited=false,this.creditedFils=0});
  final InvoiceRow row;
  final bool credited;
  final int creditedFils;
  @override
  Widget build(BuildContext context){
    final draft=row['status']=='draft';
    final status=credited?'Fully credited':creditedFils>0?'Partially credited':draft?'Incomplete save':'Saved';
    final color=credited||creditedFils>0?const Color(0xFF8A4545):draft?ErpStyle.muted:const Color(0xFF176D54);
    return Wrap(spacing:14,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      Text(row['invoice_number']?.toString()??'Draft',style:Theme.of(context).textTheme.titleMedium),
      Text('AED ${quoteMoney(_fils(row['total_fils']))}',style:const TextStyle(fontSize:16,fontWeight:FontWeight.w800,color:ErpStyle.brand)),
      if(creditedFils>0)Text('After credits AED ${quoteMoney(_fils(row['total_fils'])-creditedFils)}',style:Theme.of(context).textTheme.bodySmall),
      Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(8)),child:Text(status,style:TextStyle(color:color,fontSize:12,fontWeight:FontWeight.w700))),
    ]);
  }
}
class InvoiceCardMetadata extends StatelessWidget{
  const InvoiceCardMetadata({super.key,required this.row});
  final InvoiceRow row;
  @override
  Widget build(BuildContext context){
    final saved=row['issued_at']!=null;
    final date=docDate(row['issued_at']??row['created_at']);
    final reference=quotationReference(row['quote_number']);
    final billing=switch(row['billing_mode']){
      'full'=>'Full remaining value',
      'installment'=>'${row['installment_percent']}% installment',
      'items'=>'Item-wise billing',
      'copy'=>'Converted quotation',
      'manual'=>'Manual invoice',
      'tax_percent'=>'${row['installment_percent']}% tax invoice',
      _=>'',
    };
    return Padding(padding:const EdgeInsets.only(top:6),child:Text([
      if(date.isNotEmpty)'${saved?'Saved':'Created'} $date',
      if(reference.isNotEmpty)reference,
      if(billing.isNotEmpty)billing,
    ].join(' · '),style:Theme.of(context).textTheme.bodySmall));
  }
}

class _BillingItem{
  _BillingItem(this.line,this.prior,this.lastWork,Map? saved):mode=saved?['mode']?.toString()??'apply',
    work=TextEditingController(text:saved?['work_percent']?.toString()??lastWork?.toString()??'0'),
    manual=TextEditingController(text:saved==null?'0':(_fils(saved['charge_fils'])/100).toStringAsFixed(2));
  final Map line;
  final int prior;
  final num? lastWork;
  String mode;
  final TextEditingController work,manual;
  int get contract=>_fils(line['net_fils']);
  int? get percent=>decimalScaled(work.text,2);
  int? get charge{
    final p=percent;
    if(p==null||p<0||p>10000)return null;
    if(mode=='display')return decimalScaled(manual.text,2);
    return max(0,roundRatio(BigInt.from(contract)*BigInt.from(p),BigInt.from(10000))-prior);
  }
  Map<String,dynamic> get input=>{'line_no':line['line_no'],'mode':mode,'work_percent':work.text.trim(),if(mode=='display')'charge_fils':charge};
  void dispose(){work.dispose();manual.dispose();}
}
typedef InvoiceDraftSaver=Future<void> Function(String id,InvoiceRow payload);
class InvoiceEditor extends StatefulWidget{
  const InvoiceEditor({super.key,required this.companyId,required this.projectId,required this.kind,required this.quote,required this.history,this.draft,this.projectLabel='',this.customerLabel='',this.subjectSuggestions=const [],this.notesSuggestions=const [],this.draftSaver});
  final int companyId;
  final String projectId,kind;
  final InvoiceRow quote;
  final List<InvoiceRow> history;
  final InvoiceRow? draft;
  final String projectLabel,customerLabel;
  final List<String> subjectSuggestions,notesSuggestions;
  final InvoiceDraftSaver? draftSaver;
  @override
  State<InvoiceEditor> createState()=>_InvoiceEditorState();
}
class _InvoiceEditorState extends State<InvoiceEditor>{
  late final id=widget.draft?['id'] as String? ?? _id();
  bool saveUncertain=false;
  late int? retryVersion=widget.draft?['version'] as int?;
  late final subject=TextEditingController(text:widget.draft?['subject']?.toString()??widget.quote['subject'].toString());
  late final notes=TextEditingController(text:widget.draft?['notes']?.toString()??'');
  late final percent=TextEditingController(text:widget.draft?['installment_percent']?.toString()??'30');
  late String supplyDate=widget.draft?['supply_date']?.toString()??_today();
  late String mode=widget.draft?['billing_mode']?.toString()??'full';
  late final List<_BillingItem> items=_makeItems();
  bool busy=false,closing=false;
  String? error;
  late final String initialPayload;
  InvoiceRow get payload=>{'billing_mode':mode,'installment_percent':mode=='installment'?percent.text.trim():'0','subject':subject.text.trim(),'notes':notes.text.trim(),'supply_date':supplyDate,'inputs':mode=='items'?items.map((i)=>i.input).toList():[]};
  bool get dirty=>jsonEncode(payload)!=initialPayload;
  @override
  void initState(){super.initState();initialPayload=jsonEncode(payload);}
  List<_BillingItem> _makeItems(){
    final result=<_BillingItem>[];
    final history=[...widget.history]..sort((a,b){final date=(b['issued_at'] as String).compareTo(a['issued_at'] as String);return date!=0?date:b['id'].toString().compareTo(a['id'].toString());});
    for(final line in widget.quote['lines'] as List){
      var prior=0;
      num? work;
      Map? saved;
      for(final r in history){
        for(final l in r['lines'] as List){
          if(l['line_no']==line['line_no']){
            prior+=_fils(l['charge_fils']);
            work??=l['work_percent'] as num?;
          }
        }
      }
      for(final input in (widget.draft?['inputs'] as List? ?? [])){
        if(input['line_no']==line['line_no'])saved=input as Map;
      }
      result.add(_BillingItem(line as Map,prior,work,saved));
    }
    return result;
  }
  int get priorNet=>widget.history.fold(0,(s,r)=>s+_fils(r['net_fils']));
  List<int>? get previewCharges{
    final pct=decimalScaled(percent.text,2);
    var total=0,cumulative=0;
    final charges=<int>[];
    for(final item in items){
      int? charge;
      if(mode=='full'){
        charge=item.contract-item.prior;
      }else if(mode=='installment'){
        if(pct==null||pct<=0||pct>10000)return null;
        cumulative+=item.contract;
        charge=roundRatio(BigInt.from(cumulative)*BigInt.from(pct),BigInt.from(10000))-total;
      }else{charge=item.charge;}
      if(charge==null||charge<0||charge+item.prior>item.contract)return null;
      total+=charge;charges.add(charge);
    }
    return charges;
  }
  int? get previewNet=>previewCharges?.fold<int>(0,(s,c)=>s+c);
  int? get previewVat=>previewCharges?.fold<int>(0,(s,c)=>s+roundRatio(BigInt.from(c)*BigInt.from(5),BigInt.from(100)));
  @override
  void dispose(){subject.dispose();notes.dispose();percent.dispose();for(final i in items){i.dispose();}super.dispose();}
  Future<void> save() async{
    final preview=previewNet;
    if(busy||closing)return;
    if(preview==null||preview<=0||subject.text.trim().isEmpty||subject.text.trim().length>250){setState(()=>error='Enter a valid positive invoice amount within remaining contract value.');return;}
    setState((){busy=true;error=null;});
    final values=payload;
    try{
      if(widget.draftSaver!=null){
        await widget.draftSaver!(id,values);
      }else{
        await saveCommercialDocument(table:'erp_invoices',companyId:widget.companyId,projectId:widget.projectId,id:id,values:values,identity:{'quote_id':widget.quote['id'],'kind':widget.kind},expectedVersion:retryVersion,expectedNet:preview,expectedVat:previewVat!);
      }
      if(mounted){actionFeedback(context,'Document saved successfully.');Navigator.pop(context,true);}
    }on CommercialSaveRejected catch(e,stack){
      if(e.draftVersion!=null){
        reportFailure(ErpOperation.documentIssue,e,stack);
        retryVersion=e.draftVersion;
      }
      if(mounted)setState(()=>error=e.message);
    }on PostgrestException catch(e, stack){
      reportFailure(ErpOperation.invoiceSave, e, stack);
      if(mounted)setState((){saveUncertain=true;error='Could not save the document. Check the original document in the register before retrying.';});
    }catch(failure, stack){
      reportFailure(ErpOperation.invoiceSave, failure, stack);
      if(mounted)setState((){saveUncertain=true;error='Save not confirmed. Your entries are still here. Check the original document in the register before trying again.';});
    }
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(TextEditingController controller,String label,{bool numeric=false,int maxLines=1,Key? key})=>TextField(
    key:key,controller:controller,enabled:!busy,maxLines:maxLines,
    keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
    decoration:InputDecoration(labelText:label,alignLabelWithHint:maxLines>1),onChanged:(_)=>setState((){}),
  );
  Future<void> date() async{
    final now=DateTime.parse(supplyDate);
    final d=await showDatePicker(context:context,initialDate:now,firstDate:DateTime(2000),lastDate:DateTime(2099,12,31));
    if(d!=null&&mounted)setState(()=>supplyDate=d.toIso8601String().split('T').first);
  }
  Future<void> cancel() async{
    if(busy||closing)return;
    if(!dirty){Navigator.pop(context,saveUncertain||retryVersion!=null);return;}
    setState(()=>closing=true);
    final discard=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Discard unsaved changes?'),
      content:const Text('Your changes to this invoice draft have not been saved.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))],
    ));
    if(!mounted)return;
    setState(()=>closing=false);
    if(discard==true)Navigator.pop(context,saveUncertain||retryVersion!=null);
  }
  Widget info(String label,String value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
    Text(label,style:const TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:ErpStyle.muted)),
    const SizedBox(height:6),Text(value,style:const TextStyle(fontSize:15,fontWeight:FontWeight.w700)),
  ]);
  String money(int value)=>'AED ${quoteMoney(value)}';
  Widget details()=>EditorPanel(title:'Invoice details',description:'Billing is linked to the approved quotation or variation.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(spacing:24,runSpacing:16,children:[
      info('QUOTATION',visibleQuotationNumber(widget.quote)),
      if(widget.projectLabel.isNotEmpty)info('PROJECT',widget.projectLabel),
      if(widget.customerLabel.isNotEmpty)info('CUSTOMER',widget.customerLabel),
    ]),
    const SizedBox(height:18),
    DocumentWordingField(fieldKey:const ValueKey('invoice-subject'),controller:subject,suggestions:widget.subjectSuggestions,label:'Subject / billing stage *',enabled:!busy,onChanged:()=>setState((){})),
    const SizedBox(height:16),
    Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:date,icon:const Icon(Icons.calendar_today_outlined,size:18),label:Text('Supply date: $supplyDate'))),
  ]));
  Widget methodCard(String key,String label,String detail,IconData icon)=>Material(
    color:mode==key?const Color(0xFFE8F2E8):Colors.white,borderRadius:BorderRadius.circular(12),
    child:InkWell(borderRadius:BorderRadius.circular(12),onTap:busy?null:()=>setState(()=>mode=key),child:Container(
      padding:const EdgeInsets.all(16),
      decoration:BoxDecoration(border:Border.all(color:mode==key?ErpStyle.brand:ErpStyle.line,width:mode==key?1.5:1),borderRadius:BorderRadius.circular(12)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Icon(icon,color:ErpStyle.brand),const Spacer(),Icon(mode==key?Icons.radio_button_checked:Icons.radio_button_unchecked,color:mode==key?ErpStyle.brand:ErpStyle.muted,size:20)]),
        const SizedBox(height:12),Text(label,style:const TextStyle(fontWeight:FontWeight.w700)),
        const SizedBox(height:6),Text(detail,style:Theme.of(context).textTheme.bodySmall),
      ]),
    )),
  );
  Widget methods()=>EditorPanel(title:'Billing method',description:'Choose how to calculate this invoice. All amounts below exclude VAT unless stated.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    LayoutBuilder(builder:(context,c){
      final columns=c.maxWidth>=720?3:c.maxWidth>=420?2:1;
      final width=(c.maxWidth-12*(columns-1))/columns;
      return Wrap(spacing:12,runSpacing:12,children:[
        SizedBox(width:width,child:methodCard('full','Full remaining value','Bill the remaining contract value not yet invoiced.',Icons.done_all)),
        SizedBox(width:width,child:methodCard('installment','Installment percentage','Bill a percentage of the original approved value now.',Icons.percent)),
        SizedBox(width:width,child:methodCard('items','Item-wise work percentage','Record cumulative completion and choose how much to charge.',Icons.format_list_numbered)),
      ]);
    }),
    if(mode=='installment')...[
      const SizedBox(height:18),
      SizedBox(width:300,child:field(percent,'Percentage to bill now (%)',numeric:true,key:const ValueKey('invoice-installment'))),
      const SizedBox(height:8),
      const Text('For example, 30 bills 30% of the original contract, not 30% of the remaining amount.'),
    ],
  ]));
  Widget itemMode(_BillingItem item)=>InputDecorator(
    decoration:const InputDecoration(labelText:'Percentage usage'),
    child:DropdownButtonHideUnderline(child:DropdownButton<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,
      value:item.mode,isDense:true,isExpanded:true,
      items:const [DropdownMenuItem(value:'apply',child:Text('Apply to amount')),DropdownMenuItem(value:'display',child:Text('Display only'))],
      onChanged:busy?null:(v)=>setState(()=>item.mode=v!),
    )),
  );
  Widget itemRow(int index,List<int>? charges){
    final item=items[index],charge=charges?[index];
    return Container(key:ObjectKey(item),padding:const EdgeInsets.symmetric(vertical:18),decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:ErpStyle.line))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(width:30,height:30,alignment:Alignment.center,decoration:BoxDecoration(color:const Color(0xFFEFF4EF),borderRadius:BorderRadius.circular(8)),child:Text('${index+1}',style:const TextStyle(fontWeight:FontWeight.w700))),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(item.line['description'].toString(),style:const TextStyle(fontWeight:FontWeight.w700,fontSize:15)),
          const SizedBox(height:6),Text('${item.line['quantity']} ${item.line['unit']} × AED ${item.line['rate']}',style:Theme.of(context).textTheme.bodySmall),
        ])),
      ]),
      const SizedBox(height:16),
      Wrap(spacing:24,runSpacing:14,children:[
        info('CONTRACT NET',money(item.contract)),info('PREVIOUSLY BILLED',money(item.prior)),
        info('REMAINING BEFORE BILLING',money(item.contract-item.prior)),
        if(mode=='items')info('PREVIOUS WORK COMPLETION',item.lastWork==null?'Not reported':'${item.lastWork}%'),
      ]),
      if(mode=='items')...[
        const SizedBox(height:18),
        LayoutBuilder(builder:(context,c){
          final progress=field(item.work,'Current cumulative work %',numeric:true,key:ValueKey('invoice-work-$index'));
          final usage=itemMode(item);
          final manual=field(item.manual,'Charge AED (excl. VAT)',numeric:true,key:ValueKey('invoice-manual-$index'));
          if(c.maxWidth<660){
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              progress,const SizedBox(height:12),usage,
              if(item.mode=='display')...[const SizedBox(height:12),manual],
            ]);
          }
          return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(child:progress),const SizedBox(width:12),Expanded(child:usage),
            if(item.mode=='display')...[const SizedBox(width:12),Expanded(child:manual)],
          ]);
        }),
        const SizedBox(height:8),Text(item.mode=='display'?'Progress is printed for information. The entered charge is billed.':'Cumulative completion value minus previously billed amount.',style:Theme.of(context).textTheme.bodySmall),
      ],
      const SizedBox(height:14),
      Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFE8F2E8),borderRadius:BorderRadius.circular(9)),child:Wrap(alignment:WrapAlignment.spaceBetween,spacing:16,runSpacing:8,children:[
        info('CHARGE NOW',charge==null?'Check values':money(charge)),
        info('REMAINING AFTER THIS INVOICE',charge==null?'—':money(item.contract-item.prior-charge)),
      ])),
    ]));
  }
  Widget lineItems(){
    final charges=previewCharges;
    return EditorPanel(title:'Billing items',description:mode=='items'?'Enter total work completed to date, not only the increase since the previous invoice. Choose Apply to amount or Display only for each item.':'Review the original quotation items and the amount billed in this draft.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(var i=0;i<items.length;i++)itemRow(i,charges),
    ]));
  }
  Widget totalLine(String name,int value)=>Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Expanded(child:Text(name)),const SizedBox(width:8),Flexible(child:Text(money(value),textAlign:TextAlign.right,style:const TextStyle(fontWeight:FontWeight.w700))),
  ]));
  Widget summary(){
    final net=previewNet,vat=previewVat,contract=_fils(widget.quote['net_fils']);
    return EditorPanel(title:'Invoice summary',description:'Live estimate · AED',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      totalLine('Approved value (net)',contract),totalLine('Previously billed (net)',priorNet),totalLine('Remaining before invoice',contract-priorNet),
      const SizedBox(height:16),const Divider(),const SizedBox(height:8),
      if(net==null||vat==null||net<=0)const Text('Enter a positive invoice amount within the remaining contract value.',style:TextStyle(color:Colors.red))
      else...[
        totalLine('Current invoice net',net),totalLine('VAT (5%)',vat),totalLine('Remaining after invoice',contract-priorNet-net),
        const SizedBox(height:12),
        Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFFE8F2E8),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('TOTAL INCLUDING VAT',style:TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:ErpStyle.brand)),
          const SizedBox(height:8),Text(money(net+vat),key:const ValueKey('invoice-total'),style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900,color:ErpStyle.brand)),
          const SizedBox(height:8),Text(amountWords(net+vat),style:const TextStyle(fontSize:12,color:ErpStyle.muted)),
        ])),
      ],
      const SizedBox(height:16),const Text('Save creates the numbered invoice immediately. Review the values before saving.',style:TextStyle(fontSize:12,color:ErpStyle.muted)),
    ]));
  }
  Future<void> review() async{
    final charges=previewCharges,net=previewNet,vat=previewVat;
    if(busy)return;
    if(charges==null||net==null||vat==null||net<=0||subject.text.trim().isEmpty||subject.text.trim().length>250){
      setState(()=>error='Enter a valid positive invoice amount and subject.');return;
    }
    Map<String,dynamic> liveContext={};
    if(widget.draftSaver==null){
      setState(()=>busy=true);
      try{liveContext=await currentDocumentContext(widget.companyId,widget.projectId);}
      catch(failure, stack){
        reportFailure(ErpOperation.invoiceEditor, failure, stack);
        if(mounted)setState(()=>error='Could not load current document details for preview.');return;}
      finally{if(mounted)setState(()=>busy=false);}
      if(!mounted)return;
    }
    await showCommercialPreview(context,CommercialDocument({
      ...payload,'kind':widget.kind,'quote_number':widget.quote['quote_number'],
      'company_snapshot':widget.quote['company_snapshot']??{},'customer_snapshot':widget.quote['customer_snapshot']??{'name':widget.customerLabel},'project_snapshot':widget.quote['project_snapshot']??{'name':widget.projectLabel},
      ...liveContext,'created_at':DateTime.now().toUtc().toIso8601String(),
      'lines':[for(var i=0;i<items.length;i++){...items[i].line,'charge_fils':charges[i],'line_vat_fils':roundRatio(BigInt.from(charges[i])*BigInt.from(5),BigInt.from(100)),'work_percent':mode=='items'?items[i].work.text:null,'billing_mode':mode=='items'?items[i].mode:mode}],
      'net_fils':net,'vat_fils':vat,'total_fils':net+vat,
    },invoice:true));
  }
  @override
  Widget build(BuildContext context)=>PopScope(
    canPop:false,onPopInvokedWithResult:(didPop,result){if(!didPop)cancel();},
    child:DocumentEditorShell(
      title:'${widget.draft==null?'New':'Edit'} ${invoiceLabel(widget.kind).toLowerCase()}',
      subtitle:'Quotation ${visibleQuotationNumber(widget.quote)}',
      busy:busy,dirty:dirty,onCancel:cancel,onReview:review,onSave:save,saveLabel:'Save',idleLabel:'Not saved',error:error,
      main:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        details(),const SizedBox(height:20),methods(),const SizedBox(height:20),lineItems(),const SizedBox(height:20),
        EditorPanel(title:'Notes',description:'Optional information for the customer.',child:DocumentWordingField(controller:notes,suggestions:widget.notesSuggestions,label:'Notes',maxLines:4,enabled:!busy,onChanged:()=>setState((){}))),
      ]),
      summary:summary(),
    ),
  );
}

String _decimalFils(int value)=>'${value~/100}.${(value%100).toString().padLeft(2,'0')}';
class _SimpleInvoiceLine{
  _SimpleInvoiceLine(Map? original,Map? saved,this.prior):original=original??{},
    description=TextEditingController(text:(saved??original)?['description']?.toString()??''),
    quantity=TextEditingController(text:(saved??original)?['quantity']?.toString()??'1'),
    rate=TextEditingController(text:(saved??original)?['rate']?.toString()??'0'),
    discount=TextEditingController(text:_decimalFils(saved!=null?_fils(saved['discount_fils']):max(0,_fils(original?['gross_fils'])-_fils(original?['net_fils'])))),
    percent=TextEditingController(text:saved?['work_percent']?.toString()??'0'),
    unit=(saved??original)?['unit']?.toString()??'SQM';
  final Map original;
  final int prior;
  final TextEditingController description,quantity,rate,discount,percent;
  String unit;
  int get base=>_fils(original['net_fils']);
  int? get gross=>quoteLineFils(quantity.text,rate.text,unit);
  int? get net{
    final g=gross,d=decimalScaled(discount.text,2);
    if(g==null||d==null||d>g)return null;
    return g-d;
  }
  int? get progressCharge{
    final p=decimalScaled(percent.text,2);
    if(p==null||p>10000)return null;
    return max(0,roundRatio(BigInt.from(base)*BigInt.from(p),BigInt.from(10000))-prior);
  }
  Map<String,dynamic> get copyInput=>{'line_no':original['line_no'],'description':description.text.trim(),'quantity':quantity.text.trim(),'unit':unit,'rate':rate.text.trim(),'discount_fils':decimalScaled(discount.text,2)};
  Map<String,dynamic> get itemInput=>{'line_no':original['line_no'],'mode':'apply','work_percent':percent.text.trim()};
  void dispose(){for(final c in [description,quantity,rate,discount,percent]){c.dispose();}}
}

/// New invoice workflow. Legacy incomplete saves retain their original editor.
class SimpleInvoiceEditor extends StatefulWidget{
  const SimpleInvoiceEditor({super.key,required this.companyId,required this.projectId,required this.kind,required this.history,this.quote,this.draft,this.projectLabel='',this.customerLabel='',this.defaultSubject='',this.defaultNotes='',this.extraUnits=const [],this.services=const [],this.subjectSuggestions=const [],this.notesSuggestions=const [],this.draftSaver});
  final int companyId;
  final String projectId,kind,projectLabel,customerLabel;
  final String defaultSubject,defaultNotes;
  final List<String> extraUnits;
  final List<ServiceRow> services;
  final List<String> subjectSuggestions,notesSuggestions;
  final InvoiceRow? quote,draft;
  final List<InvoiceRow> history;
  final InvoiceDraftSaver? draftSaver;
  @override
  State<SimpleInvoiceEditor> createState()=>_SimpleInvoiceEditorState();
}
class _SimpleInvoiceEditorState extends State<SimpleInvoiceEditor>{
  late final id=widget.draft?['id'] as String? ?? _id();
  bool saveUncertain=false;
  late int? retryVersion=widget.draft?['version'] as int?;
  bool get tax=>widget.kind=='tax_invoice';
  bool get linked=>widget.quote!=null;
  late String mode=widget.draft?['billing_mode']?.toString()??(tax?'tax_percent':linked?(widget.history.isEmpty?'copy':'items'):'manual');
  late final subject=TextEditingController(text:widget.draft?['subject']?.toString()??(tax?'Advance Amount':widget.quote?['subject']?.toString()??widget.defaultSubject));
  late final notes=TextEditingController(text:widget.draft?['notes']?.toString()??(tax?(widget.quote?['notes']?.toString()??''):(widget.defaultNotes.isNotEmpty?widget.defaultNotes:widget.quote?['notes']?.toString()??'')));
  late final base=TextEditingController(text:_decimalFils(_fils(widget.draft?['taxable_base_fils']??widget.quote?['net_fils'])));
  late final percent=TextEditingController(text:widget.draft?['installment_percent']?.toString()??'30');
  late String supplyDate=widget.draft?['supply_date']?.toString()??_today();
  late final List<_SimpleInvoiceLine> lines=_makeLines();
  late final customUnits=<String>{...widget.extraUnits};
  late final sectionHeaders=DocumentSectionHeaders(tax?null:widget.draft!=null?widget.draft!['section_headers']:widget.quote?['section_headers']);
  late final String initial;
  bool busy=false,closing=false;
  String? error;
  int prior(Map line)=>widget.history.fold<int>(0,(sum,r)=>sum+(r['lines'] as List).where((l)=>l['line_no']==line['line_no']).fold<int>(0,(s,l)=>s+_fils(l['charge_fils'])));
  List<_SimpleInvoiceLine> _makeLines(){
    if(tax)return [];
    final saved=widget.draft?['inputs'] as List? ?? [];
    if(!linked)return saved.isEmpty?[_SimpleInvoiceLine(null,null,0)]:[for(final l in saved)_SimpleInvoiceLine(null,l as Map,0)];
    return [for(final l in widget.quote!['lines'] as List)_SimpleInvoiceLine(l as Map,saved.where((i)=>i['line_no']==l['line_no']).firstOrNull as Map?,prior(l))];
  }
  InvoiceRow get payload=>{'billing_mode':mode,'subject':subject.text.trim(),'notes':notes.text.trim(),'supply_date':supplyDate,
    'installment_percent':tax?percent.text.trim():'0','taxable_base_fils':tax?decimalScaled(base.text,2):0,
    'inputs':tax?[]:lines.map((l)=>mode=='items'?l.itemInput:l.copyInput).toList(),'section_headers':sectionHeaders.payload};
  bool get dirty=>jsonEncode([payload,for(final l in lines)l.copyInput,for(final l in lines)l.itemInput])!=initial;
  @override
  void initState(){super.initState();initial=jsonEncode([payload,for(final l in lines)l.copyInput,for(final l in lines)l.itemInput]);}
  @override
  void dispose(){for(final c in [subject,notes,base,percent]){c.dispose();}for(final l in lines){l.dispose();}super.dispose();}
  int get previouslyBilled=>widget.history.fold<int>(0,(s,r)=>s+_fils(r['net_fils']));
  List<int>? get charges{
    if(tax){
      final b=decimalScaled(base.text,2),p=decimalScaled(percent.text,2);
      if(b==null||b<=0||b>1000000000000||p==null||p<=0||p>10000)return null;
      if(!linked)return [roundRatio(BigInt.from(b)*BigInt.from(p),BigInt.from(10000))];
      if(b!=_fils(widget.quote!['net_fils']))return null;
      var cumulative=0,allocated=0;
      final amounts=<int>[];
      for(final l in widget.quote!['lines'] as List){
        cumulative+=_fils(l['net_fils']);
        final target=roundRatio(BigInt.from(cumulative)*BigInt.from(p),BigInt.from(10000)),charge=target-allocated;
        if(charge+prior(l as Map)>_fils(l['net_fils']))return null;
        amounts.add(charge);allocated=target;
      }
      return amounts;
    }
    final amounts=<int>[];
    for(final l in lines){
      final value=mode=='items'?l.progressCharge:l.net;
      if(value==null||value<0||(linked&&value+l.prior>l.base))return null;
      if(mode!='items'&&(l.description.text.trim().isEmpty||l.description.text.trim().length>1500))return null;
      amounts.add(value);
    }
    return amounts;
  }
  int? get net=>charges?.fold<int>(0,(s,c)=>s+c);
  List<int>? get vats{
    final c=charges;
    if(c==null)return null;
    if(mode=='items')return [for(final v in c)roundRatio(BigInt.from(v)*BigInt.from(5),BigInt.from(100))];
    var cumulative=0,allocated=0;
    final result=<int>[];
    for(final v in c){cumulative+=v;final target=roundRatio(BigInt.from(cumulative)*BigInt.from(5),BigInt.from(100));result.add(target-allocated);allocated=target;}
    return result;
  }
  int? get vat=>vats?.fold<int>(0,(s,c)=>s+c);
  bool validate(){
    final n=net;
    if((!tax&&(lines.isEmpty||lines.length>commercialLineLimit))||n==null||n<=0||n>1000000000000||subject.text.trim().isEmpty||subject.text.trim().length>250){
      setState(()=>error='Check the amounts, required descriptions and remaining quotation value.');return false;
    }
    return true;
  }
  Future<void> save() async{
    if(busy||closing||!validate())return;
    if(!linked&&widget.draftSaver==null){
      setState(()=>closing=true);
      final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:const Text('Confirm standalone invoice'),content:const Text('This invoice is not linked to a quotation. Confirm it is for work that has not already been billed through another invoice or tax invoice.'),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm'))]));
      if(!mounted)return;
      setState(()=>closing=false);
      if(ok!=true)return;
    }
    final values=payload,n=net!,v=vat!;
    setState((){busy=true;error=null;});
    try{
      if(widget.draftSaver!=null){await widget.draftSaver!(id,values);}
      else{await saveCommercialDocument(table:'erp_invoices',companyId:widget.companyId,projectId:widget.projectId,id:id,values:values,identity:{'quote_id':widget.quote?['id'],'kind':widget.kind},expectedVersion:retryVersion,expectedNet:n,expectedVat:v);}
      if(mounted){actionFeedback(context,'Document saved successfully.');Navigator.pop(context,true);}
    }on CommercialSaveRejected catch(e,stack){
      if(e.draftVersion!=null){
        reportFailure(ErpOperation.documentIssue,e,stack);
        retryVersion=e.draftVersion;
      }
      if(mounted)setState(()=>error=e.message);
    }on PostgrestException catch(e, stack){
      reportFailure(ErpOperation.invoiceSave, e, stack);
      if(mounted)setState((){saveUncertain=true;error='Could not save the document. Check the original document in the register before retrying.';});
    }catch(failure, stack){
      reportFailure(ErpOperation.invoiceSave, failure, stack);
      if(mounted)setState((){saveUncertain=true;error='Save not confirmed. Your entries are still here. Check the original document in the register before trying again.';});
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> cancel() async{
    if(busy||closing)return;
    if(!dirty){Navigator.pop(context,saveUncertain||retryVersion!=null);return;}
    setState(()=>closing=true);
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:const Text('Discard unsaved changes?'),actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))]));
    if(!mounted)return;
    setState(()=>closing=false);if(ok==true)Navigator.pop(context,saveUncertain||retryVersion!=null);
  }
  Widget field(TextEditingController c,String label,{bool numeric=false,Key? key})=>TextField(key:key,controller:c,enabled:!busy,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label),onChanged:(_)=>setState(()=>error=null));
  Widget info(String label,String value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:Theme.of(context).textTheme.bodySmall),const SizedBox(height:6),Text(value,style:const TextStyle(fontWeight:FontWeight.w700))]);
  Widget details()=>EditorPanel(title:tax?'Tax invoice details':'Invoice details',description:linked?'Quotation ${visibleQuotationNumber(widget.quote!)} · ${widget.projectLabel}':widget.projectLabel,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(widget.customerLabel.isNotEmpty)Text(widget.customerLabel),
    const SizedBox(height:12),DocumentWordingField(fieldKey:const ValueKey('simple-invoice-subject'),controller:subject,suggestions:wordingOptions([if(!tax)widget.defaultSubject,...widget.subjectSuggestions]),label:tax?'Billing description (e.g. Advance Amount)':'Subject',enabled:!busy,onChanged:()=>setState(()=>error=null)),
    const SizedBox(height:12),Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:()async{
      final date=await showDatePicker(context:context,initialDate:DateTime.parse(supplyDate),firstDate:DateTime(2000),lastDate:DateTime(2099,12,31));
      if(date!=null&&mounted)setState(()=>supplyDate=date.toIso8601String().split('T').first);
    },icon:const Icon(Icons.calendar_today_outlined),label:Text('Supply date: $supplyDate'))),
  ]));
  Widget taxFields()=>EditorPanel(title:'Tax invoice calculation',description:'Enter the taxable quotation amount before VAT, then the percentage to bill now.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    field(base,'Quotation subtotal / taxable amount (AED)',numeric:true,key:const ValueKey('tax-base')),
    const SizedBox(height:18),field(percent,'Percentage to invoice (%)',numeric:true,key:const ValueKey('tax-percentage')),
    const SizedBox(height:18),
    Wrap(spacing:32,runSpacing:12,children:[info('Taxable amount to bill',net==null?'—':'AED ${quoteMoney(net!)}'),info('VAT (5%)',vat==null?'—':'AED ${quoteMoney(vat!)}')]),
    if(linked)...[const SizedBox(height:12),Text('Approved quotation net AED ${quoteMoney(_fils(widget.quote!['net_fils']))} · Previously billed AED ${quoteMoney(previouslyBilled)}',style:Theme.of(context).textTheme.bodySmall)],
  ]));
  Widget line(int index){
    final l=lines[index],c=charges?[index];
    return Container(key:ObjectKey(l),padding:const EdgeInsets.symmetric(vertical:16),decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:ErpStyle.line))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:Text('Item ${index+1}',style:const TextStyle(fontWeight:FontWeight.w700))),if(!linked)IconButton(tooltip:'Remove item ${index+1}',onPressed:busy||lines.length==1?null:(){setState((){sectionHeaders.removeItem(index);lines.removeAt(index);});WidgetsBinding.instance.addPostFrameCallback((_)=>l.dispose());},icon:const Icon(Icons.delete_outline))]),
      if(mode=='items')...[
        Text(l.original['description'].toString()),const SizedBox(height:8),
        Wrap(spacing:24,runSpacing:8,children:[info('Quotation amount','AED ${quoteMoney(l.base)}'),info('Previously billed','AED ${quoteMoney(l.prior)}')]),
        const SizedBox(height:12),field(l.percent,'Cumulative work completed (%)',numeric:true,key:ValueKey('simple-percent-$index')),
      ]else...[
        ServiceDescriptionField(fieldKey:ValueKey('simple-description-$index'),controller:l.description,services:widget.services,enabled:!busy,maxLines:2,onChanged:(_)=>setState(()=>error=null),onSelected:(s){
          if(busy||!lines.contains(l))return;
          setState((){
            l.description.text=s['description'].toString();
            // Linked quotation rates and quantities remain unchanged by a suggestion.
            if(!linked){l.unit=s['unit'] as String;l.rate.text=serviceRateText(s);customUnits.add(l.unit);}
            error=null;
          });
        }),const SizedBox(height:12),
        LayoutBuilder(builder:(context,c){
          final width=c.maxWidth>=640?(c.maxWidth-36)/4:c.maxWidth>=340?(c.maxWidth-12)/2:c.maxWidth;
          return Wrap(spacing:12,runSpacing:12,children:[
            SizedBox(width:width,child:field(l.quantity,'Qty',numeric:true,key:ValueKey('simple-qty-$index'))),
            SizedBox(width:width,child:DocumentUnitField(value:l.unit,units:{...customUnits,...lines.map((line)=>line.unit)},onChanged:busy?null:(v)=>setState((){customUnits.add(v);l.unit=v;}))),
            SizedBox(width:width,child:field(l.rate,'Rate AED',numeric:true,key:ValueKey('simple-rate-$index'))),
            SizedBox(width:width,child:field(l.discount,'Discount AED',numeric:true)),
          ]);
        }),
        if(linked)Padding(padding:const EdgeInsets.only(top:8),child:Text('Original net AED ${quoteMoney(l.base)} · Previously billed AED ${quoteMoney(l.prior)}',style:Theme.of(context).textTheme.bodySmall)),
      ],
      const SizedBox(height:12),Align(alignment:Alignment.centerRight,child:Text('Amount: ${c==null?'Check values':'AED ${quoteMoney(c)}'}',style:const TextStyle(fontWeight:FontWeight.w700))),
    ]));
  }
  void insertLine(int i,{DocumentSectionHeading? after})=>setState((){
    if(lines.length>=commercialLineLimit)return;
    sectionHeaders.insertItem(i,after:after);lines.insert(i,_SimpleInvoiceLine(null,null,0));
  });
  Future<void> addHeading(int i,{DocumentSectionHeading? after}) async{
    final value=await editDocumentHeading(context);
    if(value!=null&&mounted)setState(()=>sectionHeaders.add(i,value,after:after));
  }
  Future<void> editHeading(DocumentSectionHeading h) async{
    final value=await editDocumentHeading(context,initial:h.text);
    if(value!=null&&mounted)setState(()=>h.text=value);
  }
  Widget insertControls(int i)=>InsertDocumentRowActions(
    onRow:busy||linked||lines.length>=commercialLineLimit?null:()=>insertLine(i),
    onHeader:busy||sectionHeaders.headings.length>=200?null:()=>addHeading(i),
  );
  Widget headingRow(DocumentSectionHeading h)=>DocumentHeadingRow(key:ObjectKey(h),heading:h,
    onEdit:busy?null:()=>editHeading(h),onRemove:busy?null:()=>setState(()=>sectionHeaders.headings.remove(h)),
    onRow:busy||linked||lines.length>=commercialLineLimit?null:()=>insertLine(h.before,after:h),
    onHeader:busy||sectionHeaders.headings.length>=200?null:()=>addHeading(h.before,after:h),
  );
  Widget items()=>EditorPanel(title:linked?'Convert quotation to invoice':'Invoice line items',description:linked?'Copy the original quotation or switch to item-wise percentage billing. Edits never change the quotation.':'Enter descriptions, quantities, units and rates as in a quotation.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(linked)...[
      Wrap(spacing:12,runSpacing:8,children:[
        ChoiceChip(label:const Text('Same quotation / editable copy'),selected:mode=='copy',onSelected:busy?null:(_)=>setState(()=>mode='copy')),
        ChoiceChip(label:const Text('Percentage invoice'),selected:mode=='items',onSelected:busy?null:(_)=>setState(()=>mode='items')),
      ]),
      if(mode=='items')const Padding(padding:EdgeInsets.only(top:12),child:Text('Enter total work completed to date for each row. Previously billed amounts are deducted automatically.')),
    ],
    if(linked)const Padding(padding:EdgeInsets.only(top:8),child:Text('Headers can be added anywhere. Extra billable items require a separate approved quotation or variation.')),
    insertControls(0),
    for(var i=0;i<=lines.length;i++)...[
      for(final h in sectionHeaders.at(i))headingRow(h),
      if(i<lines.length)...[line(i),insertControls(i+1)],
    ],
    if(!linked)Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy||lines.length>=commercialLineLimit?null:()=>insertLine(lines.length,after:sectionHeaders.at(lines.length).lastOrNull),icon:const Icon(Icons.add),label:const Text('Add item'))),
  ]));
  Widget summary()=>EditorPanel(title:'Invoice summary',description:'AED',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    info('Taxable amount',net==null?'—':'AED ${quoteMoney(net!)}'),const SizedBox(height:16),
    info('VAT (5%)',vat==null?'—':'AED ${quoteMoney(vat!)}'),const SizedBox(height:16),const Divider(),const SizedBox(height:12),
    const Text('TOTAL INCLUDING VAT',style:TextStyle(color:ErpStyle.brand,fontWeight:FontWeight.w700,fontSize:12)),
    Text(net==null||vat==null?'—':'AED ${quoteMoney(net!+vat!)}',key:const ValueKey('simple-invoice-total'),style:const TextStyle(color:ErpStyle.brand,fontSize:26,fontWeight:FontWeight.w900)),
    if(!linked)const Padding(padding:EdgeInsets.only(top:12),child:Text('Standalone invoice: not deducted from a quotation’s remaining balance.')),
  ]));
  Future<void> review() async{
    if(busy||!validate())return;
    final c=charges!,v=vats!,n=net!,taxAmount=vat!;
    Map<String,dynamic> contextData={'company_snapshot':widget.quote?['company_snapshot']??{},'customer_snapshot':widget.quote?['customer_snapshot']??{'name':widget.customerLabel},'project_snapshot':widget.quote?['project_snapshot']??{'name':widget.projectLabel}};
    if(widget.draftSaver==null){
      setState(()=>busy=true);
      try{contextData=await currentDocumentContext(widget.companyId,widget.projectId);}
      catch(failure, stack){
        reportFailure(ErpOperation.invoiceEditor, failure, stack);
        if(mounted)setState(()=>error='Could not load company details.');return;}
      finally{if(mounted)setState(()=>busy=false);}
      if(!mounted)return;
    }
    final previewLines=tax?<Map<String,dynamic>>[]:[for(var i=0;i<lines.length;i++)<String,dynamic>{
      ...lines[i].original,
      if(mode!='items')...lines[i].copyInput,
      'line_no':i+1,'rate':mode=='items'?lines[i].original['rate']:num.parse(lines[i].rate.text),
      'charge_fils':c[i],'line_vat_fils':v[i],'billing_mode':mode,
      if(mode=='items')'work_percent':lines[i].percent.text.trim(),
    }];
    await showCommercialPreview(context,CommercialDocument({...payload,...contextData,'kind':widget.kind,'quote_number':widget.quote?['quote_number'],'created_at':DateTime.now().toUtc().toIso8601String(),'lines':previewLines,'net_fils':n,'vat_fils':taxAmount,'total_fils':n+taxAmount},invoice:true));
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:false,onPopInvokedWithResult:(didPop,result){if(!didPop)cancel();},child:DocumentEditorShell(
    title:tax?'New tax invoice':'New invoice',subtitle:widget.projectLabel,busy:busy,dirty:dirty,error:error,onCancel:cancel,onReview:review,onSave:save,saveLabel:'Save',idleLabel:'Not saved',
    main:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[details(),const SizedBox(height:18),if(tax)taxFields()else items(),const SizedBox(height:18),EditorPanel(title:'Notes',child:DocumentWordingField(controller:notes,suggestions:widget.notesSuggestions,label:'Notes',maxLines:3,enabled:!busy,onChanged:()=>setState(()=>error=null)))]),summary:summary(),
  ));
}

