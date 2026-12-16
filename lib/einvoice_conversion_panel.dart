import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';
import 'einvoice_draft_register.dart' show LocalDraftRecheck, recheckLocalDraft;

typedef EInvoicePreviewCall=Future<Map<String,dynamic>> Function(int companyId,String invoiceId);
Future<Map<String,dynamic>> loadEInvoicePreview(int companyId,String invoiceId) async{
  final result=await Supabase.instance.client.functions.invoke('wafeq-sandbox-connect',body:{'company_id':companyId,'action':'preview_erp_invoice','invoice_id':invoiceId});
  if(result.status!=200||result.data is! Map)throw StateError('Local preparation failed');
  return Map<String,dynamic>.from(result.data as Map);
}
typedef EInvoiceDraftCall=Future<Map<String,dynamic>> Function(int companyId,String invoiceId,Map<String,dynamic> options);
Future<Map<String,dynamic>> loadEInvoiceDraft(int companyId,String invoiceId,Map<String,dynamic> options) async{
  final result=await Supabase.instance.client.functions.invoke('wafeq-sandbox-connect',body:{'company_id':companyId,'action':'prepare_erp_draft','invoice_id':invoiceId,'options':options});
  if(result.status!=200||result.data is! Map)throw StateError('Local draft preparation failed');
  return Map<String,dynamic>.from(result.data as Map);
}
Future<Map<String,dynamic>> loadReviewedEInvoiceDraft(int companyId,String invoiceId,Map<String,dynamic> options) async{
  final result=await Supabase.instance.client.functions.invoke('wafeq-sandbox-connect',body:{'company_id':companyId,'action':'prepare_reviewed_erp_draft','invoice_id':invoiceId,'options':options});
  if(result.status!=200||result.data is! Map)throw StateError('Local review preparation failed');
  return Map<String,dynamic>.from(result.data as Map);
}
const _messages={
  'draft_save_unconfirmed':'Draft storage could not be confirmed. Recheck the saved invoice and retry.',
  'invalid_due_date':'Choose a valid payment due date on or after the invoice date.',
  'confirm_preparation':'Confirm the customer details, billing history and tax treatment.',
  'select_billing_stage':'Select the billing stage.',
  'invalid_prior_selection':'Previous invoices are unavailable or inconsistent. Recheck the saved invoice.',
  'overbilling':'Previous billing and this invoice exceed the contract amount.',
  'stage_history_mismatch':'The selected billing stage does not agree with the previous billing and remaining amount.',
  'complete_party_details':'Complete the listed company or customer details before building the draft.',
  'unsupported_document':'Only issued, non-cancelled percentage tax invoices are supported in this step.',
  'missing_document_fields':'Invoice description is missing.',
  'totals_mismatch':'Saved taxable amount, VAT or total does not reconcile.',
  'invalid_percentage':'Invoice percentage is invalid.',
  'percentage_mismatch':'Percentage does not match the billed amount.',
  'invalid_lines':'Saved line information is invalid.',
  'line_reconciliation_failed':'Invoice line amounts do not reconcile.',
  'invoice_unavailable':'Saved invoice is unavailable. Refresh the register.',
  'invalid_document_id':'Invalid invoice identity.',
  'invalid_history':'Invoice history could not be verified.',
  'access_denied':'Company access denied.',
  'document_date_or_number':'Review invoice number and dates.',
  'seller_identity_details':'The issued invoice is missing seller name, address or valid VAT registration. Compare with the current company profile below.',
  'seller_structured_address':'Complete the company structured address.',
  'seller_tin_review':'Entered company TIN does not match the TIN suggested by the issued invoice TRN. Check the official registration details.',
  'buyer_identity_details':'Review saved customer name, address and VAT registration.',
  'buyer_snapshot_review':'Current customer details differ from the issued invoice, or the buyer is not a company.',
  'buyer_tin_review':'Customer TIN needs separate identity review.',
  'buyer_structured_address':'Complete or confirm the structured customer address.',
  'buyer_licence_review':'Review customer licence details.',
  'contract_history_review':'Confirm the contract and earlier invoices. Manual invoices have no reliable automatic contract link.',
  'prior_einvoice_confirmation':'Confirm that prior referenced invoices were electronically issued.',
  'prior_credit_einvoice_review':'Confirm whether earlier reversed invoices and credit notes require electronic reporting before sending.',
  'scope_and_tax_review':'Confirm this is an in-scope standard-rated supply, not a duplicate payment claim.',
  'due_date_review':'Confirm the payment due date.',
  'production_identity_review':'Verify the production taxpayer and buyer electronic identity.',
};
String _message(Object? code)=>_messages[code]??'Review required.';
String _money(Object? value)=>value is num?'AED ${docMoney(value)}':'Not verified';

const eInvoicePaymentTerms=<int,String>{0:'Due on receipt',7:'Within 7 days',15:'Within 15 days',30:'Within 30 days',60:'Within 60 days'};
String _calendarDate(DateTime value)=>'${value.year.toString().padLeft(4,'0')}-${value.month.toString().padLeft(2,'0')}-${value.day.toString().padLeft(2,'0')}';

/// Calendar days from the saved invoice date, independent of device timezone.
String? eInvoiceDueDate(String? issueDate,int days){
  if(!eInvoicePaymentTerms.containsKey(days)||issueDate==null||!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(issueDate))return null;
  final issue=DateTime.tryParse(issueDate);
  if(issue==null||_calendarDate(issue)!=issueDate)return null;
  final due=DateTime.utc(issue.year,issue.month,issue.day).add(Duration(days:days));
  if(due.year>9999)return null;
  return _calendarDate(due);
}

class EInvoiceConversionPanel extends StatefulWidget{
  const EInvoiceConversionPanel({super.key,required this.companyId,required this.invoiceId,this.call=loadEInvoicePreview,this.draftCall=loadEInvoiceDraft,this.recheck=recheckLocalDraft,this.simple=false});
  final int companyId;
  final String invoiceId;
  final EInvoicePreviewCall call;
  final EInvoiceDraftCall draftCall;
  final LocalDraftRecheck recheck;
  final bool simple;
  @override
  State<EInvoiceConversionPanel> createState()=>_EInvoiceConversionPanelState();
}
class _EInvoiceConversionPanelState extends State<EInvoiceConversionPanel>{
  bool busy=false;
  Map<String,dynamic>? result,draftResult;
  String? stage,dueDate;
  int? paymentTermDays;
  bool detailsConfirmed=false,historyConfirmed=false,scopeConfirmed=false;
  final selectedPrior=<String>{};
  static const stages={'advance':'Advance','progress':'Progress','final':'Final','standalone':'Full invoice'};
  String? get stageIssue{
    final data=result;
    if(data==null||stage==null)return null;
    if(data['history_mode']=='linked'&&data['previous_net_fils']==null&&data['suggested_stage']==null)return 'Quotation billing history needs review. Selecting a stage cannot resolve missing history.';
    if(data['history_mode']=='manual'&&data['history_candidates_complete']!=true)return 'Project billing history is incomplete.';
    final base=data['base_fils'],net=data['net_fils'];
    if(base is! int||net is! int)return null;
    int prior=0;
    if(data['history_mode']=='linked'){
      final saved=data['previous_net_fils'];
      if(saved is! int)return 'Quotation billing history needs review.';
      prior=saved;
    }else{
      final candidates=data['prior_candidates'];
      if(candidates is List){
        for(final candidate in candidates){
          if(candidate is Map&&selectedPrior.contains(candidate['id'])&&candidate['net_fils'] is int){
            prior+=candidate['net_fils'] as int;
          }
        }
      }
    }
    final remaining=base-prior-net;
    if(remaining<0)return 'This invoice and earlier billing exceed the contract amount.';
    if(stage=='advance'&&(prior!=0||remaining<=0))return 'Advance requires no previous billing and a remaining contract balance.';
    if(stage=='progress'&&remaining<=0)return 'Progress requires a remaining contract balance. Check Final or Full invoice.';
    if(stage=='final'&&(prior<=0||remaining!=0))return 'Final requires earlier billing and no remaining contract balance.';
    if(stage=='standalone'&&(prior!=0||remaining!=0))return 'Full invoice requires the entire contract amount with no earlier billing.';
    return null;
  }
  List<String> get draftMissing=>[
    if(widget.simple&&result?['blockers'] is List&&(result!['blockers'] as List).any((code)=>!const ['contract_history_review','prior_einvoice_confirmation','prior_credit_einvoice_review','scope_and_tax_review','due_date_review','production_identity_review'].contains(code)))'Resolve the business information listed above.',
    if(!detailsConfirmed)widget.simple?'Confirm the invoice details, billing and VAT treatment.':'Tick the business details confirmation in step 1.',
    if(stage==null)'Choose a billing stage in step 2.',
    if(stageIssue!=null)stageIssue!,
    if(dueDate==null)'Select payment terms or a custom due date in step 2.',
    if(!widget.simple&&!historyConfirmed)'Confirm the contract and earlier billing in step 2.',
    if(!widget.simple&&!scopeConfirmed)'Confirm the supply and VAT treatment in step 2.',
  ];
  bool get canBuild=>!busy&&detailsConfirmed&&historyConfirmed&&scopeConfirmed&&draftMissing.isEmpty;
  void change(VoidCallback update)=>setState((){update();draftResult=null;if(widget.simple){detailsConfirmed=false;historyConfirmed=false;scopeConfirmed=false;}});
  @override
  void initState(){super.initState();if(widget.simple)prepare();}
  @override
  void didUpdateWidget(covariant EInvoiceConversionPanel oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.invoiceId!=widget.invoiceId){
      result=null;draftResult=null;stage=null;dueDate=null;paymentTermDays=null;selectedPrior.clear();
      detailsConfirmed=false;historyConfirmed=false;scopeConfirmed=false;busy=false;
      if(widget.simple)prepare();
    }
  }
  void selectPaymentTerm(int days){
    final date=eInvoiceDueDate(result?['issue_date']?.toString(),days);
    if(busy||date==null)return;
    change((){paymentTermDays=days;dueDate=date;});
  }
  Future<void> chooseDueDate() async{
    final issue=DateTime.tryParse(result?['issue_date']?.toString()??'');
    if(issue==null)return;
    final start=DateTime(issue.year,issue.month,issue.day);
    final company=widget.companyId,id=widget.invoiceId;
    final chosen=await showDatePicker(context:context,initialDate:DateTime.tryParse(dueDate??'')??start,firstDate:start,lastDate:DateTime(start.year+10,12,31));
    if(chosen!=null&&mounted&&company==widget.companyId&&id==widget.invoiceId){
      change((){paymentTermDays=null;dueDate=_calendarDate(chosen);});
    }
  }
  Future<void> buildDraft() async{
    if(!canBuild)return;
    final company=widget.companyId,id=widget.invoiceId;
    setState((){busy=true;draftResult=null;});
    try{
      final response=await widget.draftCall(company,id,{'stage':stage,'due_date':dueDate,'prior_ids':selectedPrior.toList(),'details_confirmed':detailsConfirmed,'history_confirmed':historyConfirmed,'scope_confirmed':scopeConfirmed});
      if(!mounted||company!=widget.companyId||id!=widget.invoiceId)return;
      if(widget.simple&&!response.containsKey('local_recheck')&&response['draft_status']=='draft_prepared'&&response['send_enabled']==false&&response['archive_status']=='saved_locally'&&response['archive_id'] is String){
        // Never retry a write on an uncertain read; retain the saved draft.
        Map<String,dynamic> check;
        try{check=await widget.recheck(company,response['archive_id'] as String);}
        catch(_){check={'status':'unavailable','send_enabled':false};}
        if(mounted&&company==widget.companyId&&id==widget.invoiceId)setState(()=>draftResult={...response,'local_recheck':check});
      }else if(mounted&&company==widget.companyId&&id==widget.invoiceId){setState(()=>draftResult=response);}
    }catch(_){
      if(mounted&&company==widget.companyId&&id==widget.invoiceId)setState(()=>draftResult={'status':'unavailable'});
    }finally{if(mounted&&company==widget.companyId&&id==widget.invoiceId)setState(()=>busy=false);}
  }
  Future<void> prepare() async{
    if(busy)return;
    final company=widget.companyId,id=widget.invoiceId;
    setState((){busy=true;result=null;draftResult=null;stage=null;dueDate=null;paymentTermDays=null;detailsConfirmed=false;historyConfirmed=false;scopeConfirmed=false;selectedPrior.clear();});
    try{
      final data=await widget.call(company,id);
      if(mounted&&company==widget.companyId&&id==widget.invoiceId){
        setState((){
          result=data;
          if(stages.containsKey(data['suggested_stage'])){
            stage=data['suggested_stage'] as String;
          }
        });
      }
    }catch(_){
      if(mounted&&company==widget.companyId&&id==widget.invoiceId)setState(()=>result={'status':'unavailable'});
    }finally{if(mounted&&company==widget.companyId&&id==widget.invoiceId)setState(()=>busy=false);}
  }
  Widget partyDetails(String label,Map party){
    String value(String key)=>party[key]?.toString().trim()??'';
    String shown(String key)=>value(key).isEmpty?'Not recorded':value(key);
    final currentKeys=['current_name','current_address','current_trn'];
    final hasCurrent=currentKeys.any((key)=>value(key).isNotEmpty);
    final differs=hasCurrent&&(value('name')!=value('current_name')||value('address')!=value('current_address')||value('trn')!=value('current_trn'));
    final structured=['street','city','emirate'].map(value).where((v)=>v.isNotEmpty).join(', ');
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(label,style:const TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:4),
      Text('Issued name: ${shown('name')}'),
      Text('Issued address: ${shown('address')}'),
      Text('Issued TRN: ${shown('trn')}'),
      if(differs)...[
        const SizedBox(height:4),
        const Text('Current profile differs from issued invoice',style:TextStyle(fontWeight:FontWeight.w600,color:Color(0xFF996000))),
        Text('Current name: ${shown('current_name')}'),
        Text('Current address: ${shown('current_address')}'),
        Text('Current TRN: ${shown('current_trn')}'),
      ],
      Text('Entered TIN: ${shown('tin')}'),
      if(value('tin').isNotEmpty)Text('Electronic address: 0235:${value('tin')} (not verified)'),
      if(value('suggested_tin').isNotEmpty&&value('tin')!=value('suggested_tin'))Text('Suggested TIN from issued TRN: ${value('suggested_tin')} (not verified)'),
      Text('Current structured address: ${structured.isEmpty?'Not recorded':structured}'),
      if(value('licence_number').isNotEmpty)Text('Trade licence: ${value('licence_number')}'),
      if(value('licence_authority').isNotEmpty)Text('Licensing authority: ${value('licence_authority')}'),
    ]);
  }
  Widget guidedPreparation(Map<String,dynamic> data){
    final buyer=data['buyer_details'];
    final seller=data['seller_details'];
    final linked=data['history_mode']=='linked';
    final candidates=data['prior_candidates'];
    final draft=draftResult;
    final completed=draft?['draft_status']=='draft_prepared';
    final partyCodes=(data['blockers'] is List?data['blockers'] as List:const []).where((code)=>!const ['contract_history_review','prior_einvoice_confirmation','prior_credit_einvoice_review','scope_and_tax_review','due_date_review','production_identity_review'].contains(code)).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Divider(height:28),
      const Text('1. Confirm business details',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      if(seller is Map)partyDetails('Seller',seller),
      if(buyer is Map)...[
        const SizedBox(height:12),
        partyDetails('Customer',buyer),
      ],
      if(partyCodes.isNotEmpty)...[
        const SizedBox(height:8),
        const Text('Details requiring attention',style:TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold)),
        for(final code in partyCodes)Text('• ${_message(code)}'),
        const Text('Update missing profile details in Settings or the customer profile, then refresh. If the issued invoice itself has incorrect identity details, use the controlled correction workflow. Issued invoices remain unchanged.'),
      ],
      if(!widget.simple)CheckboxListTile(contentPadding:EdgeInsets.zero,value:detailsConfirmed,onChanged:busy?null:(v)=>change(()=>detailsConfirmed=v==true),title:const Text('I reviewed the saved business details and ordinary UAE VAT registration.'),controlAffinity:ListTileControlAffinity.leading),
      Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(key:const ValueKey('refresh-party-details'),onPressed:busy?null:prepare,icon:const Icon(Icons.refresh),label:const Text('Refresh business details'))),
      const Divider(height:24),
      const Text('2. Confirm billing and payment',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      DropdownButtonFormField<String>(key:ValueKey('billing-stage-$stage'),value:stage,isExpanded:true,decoration:const InputDecoration(labelText:'Billing stage'),items:[for(final e in stages.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v)=>change((){stage=v;historyConfirmed=false;})),
      const Text('Select the purpose of this invoice. A first partial invoice can be Advance or Progress.'),
      if(stageIssue!=null)Text(stageIssue!,style:const TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.w600)),
      const SizedBox(height:10),
      const Text('Payment terms',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:4),
      Text('Invoice date: ${data['issue_date']??'Unavailable'}'),
      const SizedBox(height:8),
      Wrap(spacing:8,runSpacing:8,children:[
        for(final term in eInvoicePaymentTerms.entries)
          ChoiceChip(key:ValueKey('payment-term-${term.key}'),label:Text(term.value),selected:paymentTermDays==term.key,onSelected:busy||eInvoiceDueDate(data['issue_date']?.toString(),term.key)==null?null:(_)=>selectPaymentTerm(term.key)),
        OutlinedButton.icon(onPressed:busy||eInvoiceDueDate(data['issue_date']?.toString(),0)==null?null:chooseDueDate,icon:const Icon(Icons.date_range_outlined),label:const Text('Custom date')),
      ]),
      const SizedBox(height:8),
      Text(dueDate==null?'Select the agreed payment terms.':'Payment due: $dueDate${paymentTermDays==null?' (custom)':''}',style:TextStyle(fontWeight:FontWeight.w700,color:dueDate==null?const Color(0xFF996000):const Color(0xFF167548))),
      const Text('Choose the terms agreed with the customer. Actual payments can still be recorded before or after this date.'),
      const SizedBox(height:8),
      if(linked)const Text('Earlier invoices are loaded from the quotation contract. Confirm their relevance; this is not proof of electronic submission.')
      else...[
        const Text('Manual contract: select every earlier invoice belonging to the same supply. Do not include a separate payment claim or another contract.'),
        if(data['history_candidates_complete']!=true)const Text('Complete the project billing history before creating a draft.',style:TextStyle(color:Color(0xFF996000)))
        else if(candidates is List&&candidates.isEmpty)const Text('No eligible earlier invoices found in this project.')
        else if(candidates is List)for(final prior in candidates)if(prior is Map&&prior['id'] is String)
          CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,value:selectedPrior.contains(prior['id']),onChanged:busy?null:(v)=>change((){if(v==true){if(selectedPrior.length<20)selectedPrior.add(prior['id'] as String);}else{selectedPrior.remove(prior['id']);}historyConfirmed=false;}),title:Text('${prior['invoice_number']} • ${_money(prior['net_fils'])}'),subtitle:Text('${prior['issue_date']}')),
      ],
      if(!widget.simple)CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,value:historyConfirmed,onChanged:busy?null:(v)=>change(()=>historyConfirmed=v==true),title:const Text('I reviewed the contract and all earlier billing.')),
      if(!widget.simple)CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,value:scopeConfirmed,onChanged:busy?null:(v)=>change(()=>scopeConfirmed=v==true),title:const Text('This is a distinct standard-rated supply invoice, not a duplicate payment claim.')),
      const Divider(height:24),
      Text(widget.simple?'Confirm invoice review':'3. Prepare electronic invoice draft',style:const TextStyle(fontWeight:FontWeight.bold)),
      if(widget.simple)CheckboxListTile(key:const ValueKey('single-review-confirmation'),contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,value:detailsConfirmed&&historyConfirmed&&scopeConfirmed,onChanged:busy?null:(v)=>setState((){detailsConfirmed=v==true;historyConfirmed=v==true;scopeConfirmed=v==true;draftResult=null;}),title:const Text('I reviewed the saved business and VAT details, agreed payment terms, contract and earlier billing. This is a distinct standard-rated supply invoice, not a duplicate payment claim.')),
      const SizedBox(height:8),
      const Text('Save a reviewed draft for later use. Nothing is sent to Wafeq.'),
      const SizedBox(height:8),
      if(draftMissing.isNotEmpty)...[
        Container(
          padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(color:const Color(0xFFFFF5DD),borderRadius:BorderRadius.circular(8)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Text('Complete before building the draft',style:TextStyle(fontWeight:FontWeight.bold,color:Color(0xFF805000))),
            const SizedBox(height:6),
            for(final reason in draftMissing)Text('• $reason'),
          ]),
        ),
        const SizedBox(height:8),
      ],
      Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:canBuild?buildDraft:null,icon:const Icon(Icons.fact_check_outlined),label:Text(widget.simple?'Confirm & prepare e-invoice':'Build local draft'))),
      if(draft!=null)...[
        const SizedBox(height:12),
        if(completed)...[
          const Text('Structured draft prepared — not approved for sending',style:TextStyle(color:Color(0xFF167548),fontWeight:FontWeight.bold)),
          if(draft['archive_status']=='saved_locally')...[
            const Text('Saved securely in local draft history.',style:TextStyle(fontWeight:FontWeight.w700)),
            
          ],
          Text('Earlier billing: ${_money(draft['draft_prior_net_fils'])} • Remaining: ${_money(draft['draft_remaining_fils'])}'),
          Text('Invoice total: ${_money(draft['total_fils'])}'),
          if(widget.simple)...[
            if(draft['local_review'] is Map&&draft['local_review']['status']=='local_review_recorded'&&draft['local_review']['send_enabled']==false)
              const Text('Invoice review saved. Live sending is not yet available.',style:TextStyle(color:Color(0xFF167548),fontWeight:FontWeight.bold))
            else if(draft['local_review'] is Map)
              const Text('We couldn’t confirm the review. Try again before sending.',style:TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold)),
            if(draft['local_recheck'] is Map&&draft['local_recheck']['status']=='local_evidence_matches'&&draft['local_recheck']['send_enabled']==false)
              const Text('Invoice checks passed. Approval for live sending is still required.',style:TextStyle(color:Color(0xFF167548),fontWeight:FontWeight.bold))
            else const Text('Draft prepared. Check the invoice again before proceeding.',style:TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold)),
          ]else const Text('The invoice details above are ready for review. Live sending remains unavailable.'),
        ]else Text(draft['status']=='unavailable'?'Unable to build draft. Retry.':_message(draft['draft_reason']??draft['reason']),style:const TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold)),
        if(draft['draft_requirements'] is List)for(final code in draft['draft_requirements'] as List)Text('• ${_message(code)}'),
      ],
    ]);
  }
  @override
  Widget build(BuildContext context){
    final data=result;
    final ready=data?['status']=='prepared_locally';
    final line=data?['line'];
    return Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(border:Border.all(color:Theme.of(context).dividerColor),borderRadius:BorderRadius.circular(10)),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Electronic invoice preparation',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:6),
      const Text('Reads the saved invoice and converts its billed amounts locally. Nothing is sent to Wafeq.'),
      const SizedBox(height:10),
      if(!widget.simple||data?['status']=='unavailable'||(data!=null&&!ready))Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:prepare,icon:const Icon(Icons.fact_check_outlined),label:Text(data==null?'Prepare invoice data':'Recheck saved invoice'))),
      if(busy)const LinearProgressIndicator(),
      if(data!=null)...[
        const SizedBox(height:10),
        if(!ready)Text(data['status']=='unavailable'?'Unable to prepare invoice. Retry.':_message(data['reason']),style:const TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold))
        else...[
          const Text('Financial conversion passed — local preview',style:TextStyle(color:Color(0xFF167548),fontWeight:FontWeight.bold)),
          const SizedBox(height:6),
          Text('Invoice: ${data['invoice_number']}'),
          if(!widget.simple&&line is Map)...[
            Text(line['description']?.toString()??''),
            Text('Quantity: ${line['quantity']} • Service unit: ${line['unit_code']} • VAT: ${line['tax_percent']}%'),
          ],
          Text('Taxable: ${_money(data['net_fils'])}'),
          Text('VAT: ${_money(data['vat_fils'])}'),
          Text('Electronic invoice total: ${_money(data['total_fils'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
          if(data['suggested_stage']!=null)Text('Suggested billing stage: ${data['suggested_stage']} (review required)'),
          if(data['previous_net_fils']!=null)Text('Prior taxable billing: ${_money(data['previous_net_fils'])} • Remaining: ${_money(data['remaining_fils'])}'),
          if(data['reversed_history_count'] is int&&(data['reversed_history_count'] as int)>0)
            Text('Fully credited earlier invoices excluded from active billing: ${data['reversed_history_count']}. Electronic credit history still needs review.'),
          if(data['references'] is List)for(final ref in data['references'] as List)if(ref is Map)Text('Prior invoice: ${ref['invoice_number']} • ${ref['issue_date']}'),
          if(data['buyer_tin_suggested']==true)const Text('Buyer TIN can be suggested from the saved TRN; identity not verified.'),
          const SizedBox(height:10),
          if(data['guide_version']==1)guidedPreparation(data)
          else...[
            const Text('Before sending',style:TextStyle(fontWeight:FontWeight.bold)),
            if(data['blockers'] is List)for(final code in data['blockers'] as List)Text('• ${_message(code)}'),
          ],
        ],
        const SizedBox(height:8),
        const Text('Sending disabled — this is not ASP validation or a submission approval.',style:TextStyle(fontWeight:FontWeight.w700,color:Color(0xFF996000))),
      ],
    ]));
  }
}
