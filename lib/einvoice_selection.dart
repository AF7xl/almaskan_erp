import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';
import 'einvoice_readiness.dart';
import 'einvoice_conversion_panel.dart';
import 'record_actions.dart';

List<List<T>> einvoiceChunks<T>(List<T> items,{int size=100}){
  if(size<=0)throw ArgumentError.value(size);
  return [for(var i=0;i<items.length;i+=size)items.sublist(i,i+size<items.length?i+size:items.length)];
}

const eInvoiceFields='id,company_id,invoice_number,status,kind,billing_mode,issued_at,supply_date,company_snapshot,customer_snapshot,net_fils,vat_fils,total_fils,lines';

/// Local preparation only. No provider calls or financial mutations.
/// A normal invoice may be in scope, but cannot be selected for this first
/// restricted tax-invoice workflow until billing classification is verified.
String? eInvoiceSelectionBlock(EInvoiceReadiness row){
  if(row.invoice['status']!='issued')return 'Not issued';
  if(row.invoice['_einvoice_removed']==true)return 'Removed from register';
  if(row.invoice['_einvoice_credited']==true)return 'Cancelled / credited';
  if(!row.taxInvoice)return 'Invoice scope review';
  if(row.gaps.isNotEmpty)return 'Missing / invalid data';
  if(EInvoiceReadiness.field(row.invoice,'id').isEmpty)return 'Missing document ID';
  return null;
}

/// The same company-scoped read path is used by the outgoing register and
/// individual invoice review. Include cancelled/removed rows for visibility,
/// but mark them ineligible. Never rely on invoice number for identity.
Future<List<Map<String,dynamic>>> loadEInvoiceCandidates(int companyId,{List<String>? ids}) async{
  if(ids!=null&&ids.isEmpty)return [];
  final client=Supabase.instance.client;
  final rows=<Map<String,dynamic>>[];
  // Batch exact IDs and page the general register rather than silently
  // truncating it to the latest 100 invoices.
  final List<List<String>?> chunks=ids==null?[null]:einvoiceChunks(ids.toSet().toList());
  for(final chunk in chunks){
    for(var offset=0;;offset+=100){
      var query=client.from('erp_invoices').select(eInvoiceFields).eq('company_id',companyId).eq('status','issued');
      if(chunk!=null)query=query.inFilter('id',chunk);
      final page=await query.order('issued_at',ascending:false).order('id').range(offset,offset+99);
      rows.addAll(page);
      if(page.length<100)break;
    }
  }
  if(rows.isEmpty)return [];
  rows.sort((a,b){
    final date=b['issued_at'].toString().compareTo(a['issued_at'].toString());
    return date!=0?date:a['id'].toString().compareTo(b['id'].toString());
  });
  final credited=<String>{};
  for(final keys in einvoiceChunks(rows.map((r)=>r['id'].toString()).toList())){
    for(var offset=0;;offset+=100){
      final page=await client.from('erp_invoice_credits').select('id,invoice_id').eq('company_id',companyId).inFilter('invoice_id',keys).order('id').range(offset,offset+99);
      credited.addAll(page.map((r)=>r['invoice_id'].toString()));
      if(page.length<100)break;
    }
  }
  final removed=await loadRemovedRecords(companyId,'erp_invoices');
  return [for(final r in rows){...r,'_einvoice_credited':credited.contains(r['id'].toString()),'_einvoice_removed':removed.contains(r['id'].toString())}];
}

String _amount(Object? value){
  final amount=EInvoiceReadiness.fils(value);
  return amount==null?'Unavailable':'AED ${docMoney(amount)}';
}

/// A shared, read-only review for a selection and the invoice register.
/// Never mark a local check as provider validation or authorization to send.
Future<void> showEInvoicePreparation(BuildContext context,List<EInvoiceReadiness> rows) async{
  if(rows.isEmpty||!context.mounted)return;
  await showDialog<void>(context:context,builder:(context)=>AlertDialog(
    title:Text(rows.length==1?'Review e-invoice':'Review ${rows.length} selected invoices'),
    content:SizedBox(width:600,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFFFF5DD),borderRadius:BorderRadius.circular(8)),
        child:const Text('Local invoice preparation only. This review does not send data to the ASP. Transmission requires separate live authorization and confirmation.',style:TextStyle(color:Color(0xFF805000),fontWeight:FontWeight.w700))),
      const SizedBox(height:16),
      for(final row in rows)...[
        Text(row.number,style:Theme.of(context).textTheme.titleMedium),
        Text(row.buyerName),
        const SizedBox(height:8),
        Wrap(spacing:16,runSpacing:8,children:[
          Text('Taxable: ${_amount(row.invoice['net_fils'])}'),
          Text('VAT: ${_amount(row.invoice['vat_fils'])}'),
          Text('Total: ${_amount(row.invoice['total_fils'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
        ]),
        const SizedBox(height:8),
        Text(eInvoiceSelectionBlock(row)??'Basic checks passed — scope review required',style:TextStyle(fontWeight:FontWeight.bold,color:eInvoiceSelectionBlock(row)==null?const Color(0xFF3455A4):const Color(0xFF996000))),
        for(final gap in row.gaps)Text('• $gap'),
        const SizedBox(height:8),
        if(!row.taxInvoice)...[
          const Text('Before sending',style:TextStyle(fontWeight:FontWeight.bold)),
          for(final review in row.reviews)Text('• $review'),
        ],
        if(eInvoiceSelectionBlock(row)==null&&row.invoice['company_id'] is int&&EInvoiceReadiness.field(row.invoice,'id').isNotEmpty)...[
          const SizedBox(height:12),
          EInvoiceConversionPanel(key:ValueKey(EInvoiceReadiness.field(row.invoice,'id')),companyId:row.invoice['company_id'] as int,invoiceId:EInvoiceReadiness.field(row.invoice,'id'),simple:true,draftCall:loadReviewedEInvoiceDraft),
        ],
        const Divider(height:28),
      ],
      const Text('Next: verify electronic addresses, VAT treatment and the production taxpayer before enabling submission. No approval or invoice status has been changed.'),
    ]))),
    actions:[FilledButton(onPressed:()=>Navigator.pop(context),child:const Text('Done'))],
  ));
}

/// Direct entry from the saved invoice card. Refresh the selected document
/// and cancellation/removal evidence instead of trusting stale UI data.
Future<void> openEInvoicePreparation(BuildContext context,{required int companyId,required String invoiceId}) async{
  try{
    final rows=await loadEInvoiceCandidates(companyId,ids:[invoiceId]);
    if(!context.mounted)return;
    final matches=rows.where((r)=>r['company_id']==companyId&&r['id']==invoiceId&&r['status']=='issued').toList();
    if(matches.length!=1){actionFeedback(context,'Invoice unavailable. Refresh your register.');return;}
    await showEInvoicePreparation(context,[EInvoiceReadiness(matches.single)]);
  }catch(_){if(context.mounted)actionFeedback(context,'Could not verify invoice data. Refresh and try again.');}
}
