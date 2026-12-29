import 'einvoice_outcome.dart';
import 'dart:math';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'einvoice_production_panel.dart';
import 'einvoice_credit_pdf.dart';
import 'pdf_export_dialog.dart';
import 'wafeq_live_setup.dart';
import 'commercial_document_format.dart';

int? creditFils(String value){
  final raw=value.trim();
  if(!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(raw))return null;
  final parts=raw.split('.');
  return int.parse(parts.first)*100+(parts.length==2?int.parse(parts[1].padRight(2,'0')):0);
}
Map<String,int>? creditPreview(Map original,int? net){
  final base=original['net_fils'],vat=original['vat_fils'],available=original['available_net_fils'],availableVat=original['available_vat_fils'];
  if(base is! int||vat is! int||available is! int||availableVat is! int||net==null||base<=0||base>1000000000000||available<0||available>base||net<=0||net>available)return null;
  int roundedVat(int n)=>(n*5+50)~/100;
  final prior=base-available,priorVat=vat-availableVat;
  if(vat!=roundedVat(base)||priorVat!=roundedVat(prior))return null;
  final reduction=roundedVat(prior+net)-priorVat;
  return {'net_fils':net,'vat_fils':reduction,'total_fils':net+reduction,'remaining_net_fils':available-net,'remaining_vat_fils':availableVat-reduction};
}
String money(Object? value)=>value is int?'AED ${docMoney(value)}':'—';
String creditStatus(Map r){
  if(r['status']=='abandoned')return 'Abandoned';
  if(r['status']=='posted'){
    if(r['delivery_status']!='delivered_confirmed'||r['reporting_status']!='reported')return 'Posted — subsequent status needs attention';
    return 'Posted to accounts';
  }
  if(r['status']=='accepted'){
    if(r['delivery_status']=='delivered_confirmed'&&r['reporting_status']=='reported')return r['xml_verified']==true?'Verified — not posted':'Reported — XML reconciliation pending';
    if(const ['failed','rejected','attention_required'].contains(r['delivery_status'])||const ['not_compliant','withdrawn'].contains(r['reporting_status']))return 'Needs attention';
    return 'Accepted — tracking';
  }
  if(r['status']=='submitting'||r['status']=='uncertain')return 'Submission unconfirmed';
  if(r['status']=='validated')return 'Validated — confirmation required';
  if(r['status']=='number_reserved')return 'Number reserved — not issued';
  return 'Planned — not issued';
}
String creditRequestId(){
  final random=Random.secure(),b=List<int>.generate(16,(_)=>random.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final hex=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
}
class EInvoiceCreditWorkspace extends StatefulWidget{
  const EInvoiceCreditWorkspace({super.key,required this.companyId,this.call=callLiveSetup,this.production=callProduction});
  final int companyId;
  final LiveSetupCall call;
  final ProductionCall production;
  @override
  State<EInvoiceCreditWorkspace> createState()=>_EInvoiceCreditWorkspaceState();
}
class _EInvoiceCreditWorkspaceState extends State<EInvoiceCreditWorkspace>{
  late Future<Map<String,dynamic>> future;
  final search=TextEditingController();
  bool mutating=false;
  @override
  void initState(){super.initState();load();}
  void load(){future=widget.call(widget.companyId,'list_credit_workspace');}
  @override
  void didUpdateWidget(covariant EInvoiceCreditWorkspace oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.call!=widget.call){search.clear();load();}
  }
  @override
  void dispose(){search.dispose();super.dispose();}
  Future<void> preview(Map original,bool planning)async{
    final company=widget.companyId;
    await showDialog<void>(context:context,builder:(_)=>CreditPreviewDialog(original:original,save:planning?(net,reason,requestId)async{
      final r=await widget.production(company,'plan_credit',{'original_submission_id':original['id'],'request_id':requestId,'net_fils':net,'reason':reason});
      if(r['status']!='planned_locally'||r['company_id']!=company||r['environment']!='live'||r['send_enabled']!=false||r['financial_posted']!=false)throw StateError('Credit draft not confirmed');
    }:null));
    if(mounted&&company==widget.companyId)setState(load);
  }
  Future<void> action(Map row,String kind)async{
    if(mutating)return;
    final company=widget.companyId,id=row['id'];
    if(id is! String)return;
    setState(()=>mutating=true);
    var message='Credit operation unavailable. Refresh the register.';
    try{
      if(kind=='pdf'||kind=='xml'){
        final out=await widget.production(company,'export_credit_document',{'draft_id':id});
        if(!mounted||company!=widget.companyId)return;
        if(out['company_id']!=company||out['draft_id']!=id||out['credit_note_number']!=row['credit_note_number']||out['total_fils']!=row['total_fils']||!verifiedCreditDocument(out)){message='Verified credit evidence unavailable.';}
        else{
          final name=out['credit_note_number'].toString();
          if(kind=='pdf'){
            final bytes=await buildVerifiedCreditPdf(out);
            if(!mounted||company!=widget.companyId)return;
            await showPdfExport(context,name,bytes);
          }else{
            await showFileExport(context,name,Uint8List.fromList(utf8.encode(out['xml_text'] as String)),extension:'xml',mimeType:'application/xml');
          }
          message='Document export dialog closed.';
        }
      }else if(kind=='prepare'){
        final v=await widget.production(company,'prepare_credit',{'draft_id':id});
        if(!mounted||company!=widget.companyId)return;
        final hash=v['payload_sha256'];
        if(v['status']!='confirmation_required'||v['company_id']!=company||v['environment']!='live'||v['draft_id']!=id||v['send_enabled']!=true||v['financial_posted']!=false||v['net_fils']!=row['net_fils']||v['vat_fils']!=row['vat_fils']||v['total_fils']!=row['total_fils']||hash is! String||!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)){
          message='Credit readiness could not be confirmed. No submission authorized.';
        }else{
          final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirm electronic credit note'),content:Text('Credit number: ${v['credit_note_number']}\nOriginal invoice: ${row['original_invoice_number']}\nTaxable credit: ${money(row['net_fils'])}\nVAT reduction: ${money(row['vat_fils'])}\nTotal credit: ${money(row['total_fils'])}\n\nConfirm transmission of this exact validated credit note. This does not automatically post accounting entries.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm & Submit Credit Note'))]));
          if(!mounted||company!=widget.companyId)return;
          if(yes==true){
            try{
              final out=await widget.production(company,'confirm_credit',{'draft_id':id,'confirmed':true,'payload_sha256':hash});
              message=out['company_id']==company&&out['environment']=='live'&&out['status']=='receipt_received_verification_pending'?'Receipt received. Automatic verification pending. Do not resend.':'Submission outcome unconfirmed. Check the register; do not resend.';
            }catch(_){message='Submission outcome unconfirmed. Check the register; do not resend.';}
          }else{message='Confirmation cancelled. No submission requested.';}
        }
      }else if(kind=='post'){
        final obs=row['observation_id'];
        if(obs is! String)return;
        final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Post verified credit'),content:Text('Reduce the invoice balance and VAT records by ${money(row['total_fils'])}. Existing excess payment allocations must be released first. No refund is made by posting.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm accounting posting'))]));
        if(!mounted||company!=widget.companyId)return;
        if(yes==true){
          final out=await widget.production(company,'post_credit',{'draft_id':id,'observation_id':obs,'confirmed':true});
          message=out['company_id']==company&&out['environment']=='live'&&out['status']=='posted'&&out['financial_posted']==true?'Credit posted to accounting records.':'Posting not confirmed. Check the register and payment allocations.';
        }else{message='Posting cancelled.';}
      }else if(kind=='abandon'){
        final controller=TextEditingController();
        final why=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Abandon unused credit draft'),content:TextField(controller:controller,maxLength:800,decoration:const InputDecoration(labelText:'Reason')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,controller.text.trim()),child:const Text('Abandon'))]));
        controller.dispose();
        if(!mounted||company!=widget.companyId)return;
        if(why!=null&&why.length>=8){
          final out=await widget.production(company,'abandon_credit',{'draft_id':id,'reason':why});
          message=out['company_id']==company&&out['environment']=='live'&&out['status']=='abandoned'?'Unused draft abandoned.':'Draft abandonment not confirmed. Only the newest unnumbered draft can be abandoned.';
        }else{message='No abandonment requested.';}
      }
    }catch(_){message='Credit operation unavailable. Refresh the register before retrying.';}
    finally{
      if(mounted&&company==widget.companyId){
        setState((){mutating=false;load();});
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));
      }
    }
  }
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Electronic credit notes',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:6),
    const Text('Prepare corrections against verified original e-invoices. Preview, submission verification and accounting posting are separate stages.'),
    const SizedBox(height:12),
    Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      SizedBox(width:260,child:TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Search original invoice or customer',prefixIcon:Icon(Icons.search)))),
      OutlinedButton.icon(onPressed:()=>setState(load),icon:const Icon(Icons.refresh),label:const Text('Refresh')),
    ]),
    const SizedBox(height:12),
    FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,state){
      if(state.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
      final data=state.data;
      if(state.hasError||data==null||data['company_id']!=widget.companyId||data['environment']!='live'||data['send_enabled']!=false||data['financial_posted']!=false||data['originals'] is! List||data['plans'] is! List)return const Text('Credit note workspace unavailable. Refresh to try again.');
      final planning=data['planning_enabled']==true,issuing=data['issuance_enabled']==true,posting=data['posting_enabled']==true;
      final originals=(data['originals'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId).toList();
      final plans=(data['plans'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId).toList();
      final q=search.text.trim().toLowerCase();
      final visible=originals.where((r)=>('${r['invoice_number']} ${r['buyer_name']}').toLowerCase().contains(q));
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:8,children:[Chip(label:Text('Verified originals: ${originals.length}')),Chip(label:Text('Active plans: ${plans.where((r)=>r['status']=='planned_locally').length}'))]),
        if(!planning)const Text('Production credit actions are locked. Previews are available; no financial record is created.'),
        if(mutating)const LinearProgressIndicator(),
        if(data['truncated']==true)const Text('Latest 50 originals and 50 plans only.'),
        const SizedBox(height:12),
        Text('Original invoices',style:Theme.of(context).textTheme.titleMedium),
        if(visible.isEmpty)Text(originals.isEmpty?'No verified live invoices are available for credit.':'No original invoices match your search.')
        else for(final r in visible)Card(child:ListTile(title:Text('${r['invoice_number']??'—'}'),subtitle:Text('${r['buyer_name']??'—'} • Available taxable credit: ${money(r['available_net_fils'])}'),trailing:OutlinedButton(onPressed:r['available_net_fils'] is int&&(r['available_net_fils'] as int)>0?()=>preview(r,planning):null,child:const Text('Preview credit')))),
        const Divider(height:30),
        Text('Credit draft history',style:Theme.of(context).textTheme.titleMedium),
        if(plans.isEmpty)const Text('No credit drafts yet.')
        else for(final p in plans)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('${p['credit_note_number']??'Credit draft'} • Original ${p['original_invoice_number']??'—'} • ${money(p['total_fils'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
          Text('${p['reason']??'—'}\n${creditStatus(p)}'),
          if(p['delivery_status']!=null)Text('${deliveryLabel(p['delivery_status'])} · FTA report  ${reportingLabel(p['reporting_status'])}'),
          Wrap(spacing:8,children:[
            if(p['xml_verified']==true&&const ['accepted','posted'].contains(p['status'])&&p['delivery_status']=='delivered_confirmed'&&p['reporting_status']=='reported')...[
              OutlinedButton.icon(onPressed:mutating?null:()=>action(p,'pdf'),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Tax credit PDF')),
              OutlinedButton.icon(onPressed:mutating?null:()=>action(p,'xml'),icon:const Icon(Icons.download_outlined),label:const Text('Download e-credit note')),
            ],
            if(planning&&p['status']=='planned_locally')TextButton(onPressed:mutating?null:()=>action(p,'abandon'),child:const Text('Abandon draft')),
            if(issuing&&const ['planned_locally','number_reserved','validated'].contains(p['status']))OutlinedButton(onPressed:mutating?null:()=>action(p,'prepare'),child:const Text('Review for submission')),
            if(posting&&p['status']=='accepted'&&p['delivery_status']=='delivered_confirmed'&&p['reporting_status']=='reported'&&p['xml_verified']==true)FilledButton(onPressed:mutating?null:()=>action(p,'post'),child:const Text('Post to accounts')),
          ]),
        ]))),
      ]);
    }),
  ])));
}
class CreditPreviewDialog extends StatefulWidget{
  const CreditPreviewDialog({super.key,required this.original,this.save});
  final Map original;
  final Future<void> Function(int net,String reason,String requestId)? save;
  @override
  State<CreditPreviewDialog> createState()=>_CreditPreviewDialogState();
}
class _CreditPreviewDialogState extends State<CreditPreviewDialog>{
  final amount=TextEditingController(),reason=TextEditingController();
  bool full=false,busy=false,attempted=false;
  String? message;
  @override
  void dispose(){amount.dispose();reason.dispose();super.dispose();}
  Future<void> savePlan(Map<String,int> p)async{
    if(busy||attempted||widget.save==null||reason.text.trim().length<8)return;
    setState((){busy=true;attempted=true;});
    try{
      await widget.save!(p['net_fils']!,reason.text.trim(),creditRequestId());
      if(mounted)Navigator.pop(context);
    }catch(_){if(mounted)setState(()=>message='Draft save unconfirmed. Close and refresh the register before retrying.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> export(Map<String,int> p)async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final bytes=await buildCreditPreviewPdf(widget.original,p,reason.text.trim());
      if(mounted)await showPdfExport(context,'Credit-draft-preview-${widget.original['invoice_number']??'invoice'}',bytes);
    }catch(_){if(mounted)setState(()=>message='Preview export unavailable.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context){
    final available=widget.original['available_net_fils'];
    final net=full&&available is int?available:creditFils(amount.text);
    final p=creditPreview(widget.original,net);
    return AlertDialog(title:Text('Credit preview • ${widget.original['invoice_number']}'),
      content:SizedBox(width:480,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Available taxable amount: ${money(available)}'),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Full remaining credit'),value:full,onChanged:busy||attempted?null:(v)=>setState(()=>full=v)),
        if(!full)TextField(controller:amount,enabled:!busy&&!attempted,keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Taxable credit amount (AED)')),
        TextField(controller:reason,enabled:!busy&&!attempted,maxLength:800,maxLines:2,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Correction reason')),
        const Divider(),
        if(p==null)const Text('Enter a valid amount within the available credit.')
        else ...[
          Text('Taxable credit: ${money(p['net_fils'])}'),
          Text('VAT reduction: ${money(p['vat_fils'])}'),
          Text('Total credit: ${money(p['total_fils'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
          Text('Remaining taxable credit capacity: ${money(p['remaining_net_fils'])}'),
        ],
        const SizedBox(height:12),
        Text(widget.save==null?'Preview only. Saving, issuing, sending and posting are not enabled.':'Saving creates a local draft only. No invoice balance or VAT changes.'),
        if(message!=null)Text(message!),
        if(busy)const LinearProgressIndicator(),
      ]))),
      actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Close')),
        if(p!=null)OutlinedButton(onPressed:busy?null:()=>export(p),child:const Text('Export draft PDF')),
        if(widget.save!=null&&p!=null)FilledButton(onPressed:busy||attempted||reason.text.trim().length<8?null:()=>savePlan(p),child:const Text('Save credit draft'))],
    );
  }
}
