import 'incident_monitor.dart';
import 'operation_recovery.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'quotation_pdf.dart';
import 'invoices_workspace.dart';
import 'service_catalog.dart';
import 'service_description_field.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';
import 'document_section_headers.dart';
import 'document_defaults.dart';
import 'document_wording_field.dart';
import 'managed_wording.dart';
import 'document_register.dart';
import 'record_actions.dart';
import 'commercial_document_format.dart';
import 'save_commercial_document.dart';
import 'dart:convert';

typedef QuoteRow=Map<String,dynamic>;
String _quoteId(){
  final r=Random.secure();
  final b=List<int>.generate(16,(_)=>r.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
class QuotationsWorkspace extends StatefulWidget{
  const QuotationsWorkspace({super.key,required this.companyId,required this.projectId,required this.kind,this.projectLabel='',this.customerLabel=''});
  final int companyId;
  final String projectId,kind,projectLabel,customerLabel;
  @override
  State<QuotationsWorkspace> createState()=>_QuotationsWorkspaceState();
}
class _QuotationsWorkspaceState extends State<QuotationsWorkspace>{
  final client=Supabase.instance.client;
  List<QuoteRow> rows=[];
  Map<String,String> lpos={};
  bool loading=true,busy=false,failed=false,ready=false;
  final search=TextEditingController();
  String statusFilter='all';
  Set<String> removed={};
  @override
  void dispose(){search.dispose();super.dispose();}
  String? message;
  String get label=>widget.kind=='variation'?'Variation':'Quotation';
  @override
  void initState(){super.initState();load();}
  Future<void> load() async {
    if(!mounted)return;
    setState((){loading=true;ready=false;});
    try{
      final out=<QuoteRow>[];
      for(var offset=0;;offset+=200){
        final company=widget.companyId,project=widget.projectId,kind=widget.kind,user=client.auth.currentUser?.id;
        final page=await recoverRead(()async=>await client.from('erp_quotes').select().eq('company_id',company).eq('project_id',project).eq('kind',kind).order('created_at',ascending:false).order('id').range(offset,offset+199),operation:ErpOperation.quoteLoad,stillActive:()=>mounted&&widget.companyId==company&&widget.projectId==project&&widget.kind==kind&&client.auth.currentUser?.id==user);
        out.addAll(page);if(page.length<200)break;
      }
      final orders=<String,String>{};
      if(widget.kind=='variation'){
        for(var offset=0;offset<out.length;offset+=100){
          final ids=out.skip(offset).take(100).map((r)=>r['id'] as String).toList();
          final records=await client.from('erp_variation_lpos').select('quote_id,lpo_number').eq('company_id',widget.companyId).inFilter('quote_id',ids);
          for(final r in records){orders[r['quote_id'] as String]=r['lpo_number'] as String;}
        }
      }
      final archived=await loadRemovedRecords(widget.companyId,'erp_quotes');
      if(mounted)setState((){removed=archived;rows=out;lpos=orders;loading=false;ready=true;});
    }catch(failure, stack){
      reportFailure(ErpOperation.quoteLoad, failure, stack);
      if(mounted)setState((){loading=false;failed=true;message='Unable to load quotations.';});}
  }
  Future<void> editor({QuoteRow? source,bool revise=false}) async {
    if(busy)return;
    setState(()=>busy=true);
    try{
      final settings=await client.from('erp_company').select('quotation_terms,legal_name,$documentDefaultFields').eq('id',widget.companyId).single();
      final services=await loadServices(widget.companyId,activeOnly:true);
      List<WordingOption> managed=[];
      try{managed=await loadManagedWording(widget.companyId);}catch(_){if(mounted)actionFeedback(context,'Saved wording unavailable. You can still enter text manually.');}
      if(!mounted)return;
      final saved=await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog:true,builder:(_)=>QuoteEditor(
        companyId:widget.companyId,projectId:widget.projectId,kind:widget.kind,
        source:source,revise:revise,defaultTerms:settings['quotation_terms'] as String? ?? '',defaultSubject:settings['quotation_subject'] as String? ?? '',defaultNotes:settings['quotation_notes'] as String? ?? '',extraUnits:parseDocumentUnits(settings['additional_units'] as String? ?? ''),services:services,subjectSuggestions:wordingOptions([settings['quotation_subject'],...managedWords(managed,'quotation_subject')]),termsSuggestions:wordingOptions([settings['quotation_terms'],...managedWords(managed,'quotation_terms')]),
        notesSuggestions:managedWords(managed,'quotation_notes'),projectLabel:widget.projectLabel,customerLabel:widget.customerLabel,companyLabel:settings['legal_name'] as String? ?? '',
      )));
      if(saved==true&&mounted)await load();
    }catch(failure, stack){
      reportFailure(ErpOperation.quoteEditor, failure, stack);
      if(mounted)setState((){failed=true;message='Could not open quotation editor.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> transition(QuoteRow row,String status) async {
    if(busy)return;
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(status=='approved'?'Confirm customer approval?':'Mark rejected?'),
      content:const Text('Confirm the customer decision for this quotation version.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm'))],
    ));
    if(ok!=true||!mounted)return;
    setState((){busy=true;message=null;});
    try{
      await client.from('erp_quotes').update({'status':status}).eq('company_id',widget.companyId).eq('project_id',widget.projectId).eq('id',row['id'] as String).eq('version',row['version'] as int).select('id').single();
      if(mounted){setState((){failed=false;message='Quotation updated.';});await load();}
    }catch(_){if(mounted){setState((){failed=true;message='Update not confirmed. Refresh and review the latest version.';});await load();}}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> unapproveQuote(QuoteRow row) async {
    if(busy)return;
    setState(()=>busy=true);
    try{
      final confirmed=await showDialog<bool>(context:context,builder:(_)=>UnapproveQuoteDialog(number:visibleQuotationNumber(row)));
      if(confirmed!=true||!mounted)return;
      await client.from('erp_quote_unapprovals').insert({'company_id':widget.companyId,'quote_id':row['id'],'expected_version':row['version']}).select('id').single();
      if(!mounted)return;
      setState((){failed=false;message='Approval removed. You can revise the latest saved quotation and approve it again.';});
      await load();
    }on PostgrestException catch(e){
      if(mounted)await showDialog<void>(context:context,builder:(context)=>AlertDialog(title:const Text('Cannot unapprove quotation'),content:Text(e.message),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('OK'))]));
    }catch(_){
      if(mounted)actionFeedback(context,'Unapproval not confirmed. Refresh the register before retrying.');
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> download(QuoteRow row) async {
    if(busy)return;
    setState(()=>busy=true);
    try{await saveQuotationPdf(context,row);}
    catch(failure, stack){
      reportFailure(ErpOperation.quoteExport, failure, stack);
      if(mounted)setState((){failed=true;message='PDF export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> convert(QuoteRow row,String kind) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await openInvoiceEditor(context,companyId:widget.companyId,projectId:widget.projectId,kind:kind,quote:row,projectLabel:widget.projectLabel,customerLabel:widget.customerLabel);
      if(saved&&mounted)setState((){failed=false;message='Check the invoice in the project invoice tab.';});
    }catch(failure, stack){
      reportFailure(ErpOperation.invoiceEditor, failure, stack);
      if(mounted)setState((){failed=true;message='Could not open invoice conversion.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  bool canRecordLpo(QuoteRow row)=>!removed.contains(row['id']) &&
    ((row['status']=='issued'&&latest(row)) || effective(row));
  Future<void> editLpo(QuoteRow row) async{
    if(busy||!canRecordLpo(row))return;
    final id=row['id'] as String;
    final number=await showDialog<String>(context:context,builder:(_)=>VariationLpoEditor(initialValue:lpos[id]??''));
    if(number==null||!mounted)return;
    setState((){busy=true;message=null;});
    try{
      if(lpos.containsKey(id)){
        await client.from('erp_variation_lpos').update({'lpo_number':number}).eq('company_id',widget.companyId).eq('quote_id',id).select('quote_id').single();
      }else{
        await client.from('erp_variation_lpos').insert({'company_id':widget.companyId,'quote_id':id,'lpo_number':number}).select('quote_id').single();
      }
      if(mounted){setState((){failed=false;message='Variation LPO updated.';});await load();}
    }catch(_){if(mounted){setState((){failed=true;message='LPO save not confirmed. Refresh and retry.';});await load();}}
    finally{if(mounted)setState(()=>busy=false);}
  }
  bool latest(QuoteRow row)=>!rows.any((r)=>r['family_id']==row['family_id']&&(r['revision'] as num)>(row['revision'] as num));
  bool effective(QuoteRow row)=>row['status']=='approved'&&!rows.any((r)=>r['family_id']==row['family_id']&&r['status']=='approved'&&(r['revision'] as num)>(row['revision'] as num));
  Future<void> deleteDraft(QuoteRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final deleted=await deleteUnusedRecord(context,table:'erp_quotes',companyId:widget.companyId,id:row['id'] as String,label:'quotation draft',version:row['version'] as int);
      if(deleted&&mounted)await load();
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> cancelSavedQuote(QuoteRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final reason=await showDialog<String>(context:context,builder:(_)=>CancelQuoteDialog(number:visibleQuotationNumber(row)));
      if(reason==null||!mounted)return;
      await client.from('erp_quote_cancellations').insert({'company_id':widget.companyId,'family_id':row['family_id'],'quote_id':row['id'],'reason':reason}).select('family_id').single();
      if(!mounted)return;
      await load();
      if(mounted)actionFeedback(context,'Quotation cancelled successfully.');
    }on PostgrestException catch(e){
      if(mounted)await showDialog<void>(context:context,builder:(context)=>AlertDialog(title:const Text('Cannot cancel quotation'),content:Text(e.message),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('OK'))]));
    }catch(_){
      if(mounted)actionFeedback(context,'Cancellation not confirmed. Refresh the register before retrying.');
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> removeDocument(QuoteRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      if(await removeFromRegister(context,companyId:widget.companyId,entity:'erp_quotes',id:row['id'] as String,label:'quotation')&&mounted)await load();
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Widget card(QuoteRow row){
    final draft=row['status']=='draft',current=latest(row);
    return Card(child:ExpansionTile(
      key:PageStorageKey('quote-${row['id']}'),
      title:QuotationCardHeading(row:row,accepted:effective(row)),
      subtitle:QuotationCardMetadata(row:row,variation:widget.kind=='variation',lpo:lpos[row['id']]),
      trailing:draft?Row(mainAxisSize:MainAxisSize.min,children:[IconButton(tooltip:'Delete draft',onPressed:busy?null:()=>deleteDraft(row),icon:const Icon(Icons.delete_outline)),const Icon(Icons.expand_more)]):null,
      childrenPadding:const EdgeInsets.all(20),
      children:[
        if(widget.kind=='variation'&&(row['status']=='issued'||row['status']=='approved'))
          ListTile(contentPadding:EdgeInsets.zero,title:Text((lpos[row['id']]??'').trim().isEmpty?'LPO not received':'LPO: ${lpos[row['id']]}'),trailing:OutlinedButton(onPressed:busy||!canRecordLpo(row)?null:()=>editLpo(row),child:const Text('Record LPO'))),
        Align(alignment:Alignment.centerRight,child:Text('Discount AED ${quoteMoney((row['discount_fils'] as num).toInt())} · VAT AED ${quoteMoney((row['vat_fils'] as num).toInt())}')),
        const SizedBox(height:8),
        if(removed.contains(row['id']))const Text('Removed from active register · accounting history retained'),
        Wrap(spacing:8,runSpacing:8,children:[
          if(!draft&&!removed.contains(row['id']))OutlinedButton.icon(onPressed:busy?null:()=>removeDocument(row),icon:const Icon(Icons.delete_outline),label:const Text('Remove from register')),
          if(draft)...[
            OutlinedButton(onPressed:busy?null:()=>editor(source:row),child:const Text('Edit')),
            OutlinedButton.icon(onPressed:busy?null:()=>deleteDraft(row),icon:const Icon(Icons.delete_outline),label:const Text('Delete draft')),

          ]else...[
            OutlinedButton.icon(onPressed:busy?null:()=>showCommercialPreview(context,CommercialDocument(row,invoice:false),saved:true),icon:const Icon(Icons.visibility_outlined),label:const Text('Preview')),
            OutlinedButton.icon(onPressed:busy?null:()=>download(row),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('PDF')),
            if(current&&row['status']!='cancelled'&&row['status']!='approved')OutlinedButton(onPressed:busy?null:()=>editor(source:row,revise:true),child:const Text('Edit / revise')),
            if(current&&row['status']=='issued')...[
              FilledButton(onPressed:busy?null:()=>transition(row,'approved'),child:const Text('Approve')),
              OutlinedButton(onPressed:busy?null:()=>transition(row,'rejected'),child:const Text('Reject / cancel')),
            ],
            if(row['status']!='cancelled')OutlinedButton.icon(onPressed:busy?null:()=>cancelSavedQuote(row),icon:const Icon(Icons.delete_outline),label:const Text('Delete / cancel')),
            if(effective(row))...[
              if(!removed.contains(row['id']))OutlinedButton.icon(onPressed:busy?null:()=>unapproveQuote(row),icon:const Icon(Icons.undo),label:const Text('Unapprove')),
              FilledButton(onPressed:busy?null:()=>convert(row,'invoice'),child:const Text('Convert to invoice')),
              OutlinedButton(onPressed:busy?null:()=>convert(row,'tax_invoice'),child:const Text('Create tax invoice')),
            ],
          ],
        ]),
      ],
    ));
  }
  @override
  Widget build(BuildContext context){
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    if(!ready)return EditorPanel(title:'$label register unavailable',child:Column(children:[Text(message??'Could not load documents.'),OutlinedButton(onPressed:load,child:const Text('Retry'))]));
    final activeRows=rows.where((r)=>statusFilter=='removed'?removed.contains(r['id']):!removed.contains(r['id'])&&(statusFilter!='all'||r['status']!='cancelled')).toList();
    final visible=filterDocuments(activeRows,search.text,statusFilter,searchable:(r)=>'${r['quote_number']??''} ${r['subject']} ${lpos[r['id']]??''}',state:(r)=>removed.contains(r['id'])?'removed':r['status'].toString());
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      DocumentRegisterToolbar(title:'$label register',description:'Review saved versions and create new documents. Revisions retain earlier versions.',createLabel:'New $label',total:rows.length,visible:visible.length,search:search,status:statusFilter,statuses:const {'all':'Active documents','draft':'Draft','issued':'Saved','approved':'Approved','rejected':'Rejected','cancelled':'Cancelled','removed':'Removed records'},onSearch:(_)=>setState((){}),onStatus:(v)=>setState(()=>statusFilter=v),onRefresh:load,onCreate:()=>editor(),disabled:busy),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800))),
      if(busy)const LinearProgressIndicator(),
      const SizedBox(height:16),
      if(visible.isEmpty)EditorPanel(title:rows.isEmpty?'No ${label.toLowerCase()}s yet':'No matching documents',child:Text(rows.isEmpty?'Create your first document for this project.':'Try another search or status filter.'))
      else for(final row in visible)card(row),
    ]);
  }
}

class UnapproveQuoteDialog extends StatelessWidget{
  const UnapproveQuoteDialog({super.key,required this.number});
  final String number;
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Unapprove quotation?'),
    content:Text('Remove approval for $number and any earlier approved revisions of the same quotation? The original documents will be retained. You can revise and approve the latest version again. Linked invoice history or drafts prevent this action.'),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Unapprove')),
    ],
  );
}

/// Concise register summary: the original document subject is kept in the
/// expanded details and PDF, never used as the collapsed card heading.
class QuotationCardHeading extends StatelessWidget{
  const QuotationCardHeading({super.key,required this.row,required this.accepted});
  final QuoteRow row;
  final bool accepted;
  @override
  Widget build(BuildContext context){
    final state=row['status'];
    final status=accepted?'Approved · Current':switch(state){
      'approved'=>'Approved','issued'=>'Saved','rejected'=>'Rejected','cancelled'=>'Cancelled',_=>'Draft',
    };
    final color=switch(state){
      'approved'=>const Color(0xFF176D54),'rejected'||'cancelled'=>const Color(0xFF8A4545),
      'issued'=>const Color(0xFF315D91),_=>ErpStyle.muted,
    };
    return Wrap(spacing:14,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      Text(visibleQuotationNumber(row).isEmpty?'Draft':visibleQuotationNumber(row),style:Theme.of(context).textTheme.titleMedium),
      Text('AED ${quoteMoney((row['total_fils'] as num).toInt())}',style:const TextStyle(fontSize:16,fontWeight:FontWeight.w800,color:ErpStyle.brand)),
      Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(8)),child:Text(status,style:TextStyle(color:color,fontSize:12,fontWeight:FontWeight.w700))),
    ]);
  }
}
class QuotationCardMetadata extends StatelessWidget{
  const QuotationCardMetadata({super.key,required this.row,this.variation=false,this.lpo});
  final QuoteRow row;
  final bool variation;
  final String? lpo;
  @override
  Widget build(BuildContext context){
    final issued=row['issued_at']!=null;
    final date=DateTime.tryParse((row['issued_at']??row['created_at']??'').toString())?.toUtc().add(const Duration(hours:4));
    final formatted=date==null?null:'${date.day.toString().padLeft(2,'0')}/${date.month.toString().padLeft(2,'0')}/${date.year}';
    final count=(row['lines'] as List? ?? []).length;
    final revision=(row['revision'] as num?)?.toInt()??0;
    return Padding(padding:const EdgeInsets.only(top:6),child:Text([
      if(formatted!=null)'${issued?'Issued':'Created'} $formatted',
      revision==0?'Original':'Revision $revision',
      '$count ${count==1?'item':'items'}',
      if(variation&&(row['status']=='issued'||row['status']=='approved'))(lpo??'').trim().isEmpty?'LPO pending':'LPO: $lpo',
    ].join(' · '),style:Theme.of(context).textTheme.bodySmall));
  }
}

class _Line{
  _Line([Map? row]):desc=TextEditingController(text:row?['description']?.toString()??''),qty=TextEditingController(text:row?['quantity']?.toString()??'1'),rate=TextEditingController(text:row?['rate']?.toString()??'0'),unit=row?['unit']?.toString()??'SQM';
  final TextEditingController desc,qty,rate;
  String unit;
  int? get amount=>quoteLineFils(qty.text,rate.text,unit);
  void dispose(){desc.dispose();qty.dispose();rate.dispose();}
  QuoteRow get payload=>{'description':desc.text.trim(),'quantity':qty.text.trim(),'rate':rate.text.trim(),'unit':unit};
}
/// Draft persistence remains the existing company/project scoped optimistic write.
typedef QuoteDraftSaver=Future<void> Function(String id,QuoteRow payload);
class QuoteEditor extends StatefulWidget{
  const QuoteEditor({super.key,required this.companyId,required this.projectId,required this.kind,required this.defaultTerms,this.source,required this.revise,this.defaultSubject='',this.defaultNotes='',this.extraUnits=const [],this.services=const [],this.subjectSuggestions=const [],this.termsSuggestions=const [],this.notesSuggestions=const [],this.projectLabel='',this.customerLabel='',this.companyLabel='',this.draftSaver});
  final int companyId;
  final String projectId,kind,defaultTerms,defaultSubject,defaultNotes,projectLabel,customerLabel,companyLabel;
  final List<String> extraUnits;
  final QuoteRow? source;
  final bool revise;
  final List<ServiceRow> services;
  final List<String> subjectSuggestions,termsSuggestions,notesSuggestions;
  final QuoteDraftSaver? draftSaver;
  @override
  State<QuoteEditor> createState()=>_QuoteEditorState();
}
class _QuoteEditorState extends State<QuoteEditor>{
  late final String id=widget.source!=null&&!widget.revise?widget.source!['id'] as String:_quoteId();
  bool saveUncertain=false;
  late int? retryVersion=widget.source!=null&&!widget.revise?widget.source!['version'] as int:null;
  late final fields={for(final key in ['subject','attention','introduction','notes','terms'])key:TextEditingController(text:widget.source?[key]?.toString()??(key=='terms'?widget.defaultTerms:key=='subject'?widget.defaultSubject:key=='notes'?widget.defaultNotes:''))};
  late final lines=widget.source==null?<_Line>[_Line()]:[for(final item in widget.source!['lines'] as List)_Line(item as Map)];
  late final sectionHeaders=DocumentSectionHeaders(widget.source?['section_headers']);
  late String discountKind=widget.source?['discount_kind'] as String? ?? 'none';
  late final discount=TextEditingController(text:widget.source?['discount_value']?.toString()??'0');
  late final String initialPayload;
  bool busy=false,closing=false;
  String? error;
  String get label=>widget.kind=='variation'?'variation':'quotation';
  String get title=>widget.revise?'Revise $label':widget.source==null?'New $label':'Edit $label draft';
  QuoteTotals? get totals=>lines.any((l)=>l.amount==null)?null:calculateQuote(lines.map((l)=>l.amount!).toList(),discountKind,discount.text);
  QuoteRow get payload=>{for(final e in fields.entries)e.key:e.value.text.trim(),'lines':lines.map((l)=>l.payload).toList(),'section_headers':sectionHeaders.payload,'discount_kind':discountKind,'discount_value':discountKind=='none'?'0':discount.text.trim()};
  bool get dirty=>jsonEncode(payload)!=initialPayload;
  @override
  void initState(){super.initState();initialPayload=jsonEncode(payload);}
  @override
  void dispose(){for(final c in fields.values){c.dispose();}for(final l in lines){l.dispose();}discount.dispose();super.dispose();}
  bool validate(){
    if(lines.isEmpty||lines.length>commercialLineLimit||totals==null||totals!.net<=0||fields['subject']!.text.trim().isEmpty||fields['subject']!.text.trim().length>250||lines.any((l)=>l.desc.text.trim().isEmpty||l.desc.text.trim().length>1500)){
      setState(()=>error='Enter a subject, valid quantities, rates, descriptions and discount.');return false;
    }
    return true;
  }
  Future<void> save() async {
    if(busy||closing||!validate())return;
    final values=payload;
    setState((){busy=true;error=null;});
    try{
      if(widget.draftSaver!=null){
        await widget.draftSaver!(id,values);
      }else{
        await saveCommercialDocument(table:'erp_quotes',companyId:widget.companyId,projectId:widget.projectId,id:id,values:values,identity:{'kind':widget.kind,if(widget.revise)'previous_id':widget.source!['id']},expectedVersion:retryVersion,expectedNet:totals!.net,expectedVat:totals!.vat);
      }
      if(mounted){actionFeedback(context,'Document saved successfully.');Navigator.pop(context,true);}
    }on CommercialSaveRejected catch(e,stack){
      if(e.draftVersion!=null){
        reportFailure(ErpOperation.documentIssue,e,stack);
        retryVersion=e.draftVersion;
      }
      if(mounted)setState(()=>error=e.message);
    }on PostgrestException catch(e, stack){
      reportFailure(ErpOperation.quoteSave, e, stack);
      if(mounted)setState((){saveUncertain=true;error='Could not save the document. Check the original document in the register before retrying.';});
    }catch(failure, stack){
      reportFailure(ErpOperation.quoteSave, failure, stack);
      if(mounted)setState((){saveUncertain=true;error='Save not confirmed. Your entries are still here. Check the original document in the register before trying again.';});
    }
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> cancel() async{
    if(busy||closing)return;
    if(!dirty){Navigator.pop(context,saveUncertain||retryVersion!=null);return;}
    setState(()=>closing=true);
    final discard=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Discard unsaved changes?'),
      content:const Text('Your changes to this draft have not been saved.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))],
    ));
    if(!mounted)return;
    setState(()=>closing=false);
    if(discard==true)Navigator.pop(context,saveUncertain||retryVersion!=null);
  }
  Future<void> pickService(_Line line) async{
    final service=await showDialog<ServiceRow>(context:context,builder:(_)=>ServicePicker(services:widget.services));
    if(service==null||!mounted)return;
    applyService(line,service);
  }
  void applyService(_Line line,ServiceRow service){
    if(busy||!lines.contains(line))return;
    setState((){
      line.desc.text=service['description'].toString();
      line.unit=service['unit'] as String;
      line.rate.text=serviceRateText(service);
    });
  }
  void insertLine(int i,{DocumentSectionHeading? after})=>setState((){
    if(lines.length>=commercialLineLimit)return;
    sectionHeaders.insertItem(i,after:after);lines.insert(i,_Line());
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
    onRow:busy||lines.length>=commercialLineLimit?null:()=>insertLine(i),
    onHeader:busy||sectionHeaders.headings.length>=200?null:()=>addHeading(i),
  );
  Widget headingRow(DocumentSectionHeading h)=>DocumentHeadingRow(key:ObjectKey(h),heading:h,
    onEdit:busy?null:()=>editHeading(h),onRemove:busy?null:()=>setState(()=>sectionHeaders.headings.remove(h)),
    onRow:busy||lines.length>=commercialLineLimit?null:()=>insertLine(h.before,after:h),
    onHeader:busy||sectionHeaders.headings.length>=200?null:()=>addHeading(h.before,after:h),
  );
  void addLine()=>insertLine(lines.length,after:sectionHeaders.at(lines.length).lastOrNull);
  void duplicateLine(int i)=>setState((){if(lines.length>=commercialLineLimit)return;sectionHeaders.insertItem(i+1);lines.insert(i+1,_Line(lines[i].payload));});
  void removeLine(int i){
    final removed=lines[i];
    setState((){sectionHeaders.removeItem(i);lines.removeAt(i);});
    // Dispose after the removed TextFields have been unmounted.
    WidgetsBinding.instance.addPostFrameCallback((_)=>removed.dispose());
  }
  Widget field(TextEditingController c,String label,{bool numeric=false,int maxLines=1,Key? key})=>TextField(
    key:key,controller:c,enabled:!busy,maxLines:maxLines,
    keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
    decoration:InputDecoration(labelText:label,alignLabelWithHint:maxLines>1),onChanged:(_)=>setState((){}),
  );
  Widget section(String heading,String detail,Widget child)=>EditorPanel(title:heading,description:detail,child:child);
  Widget details()=>section('Document details','Set the subject and customer-facing introduction.',Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    if(widget.revise)const Padding(padding:EdgeInsets.only(bottom:16),child:Text('The original version is retained. The quotation number stays the same; the revision is tracked separately.')),
    if(widget.projectLabel.isNotEmpty||widget.customerLabel.isNotEmpty)...[
      Wrap(spacing:24,runSpacing:12,children:[
        if(widget.projectLabel.isNotEmpty)info('PROJECT',widget.projectLabel),
        if(widget.customerLabel.isNotEmpty)info('CUSTOMER',widget.customerLabel),
      ]),
      const SizedBox(height:20),
    ],
    LayoutBuilder(builder:(context,c){
      final subject=DocumentWordingField(fieldKey:const ValueKey('quote-subject'),controller:fields['subject']!,suggestions:wordingOptions([widget.defaultSubject,...widget.subjectSuggestions]),label:'Subject *',enabled:!busy,onChanged:()=>setState((){}));
      final attention=field(fields['attention']!,'Kind attention');
      if(c.maxWidth<560)return Column(children:[subject,const SizedBox(height:16),attention]);
      return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(flex:3,child:subject),const SizedBox(width:16),Expanded(flex:2,child:attention)]);
    }),
    const SizedBox(height:16),
    field(fields['introduction']!,'Introduction',maxLines:3),
  ]));
  Widget info(String caption,String value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
    Text(caption,style:const TextStyle(fontSize:10,fontWeight:FontWeight.w700,letterSpacing:0.8,color:ErpStyle.muted)),
    const SizedBox(height:5),Text(value,style:const TextStyle(fontWeight:FontWeight.w700)),
  ]);
  late final customUnits=<String>{...widget.extraUnits,...widget.services.map((s)=>s['unit'].toString())};
  Widget unitField(_Line line)=>DocumentUnitField(value:line.unit,units:{...customUnits,...lines.map((l)=>l.unit)},onChanged:busy?null:(v)=>setState((){customUnits.add(v);line.unit=v;}));
  Widget lineActions(int i)=>Row(mainAxisSize:MainAxisSize.min,children:[
    IconButton(tooltip:'Duplicate item ${i+1}',onPressed:busy||lines.length>=commercialLineLimit?null:()=>duplicateLine(i),icon:const Icon(Icons.copy_outlined,size:19)),
    IconButton(tooltip:'Remove item ${i+1}',onPressed:busy||lines.length==1?null:()=>removeLine(i),icon:const Icon(Icons.delete_outline,size:20)),
  ]);
  Widget amount(_Line line)=>Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
    const Text('AMOUNT',style:TextStyle(fontSize:10,fontWeight:FontWeight.w700,color:ErpStyle.muted)),
    const SizedBox(height:5),
    Text(line.amount==null?'Invalid':'AED ${quoteMoney(line.amount!)}',textAlign:TextAlign.right,style:TextStyle(fontWeight:FontWeight.w700,color:line.amount==null?Colors.red:ErpStyle.ink)),
  ]);
  Widget lineRow(int i,bool wide){
    final line=lines[i];
    final description=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      ServiceDescriptionField(fieldKey:ObjectKey(line.desc),controller:line.desc,services:widget.services,label:'Description *',enabled:!busy,onChanged:(_)=>setState((){}),onSelected:(s)=>applyService(line,s)),
      if(widget.services.isNotEmpty)TextButton.icon(onPressed:busy?null:()=>pickService(line),icon:const Icon(Icons.search,size:17),label:const Text('Choose saved service')),
    ]);
    final quantity=field(line.qty,'Qty',numeric:true,key:ObjectKey(line.qty));
    final rate=field(line.rate,'Rate AED',numeric:true,key:ObjectKey(line.rate));
    return Container(key:ObjectKey(line),padding:const EdgeInsets.symmetric(vertical:16),decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:ErpStyle.line))),
      child:wide?Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        SizedBox(width:32,child:Padding(padding:const EdgeInsets.only(top:17),child:Text('${i+1}',style:const TextStyle(color:ErpStyle.muted,fontWeight:FontWeight.w700)))),
        Expanded(child:description),const SizedBox(width:12),
        SizedBox(width:88,child:quantity),const SizedBox(width:10),
        SizedBox(width:100,child:unitField(line)),const SizedBox(width:10),
        SizedBox(width:112,child:rate),const SizedBox(width:12),
        SizedBox(width:120,child:Padding(padding:const EdgeInsets.only(top:8),child:amount(line))),
        lineActions(i),
      ]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[Expanded(child:Text('Item ${i+1}',style:const TextStyle(fontWeight:FontWeight.w700))),lineActions(i)]),
        const SizedBox(height:8),description,const SizedBox(height:12),
        LayoutBuilder(builder:(context,c){
          if(c.maxWidth<270){return Column(children:[quantity,const SizedBox(height:12),unitField(line),const SizedBox(height:12),rate]);}
          if(c.maxWidth<340){return Column(children:[Row(children:[Expanded(child:quantity),const SizedBox(width:12),Expanded(child:unitField(line))]),const SizedBox(height:12),rate]);}
          return Row(children:[Expanded(child:quantity),const SizedBox(width:12),Expanded(child:unitField(line)),const SizedBox(width:12),Expanded(child:rate)]);
        }),
        const SizedBox(height:12),amount(line),
      ]),
    );
  }
  Widget items()=>section('Line items','Choose a saved service or enter a custom description. Rates are editable for this document.',LayoutBuilder(builder:(context,c){
    final wide=c.maxWidth>=840;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      insertControls(0),
      for(var i=0;i<=lines.length;i++)...[
        for(final h in sectionHeaders.at(i))headingRow(h),
        if(i<lines.length)...[lineRow(i,wide),insertControls(i+1)],
      ],
      const SizedBox(height:16),
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:8,runSpacing:8,children:[
        OutlinedButton.icon(onPressed:busy||lines.length>=commercialLineLimit?null:addLine,icon:const Icon(Icons.add),label:const Text('Add item')),
        Text('${lines.length} / $commercialLineLimit items',style:Theme.of(context).textTheme.bodySmall),
      ]),
    ]);
  }));
  Widget notes()=>section('Notes & terms','Optional notes and the terms included in the document.',Column(children:[
    DocumentWordingField(controller:fields['notes']!,suggestions:wordingOptions([widget.defaultNotes,...widget.notesSuggestions]),label:'Notes',maxLines:3,enabled:!busy,onChanged:()=>setState((){})),
    const SizedBox(height:16),
    DocumentWordingField(fieldKey:const ValueKey('quote-terms'),controller:fields['terms']!,suggestions:wordingOptions([widget.defaultTerms,...widget.termsSuggestions]),label:'Terms & conditions',maxLines:5,enabled:!busy,onChanged:()=>setState((){})),
  ]));
  Widget totalLine(String name,int value)=>Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Expanded(child:Text(name)),const SizedBox(width:8),Flexible(child:Text('AED ${quoteMoney(value)}',textAlign:TextAlign.right,style:const TextStyle(fontWeight:FontWeight.w700))),
  ]));
  Widget summary(){
    final t=totals;
    return section('Quotation summary','Live calculation · AED',Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:discountKind,isExpanded:true,decoration:const InputDecoration(labelText:'Discount'),items:const [
        DropdownMenuItem(value:'none',child:Text('No discount')),DropdownMenuItem(value:'amount',child:Text('Fixed amount')),DropdownMenuItem(value:'percent',child:Text('Percentage')),
      ],onChanged:busy?null:(v)=>setState(()=>discountKind=v!)),
      if(discountKind!='none')...[
        const SizedBox(height:12),
        field(discount,discountKind=='amount'?'Discount AED':'Discount %',numeric:true,key:const ValueKey('quote-discount')),
      ],
      const SizedBox(height:16),const Divider(),const SizedBox(height:8),
      if(t==null)const Text('Check quantity, rate and discount values.',style:TextStyle(color:Colors.red))
      else...[
        totalLine('Subtotal',t.subtotal),totalLine('Discount',t.discount),totalLine('Taxable amount',t.net),totalLine('VAT (5%)',t.vat),
        const SizedBox(height:12),
        Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFFE8F2E8),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('TOTAL INCLUDING VAT',style:TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:ErpStyle.brand)),
          const SizedBox(height:8),Text('AED ${quoteMoney(t.total)}',key:const ValueKey('quote-total'),style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900,color:ErpStyle.brand)),
          const SizedBox(height:8),Text(amountWords(t.total),style:const TextStyle(fontSize:12,color:ErpStyle.muted)),
        ])),
      ],
      const SizedBox(height:16),
      const Text('Save creates a numbered quotation immediately. Customer approval remains separate.',style:TextStyle(fontSize:12,color:ErpStyle.muted)),
    ]));
  }
  Future<void> review() async{
    if(busy||!validate())return;
    final t=totals!;
    Map<String,dynamic> liveContext={};
    if(widget.draftSaver==null){
      setState(()=>busy=true);
      try{liveContext=await currentDocumentContext(widget.companyId,widget.projectId);}
      catch(_){if(mounted)setState(()=>error='Could not load current document details for preview.');return;}
      finally{if(mounted)setState(()=>busy=false);}
      if(!mounted)return;
    }
    await showCommercialPreview(context,CommercialDocument({
      ...payload,'kind':widget.kind,'company_snapshot':widget.source?['company_snapshot']??{'legal_name':widget.companyLabel},'customer_snapshot':widget.source?['customer_snapshot']??{'name':widget.customerLabel},'project_snapshot':widget.source?['project_snapshot']??{'name':widget.projectLabel},
      ...liveContext,'created_at':DateTime.now().toUtc().toIso8601String(),
      'lines':[for(var i=0;i<lines.length;i++){...lines[i].payload,'line_no':i+1,'rate':num.parse(lines[i].rate.text),'gross_fils':lines[i].amount!}],
      'subtotal_fils':t.subtotal,'discount_fils':t.discount,'net_fils':t.net,'vat_fils':t.vat,'total_fils':t.total,
    },invoice:false));
  }
  @override
  Widget build(BuildContext context)=>PopScope(
    canPop:false,onPopInvokedWithResult:(didPop,result){if(!didPop)cancel();},
    child:DocumentEditorShell(
      title:title,subtitle:widget.companyLabel,
      busy:busy,dirty:dirty,onCancel:cancel,onReview:review,onSave:save,saveLabel:'Save',idleLabel:'Not saved',
      error:error,
      main:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[details(),const SizedBox(height:20),items(),const SizedBox(height:20),notes()]),
      summary:summary(),
    ),
  );
}

class VariationLpoEditor extends StatefulWidget{
  const VariationLpoEditor({super.key,required this.initialValue});
  final String initialValue;
  @override
  State<VariationLpoEditor> createState()=>_VariationLpoEditorState();
}
class _VariationLpoEditorState extends State<VariationLpoEditor>{
  late final controller=TextEditingController(text:widget.initialValue);
  @override
  void dispose(){controller.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Variation LPO'),
    content:TextField(controller:controller,maxLength:200,decoration:const InputDecoration(labelText:'LPO number',helperText:'Leave blank if not received.')),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,controller.text.trim()),child:const Text('Save'))],
  );
}

