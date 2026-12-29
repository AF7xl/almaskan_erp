import 'einvoice_provider.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';
import 'einvoice_draft_register.dart' show LocalDraftRecheck, recheckLocalDraft;

/// Safe, user-facing diagnostics. Never display the response body, access
/// tokens, provider secrets or raw backend exceptions.
String eInvoicePreparationFailure(int status)=>switch(status){
  400=>'Reopen the saved invoice and check the details.',
  401=>'Your session expired. Sign in again.',
  403=>'Ask your administrator for access to this company.',
  404=>'Invoice preparation is unavailable. Contact InfitBooks support.',
  429=>'Please wait a moment and try again.',
  >=500=>'We could not prepare this invoice. Try again shortly.',
  _=>'Unable to prepare invoice. Retry.',
};

typedef EInvoicePreviewCall=Future<Map<String,dynamic>> Function(int companyId,String invoiceId);
Future<Map<String,dynamic>> loadEInvoicePreview(int companyId,String invoiceId) async{
  final result=await invoiceProvider.request(InvoiceMode.sandbox,companyId,'preview_erp_invoice',{'invoice_id':invoiceId});
  if(result.status!=200||result.data is! Map)throw StateError('Local preparation failed');
  return Map<String,dynamic>.from(result.data as Map);
}
typedef EInvoiceDraftCall=Future<Map<String,dynamic>> Function(int companyId,String invoiceId,Map<String,dynamic> options);
Future<Map<String,dynamic>> loadEInvoiceDraft(int companyId,String invoiceId,Map<String,dynamic> options) async{
  final result=await invoiceProvider.request(InvoiceMode.sandbox,companyId,'prepare_erp_draft',{'invoice_id':invoiceId,'options':options});
  if(result.status!=200||result.data is! Map)throw StateError('Local draft preparation failed');
  return Map<String,dynamic>.from(result.data as Map);
}
Future<Map<String,dynamic>> loadReviewedEInvoiceDraft(int companyId,String invoiceId,Map<String,dynamic> options) async{
  final result=await invoiceProvider.request(InvoiceMode.sandbox,companyId,'prepare_reviewed_erp_draft',{'invoice_id':invoiceId,'options':options});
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
  'complete_party_details':'Check your company settings and the customer profile, then check the invoice again.',
  'unsupported_document':'Only issued, non-cancelled percentage tax invoices are supported in this step.',
  'missing_document_fields':'Invoice description is missing.',
  'totals_mismatch':'Check the amount before VAT, the VAT and the invoice total.',
  'invalid_percentage':'Invoice percentage is invalid.',
  'percentage_mismatch':'Percentage does not match the billed amount.',
  'invalid_lines':'Saved line information is invalid.',
  'line_reconciliation_failed':'The item amounts do not add up to the invoice total.',
  'invoice_unavailable':'Saved invoice is unavailable. Refresh the register.',
  'invalid_document_id':'Reopen the invoice from the invoice list.',
  'invalid_history':'Invoice history could not be verified.',
  'access_denied':'Company access denied.',
  'document_date_or_number':'Review invoice number and dates.',
  'seller_identity_details':'Check your company name, address and VAT number on the invoice.',
  'seller_structured_address':'Add the street, city and emirate in company settings.',
  'seller_tin_review':'Check the tax number in company settings against your VAT certificate.',
  'buyer_identity_details':'Check the customer’s name, address and VAT number on the invoice.',
  'buyer_snapshot_review':'Check that the customer is a company and its profile matches the issued invoice.',
  'buyer_tin_review':'Check the customer’s tax number against their VAT certificate.',
  'buyer_structured_address':'Check the street, city and emirate in the customer profile.',
  'buyer_licence_review':'Check the licence number and issuing authority in the customer profile.',
  'contract_history_review':'Confirm the contract and earlier invoices. Manual invoices have no reliable automatic contract link.',
  'prior_einvoice_confirmation':'Confirm that prior referenced invoices were electronically issued.',
  'prior_credit_einvoice_review':'Confirm whether earlier reversed invoices and credit notes require electronic reporting before sending.',
  'scope_and_tax_review':'Confirm this is an in-scope standard-rated supply, not a duplicate payment claim.',
  'due_date_review':'Confirm the payment due date.',
  'production_identity_review':'Check the seller and customer details before sending.',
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
  const EInvoiceConversionPanel({super.key,required this.companyId,required this.invoiceId,this.call=loadEInvoicePreview,this.draftCall=loadEInvoiceDraft,this.recheck=recheckLocalDraft,this.simple=false,this.expectedInvoice});
  final int companyId;
  final String invoiceId;
  final EInvoicePreviewCall call;
  final EInvoiceDraftCall draftCall;
  final LocalDraftRecheck recheck;
  final bool simple;
  final Map<String,dynamic>? expectedInvoice;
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
  List<dynamic> partyIssues(Map data){
    const reviewSteps={'contract_history_review','prior_einvoice_confirmation','prior_credit_einvoice_review',
      'scope_and_tax_review','due_date_review','production_identity_review'};
    final codes=data['blockers'];
    return codes is List?codes.where((code)=>!reviewSteps.contains(code)).toList():[];
  }

  List<String> get draftMissing=>[
    if(widget.simple&&result!=null&&partyIssues(result!).isNotEmpty)'Check business details.',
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
    }on FunctionException catch(error){
      if(mounted&&company==widget.companyId&&id==widget.invoiceId)setState(()=>result={'status':'unavailable','http_status':error.status});
    }catch(_){
      if(mounted&&company==widget.companyId&&id==widget.invoiceId)setState(()=>result={'status':'unavailable'});
    }finally{if(mounted&&company==widget.companyId&&id==widget.invoiceId)setState(()=>busy=false);}
  }
  bool matchesInvoice(Map data){
    final expected=widget.expectedInvoice;
    if(expected==null)return true;
    for(final field in ['invoice_number','net_fils','vat_fils','total_fils']){
      if(data[field]!=expected[field])return false;
    }
    for(final pair in [('seller_details','company_snapshot','legal_name'),('buyer_details','customer_snapshot','name')]){
      final party=data[pair.$1],saved=expected[pair.$2];
      if(party is! Map||saved is! Map||party['name']!=saved[pair.$3]||
          (party['trn']??'')!=(saved['trn']??'')){
        return false;
      }
    }
    return data['buyer_details']['address']==expected['customer_snapshot']['address'];
  }

  Widget customerReview(Map<String,dynamic>? data){
    if(data==null)return const LinearProgressIndicator();
    final reload=OutlinedButton.icon(onPressed:busy?null:prepare,
      icon:const Icon(Icons.refresh),label:const Text('Check again'));
    Widget stop(String title,String message)=>Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        EInvoiceReviewNotice(title:title,message:message),
        const SizedBox(height:10),reload,
      ],
    );
    if(data['status']!='prepared_locally'){
      return stop('We couldn’t check this invoice',data['status']=='unavailable'
          ?eInvoicePreparationFailure(data['http_status'] is int?data['http_status'] as int:0)
          :_message(data['reason']));
    }
    if(data['guide_version']!=1||data['send_enabled']!=false||data['blockers'] is! List||
        !const ['linked','manual'].contains(data['history_mode'])){
      return stop('Invoice check incomplete','Try again before saving a draft.');
    }
    if(!matchesInvoice(data)){
      return stop('Invoice details changed','Close this window and reopen the invoice to review the latest copy.');
    }
    final codes=partyIssues(data);
    if(codes.isNotEmpty){
      final messages={for(final code in codes)_message(code)};
      return stop('Check these details first',messages.join('\n'));
    }
    if(data['history_mode']=='manual'&&data['history_candidates_complete']!=true||
        data['history_mode']=='linked'&&data['previous_net_fils'] is! int){
      return stop('Check earlier invoices','We couldn’t confirm how much was billed on this contract. Check the project’s invoices and try again.');
    }
    final draft=draftResult;
    final archived=draft?['draft_status']=='draft_prepared'&&draft?['archive_status']=='saved_locally'&&
        draft?['send_enabled']==false&&draft?['archive_id'] is String;
    final check=draft?['local_recheck'],review=draft?['local_review'];
    final verified=archived&&check is Map&&check['status']=='local_evidence_matches'&&check['send_enabled']==false&&
        review is Map&&review['status']=='local_review_recorded'&&review['send_enabled']==false;
    final refs=data['references'];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const SizedBox(height:12),
      ...billingFields(data),
      if(data['previous_net_fils'] is int&&(data['previous_net_fils'] as int)>0)
        Text('Previously billed  ${_money(data['previous_net_fils'])}'),
      if(data['remaining_fils'] is int)Text('Remaining before VAT  ${_money(data['remaining_fils'])}'),
      if(refs is List&&refs.isNotEmpty)...[
        const Text('Check that these earlier invoices were sent electronically.'),
        for(final ref in refs.whereType<Map>())Text('${ref['invoice_number']} · ${ref['issue_date']}'),
      ],
      if(data['reversed_history_count'] is int&&(data['reversed_history_count'] as int)>0)
        const Text('Fully credited invoices are excluded. Check the related credit notes before sending.'),
      const Divider(height:20),
      CheckboxListTile(key:const ValueKey('single-review-confirmation'),
        contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,
        value:detailsConfirmed&&historyConfirmed&&scopeConfirmed,
        onChanged:busy?null:(v)=>setState((){
          detailsConfirmed=historyConfirmed=scopeConfirmed=v==true;
          draftResult=null;
        }),
        title:const Text('I checked the business details, payment terms, contract and previous invoices. Standard VAT applies and this charge is new.')),
      if(busy)const LinearProgressIndicator(),
      if(archived)
        EInvoiceReviewNotice(
          success:verified,
          title:verified?'Draft saved':'Draft saved · review incomplete',
          message:verified?'Open Live → Draft Register to review it before sending.'
              :'Open the Draft Register and check the saved invoice before continuing.',
        )
      else...[
        if(draft!=null)...[
          EInvoiceReviewNotice(title:'We couldn’t confirm the draft',
            message:draft['status']=='unavailable'||draft['draft_reason']=='draft_save_unconfirmed'
              ?'Check the Draft Register before trying again.'
              :_message(draft['draft_reason']??draft['reason'])),
          const SizedBox(height:8),
        ],
        if(draft!=null)reload
        else FilledButton.icon(onPressed:canBuild?buildDraft:null,
          icon:const Icon(Icons.save_outlined),label:const Text('Save draft')),
      ],
    ]);
  }

  List<Widget> billingFields(Map<String,dynamic> data){
    final linked=data['history_mode']=='linked';
    final candidates=data['prior_candidates'];
    return [
      DropdownButtonFormField<String>(key:ValueKey('billing-stage-$stage'),value:stage,isExpanded:true,decoration:const InputDecoration(labelText:'Billing stage'),items:[for(final e in stages.entries)DropdownMenuItem(value:e.key,child:Text(e.value))],onChanged:busy?null:(v)=>change((){stage=v;historyConfirmed=false;})),
      if(!widget.simple)const Text('Select the purpose of this invoice. A first partial invoice can be Advance or Progress.'),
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
      if(!widget.simple||dueDate!=null)Text(dueDate==null?'Select the agreed payment terms.':'Payment due: $dueDate${paymentTermDays==null?' (custom)':''}',style:TextStyle(fontWeight:FontWeight.w700,color:dueDate==null?const Color(0xFF996000):const Color(0xFF167548))),
      if(!widget.simple)const Text('Choose the terms agreed with the customer. Actual payments can still be recorded before or after this date.'),
      const SizedBox(height:8),
      if(linked)...[
        if(!widget.simple)const Text('Earlier invoices are loaded from the quotation contract. Confirm their relevance; this is not proof of electronic submission.'),
      ]else...[
        const Text('Select earlier invoices for this contract only. Leave other payment requests unselected.'),
        if(data['history_candidates_complete']!=true)const Text('Complete the project billing history before creating a draft.',style:TextStyle(color:Color(0xFF996000)))
        else if(candidates is List&&candidates.isEmpty)const Text('No eligible earlier invoices found in this project.')
        else if(candidates is List)for(final prior in candidates)if(prior is Map&&prior['id'] is String)
          CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,value:selectedPrior.contains(prior['id']),onChanged:busy?null:(v)=>change((){if(v==true){if(selectedPrior.length<20)selectedPrior.add(prior['id'] as String);}else{selectedPrior.remove(prior['id']);}historyConfirmed=false;}),title:Text('${prior['invoice_number']} • ${_money(prior['net_fils'])}'),subtitle:Text('${prior['issue_date']}')),
      ],
    ];
  }

  Widget guidedPreparation(Map<String,dynamic> data){
    final buyer=data['buyer_details'];
    final seller=data['seller_details'];
    final draft=draftResult;
    final completed=draft?['draft_status']=='draft_prepared';
    final partyCodes=partyIssues(data);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Divider(height:28),
      const Text('1. Check the seller and customer',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      if(seller is Map)...[
        Text('Seller: ${seller['name']??''}'),
        Text('Seller TRN: ${seller['trn']??''}'),
      ],
      if(buyer is Map)...[
        const SizedBox(height:8),
        Text('Customer: ${buyer['name']??''}',style:const TextStyle(fontWeight:FontWeight.bold)),
        Text('Saved address: ${buyer['address']??''}'),
        Text('TRN: ${buyer['trn']??''}'),
        if(buyer['suggested_tin']!=null)Text('Suggested TIN: ${buyer['suggested_tin']} (not verified)'),
        if((buyer['street']?.toString()??'').isNotEmpty)Text('Customer address: ${buyer['street']}, ${buyer['city']}, ${buyer['emirate']}'),
      ],
      if(partyCodes.isNotEmpty)...[
        const SizedBox(height:8),
        const Text('Check these details first',style:TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold)),
        for(final code in partyCodes)Text('• ${_message(code)}'),
        const Text('Complete the missing details in Settings or the customer profile. Issued invoices remain unchanged.'),
      ],
      CheckboxListTile(contentPadding:EdgeInsets.zero,value:detailsConfirmed,onChanged:busy?null:(v)=>change(()=>detailsConfirmed=v==true),title:const Text('I reviewed the saved business details and ordinary UAE VAT registration.'),controlAffinity:ListTileControlAffinity.leading),
      const Divider(height:24),
      const Text('2. Confirm billing and payment',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      ...billingFields(data),
      CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,value:historyConfirmed,onChanged:busy?null:(v)=>change(()=>historyConfirmed=v==true),title:const Text('I reviewed the contract and all earlier billing.')),
      CheckboxListTile(contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,value:scopeConfirmed,onChanged:busy?null:(v)=>change(()=>scopeConfirmed=v==true),title:const Text('This is a distinct standard-rated supply invoice, not a duplicate payment claim.')),
      const Divider(height:24),
      const Text('3. Prepare electronic invoice draft',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      const Text('Save a reviewed draft for later use. Nothing is sent.'),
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
      Align(alignment:Alignment.centerLeft,child:FilledButton.icon(onPressed:canBuild?buildDraft:null,icon:const Icon(Icons.fact_check_outlined),label:const Text('Build local draft'))),
      if(draft!=null)...[
        const SizedBox(height:12),
        if(completed)...[
          const Text('Structured draft prepared — not approved for sending',style:TextStyle(color:Color(0xFF167548),fontWeight:FontWeight.bold)),
          if(draft['archive_status']=='saved_locally')...[
            const Text('Saved securely in local draft history.',style:TextStyle(fontWeight:FontWeight.w700)),
            
          ],
          Text('Earlier billing: ${_money(draft['draft_prior_net_fils'])} • Remaining: ${_money(draft['draft_remaining_fils'])}'),
          Text('Invoice total: ${_money(draft['total_fils'])}'),
          const Text('The invoice details above are ready for review. Live submission requires separate authorization.'),
        ]else Text(draft['status']=='unavailable'?'Unable to build draft. Retry.':_message(draft['draft_reason']??draft['reason']),style:const TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold)),
        if(draft['draft_requirements'] is List)for(final code in draft['draft_requirements'] as List)Text('• ${_message(code)}'),
      ],
    ]);
  }
  @override
  Widget build(BuildContext context){
    final data=result;
    if(widget.simple)return customerReview(data);
    final ready=data?['status']=='prepared_locally';
    final line=data?['line'];
    return Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(border:Border.all(color:Theme.of(context).dividerColor),borderRadius:BorderRadius.circular(10)),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Electronic invoice preparation',style:TextStyle(fontWeight:FontWeight.bold)),
      const SizedBox(height:6),
      const Text('Reads the saved invoice and converts its billed amounts locally. Nothing is sent.'),
      const SizedBox(height:10),
      Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:prepare,icon:const Icon(Icons.fact_check_outlined),label:Text(data==null?'Prepare invoice data':'Recheck saved invoice'))),
      if(busy)const LinearProgressIndicator(),
      if(data!=null)...[
        const SizedBox(height:10),
        if(!ready)Text(data['status']=='unavailable'?eInvoicePreparationFailure(data['http_status'] is int?data['http_status'] as int:0):_message(data['reason']),style:const TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold))
        else...[
          const Text('Financial conversion passed — local preview',style:TextStyle(color:Color(0xFF167548),fontWeight:FontWeight.bold)),
          const SizedBox(height:6),
          Text('Invoice: ${data['invoice_number']}'),
          if(line is Map)...[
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

class EInvoiceReviewNotice extends StatelessWidget {
  const EInvoiceReviewNotice({super.key,required this.title,required this.message,this.success=false});
  final String title,message;
  final bool success;

  @override
  Widget build(BuildContext context){
    final color=success?const Color(0xFF126245):const Color(0xFF804D00);
    return Container(
      padding:const EdgeInsets.all(14),
      decoration:BoxDecoration(color:success?const Color(0xFFEAF7EF):const Color(0xFFFFF6E6),
        borderRadius:BorderRadius.circular(12)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Icon(success?Icons.check_circle_outline:Icons.info_outline,color:color,size:20),
          const SizedBox(width:8),
          Expanded(child:Text(title,style:TextStyle(fontWeight:FontWeight.bold,color:color))),
        ]),
        const SizedBox(height:6),
        Text(message,style:TextStyle(color:color)),
      ]),
    );
  }
}
