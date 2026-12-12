import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';

typedef EInvoicePreviewCall=Future<Map<String,dynamic>> Function(int companyId,String invoiceId);
Future<Map<String,dynamic>> loadEInvoicePreview(int companyId,String invoiceId) async{
  final result=await Supabase.instance.client.functions.invoke('wafeq-sandbox-connect',body:{'company_id':companyId,'action':'preview_erp_invoice','invoice_id':invoiceId});
  if(result.status!=200||result.data is! Map)throw StateError('Local preparation failed');
  return Map<String,dynamic>.from(result.data as Map);
}
const _messages={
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
  'seller_identity_details':'Review saved seller name, address and VAT registration.',
  'seller_structured_address':'Complete the company structured address.',
  'seller_tin_review':'Company TIN differs from ordinary VAT registration; review.',
  'buyer_identity_details':'Review saved customer name, address and VAT registration.',
  'buyer_snapshot_review':'Current customer details differ from the issued invoice, or the buyer is not a company.',
  'buyer_tin_review':'Customer TIN needs separate identity review.',
  'buyer_structured_address':'Complete or confirm the structured customer address.',
  'buyer_licence_review':'Review customer licence details.',
  'contract_history_review':'Confirm the contract and earlier invoices. Manual invoices have no reliable automatic contract link.',
  'prior_einvoice_confirmation':'Confirm that prior referenced invoices were electronically issued.',
  'scope_and_tax_review':'Confirm this is an in-scope standard-rated supply, not a duplicate payment claim.',
  'due_date_review':'Confirm the payment due date.',
  'production_identity_review':'Verify the production taxpayer and buyer electronic identity.',
};
String _message(Object? code)=>_messages[code]??'Review required.';
String _money(Object? value)=>value is num?'AED ${docMoney(value)}':'Not verified';

class EInvoiceConversionPanel extends StatefulWidget{
  const EInvoiceConversionPanel({super.key,required this.companyId,required this.invoiceId,this.call=loadEInvoicePreview});
  final int companyId;
  final String invoiceId;
  final EInvoicePreviewCall call;
  @override
  State<EInvoiceConversionPanel> createState()=>_EInvoiceConversionPanelState();
}
class _EInvoiceConversionPanelState extends State<EInvoiceConversionPanel>{
  bool busy=false;
  Map<String,dynamic>? result;
  Future<void> prepare() async{
    if(busy)return;
    setState((){busy=true;result=null;});
    try{
      final data=await widget.call(widget.companyId,widget.invoiceId);
      if(mounted)setState(()=>result=data);
    }catch(_){
      if(mounted)setState(()=>result={'status':'unavailable'});
    }finally{if(mounted)setState(()=>busy=false);}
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
      Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:prepare,icon:const Icon(Icons.fact_check_outlined),label:Text(data==null?'Prepare invoice data':'Recheck saved invoice'))),
      if(busy)const LinearProgressIndicator(),
      if(data!=null)...[
        const SizedBox(height:10),
        if(!ready)Text(data['status']=='unavailable'?'Unable to prepare invoice. Retry.':_message(data['reason']),style:const TextStyle(color:Color(0xFF996000),fontWeight:FontWeight.bold))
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
          if(data['references'] is List)for(final ref in data['references'] as List)if(ref is Map)Text('Prior invoice: ${ref['invoice_number']} • ${ref['issue_date']}'),
          if(data['buyer_tin_suggested']==true)const Text('Buyer TIN can be suggested from the saved TRN; identity not verified.'),
          const SizedBox(height:10),
          const Text('Before sending',style:TextStyle(fontWeight:FontWeight.bold)),
          if(data['blockers'] is List)for(final code in data['blockers'] as List)Text('• ${_message(code)}'),
        ],
        const SizedBox(height:8),
        const Text('Sending disabled — this is not ASP validation or a submission approval.',style:TextStyle(fontWeight:FontWeight.w700,color:Color(0xFF996000))),
      ],
    ]));
  }
}
