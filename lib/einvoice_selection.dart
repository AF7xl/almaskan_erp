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

/// Shared by the invoice card and the outgoing register. This is draft-only.
Future<void> showEInvoicePreparation(BuildContext context,List<EInvoiceReadiness> rows,
    {EInvoicePreviewCall preview=loadEInvoicePreview}) async {
  if(rows.isEmpty||!context.mounted)return;
  await showDialog<void>(context:context,builder:(context)=>AlertDialog(
    insetPadding:const EdgeInsets.symmetric(horizontal:16,vertical:24),
    title:Text(rows.length==1?'Prepare e-invoice':'Prepare ${rows.length} e-invoices'),
    content:SizedBox(width:520,child:SingleChildScrollView(child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('You can save a draft here. Nothing will be sent.'),
        for(final row in rows)...[
          const Divider(height:24),
          _invoiceReview(context,row,preview),
        ],
      ],
    ))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  ));
}

Widget _invoiceReview(BuildContext context,EInvoiceReadiness row,EInvoicePreviewCall preview){
  final sellerNumber=EInvoiceReadiness.field(row.seller,'trn');
  final buyerNumber=EInvoiceReadiness.field(row.buyer,'trn');
  final sameNumber=sellerNumber.isNotEmpty&&sellerNumber==buyerNumber;
  final block=eInvoiceSelectionBlock(row);
  final company=row.invoice['company_id'];
  final id=EInvoiceReadiness.field(row.invoice,'id');
  final eligible=block==null&&company is int&&company>0;
  final summary=Theme.of(context).textTheme.titleMedium;
  return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(alignment:WrapAlignment.spaceBetween,spacing:12,runSpacing:4,children:[
      Text(row.number,style:summary),
      Text('Total: ${_amount(row.invoice['total_fils'])}',style:summary?.copyWith(fontWeight:FontWeight.bold)),
    ]),
    Text(row.buyerName),
    Wrap(spacing:14,runSpacing:4,children:[
      Text('Before VAT  ${_amount(row.invoice['net_fils'])}'),
      Text('VAT  ${_amount(row.invoice['vat_fils'])}'),
    ]),
    const SizedBox(height:12),
    if(sameNumber&&row.taxInvoice)
      const EInvoiceReviewNotice(
        title:'The seller and customer have the same TRN',
        message:'Compare both tax registration numbers with the original documents. If the numbers are correct, ask your accountant to review this invoice.',
      ),
    if(!eligible)...[
      if(row.gaps.isEmpty||block!='Missing / invalid data')
        Text(switch(block){
          'Invoice scope review'=>'Only eligible tax invoices can be prepared here.',
          'Cancelled / credited'=>'This invoice has already been cancelled or credited.',
          'Removed from register'=>'This invoice was removed.',
          'Not issued'=>'Issue the invoice first.',
          _=>'Reopen this invoice from the company register.',
        }),
      for(final gap in row.gaps)Text('• $gap'),
    ],
    ExpansionTile(
      tilePadding:EdgeInsets.zero,
      title:const Text('View business details'),
      expandedCrossAxisAlignment:CrossAxisAlignment.stretch,
      childrenPadding:const EdgeInsets.only(bottom:12),
      children:[
        for(final party in [
          ('Seller',row.seller,'legal_name',sellerNumber),
          ('Customer',row.buyer,'name',buyerNumber),
        ])...[
          Text('${party.$1} · ${EInvoiceReadiness.field(party.$2,party.$3)}',style:const TextStyle(fontWeight:FontWeight.bold)),
          Text(party.$4.isEmpty?'TRN missing':'TRN  ${party.$4}'),
          Text(EInvoiceReadiness.field(party.$2,'address')),
          const SizedBox(height:6),
        ],
        const Text('These details come from the issued invoice. Editing a profile leaves the original invoice unchanged.'),
      ],
    ),
    if(eligible&&!sameNumber)
      EInvoiceConversionPanel(key:ValueKey((company,id)),companyId:company,invoiceId:id,
        simple:true,call:preview,draftCall:loadReviewedEInvoiceDraft,
        expectedInvoice:row.invoice),
  ]);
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
