import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';

typedef ProductionCall=Future<Map<String,dynamic>> Function(int company,String action,Map<String,dynamic> fields);
Future<Map<String,dynamic>> callProduction(int company,String action,Map<String,dynamic> fields) async{
  final r=await Supabase.instance.client.functions.invoke('wafeq-live-connect',body:{...fields,'company_id':company,'action':action});
  if(r.status!=200||r.data is! Map){throw StateError('Production service unavailable');}
  return Map<String,dynamic>.from(r.data as Map);
}
final _uuid=RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$');
final _sha=RegExp(r'^[a-f0-9]{64}$');
bool validConfirmation(Map r,int company,String invoice,int total){
  final net=r['net_fils'],vat=r['vat_fils'];
  return r['status']=='confirmation_required'&&r['environment']=='live'&&r['company_id']==company&&r['send_enabled']==true&&r['invoice_number']==invoice&&r['total_fils']==total&&net is int&&vat is int&&net>0&&vat>=0&&net+vat==total&&_uuid.hasMatch(r['validation_id']?.toString()??'')&&_sha.hasMatch(r['payload_sha256']?.toString()??'');
}
String productionMessage(Object? reason)=>switch(reason){
  'production_release_locked'=>'Production sending is not enabled. Your invoice remains local.',
  'current_review_required'||'release_or_review_required'=>'Complete the independent production review and company authorization first.',
  'provider_validation_failed'=>'The provider could not validate this invoice. Review the invoice details.',
  'draft_changed'||'validation_changed'=>'The invoice or its approval changed. Return to invoice review.',
  _=>'Production readiness could not be confirmed. No new submission is authorized.',
};
class EInvoiceProductionPanel extends StatefulWidget{
  const EInvoiceProductionPanel({super.key,required this.companyId,required this.draftId,required this.invoiceNumber,required this.totalFils,this.call=callProduction});
  final int companyId,totalFils;
  final String draftId,invoiceNumber;
  final ProductionCall call;
  @override
  State<EInvoiceProductionPanel> createState()=>_EInvoiceProductionPanelState();
}
class _EInvoiceProductionPanelState extends State<EInvoiceProductionPanel>{
  bool busy=false,attempted=false;
  Map<String,dynamic>? validated;
  String? message;
  int generation=0;
  @override
  void didUpdateWidget(covariant EInvoiceProductionPanel oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.draftId!=widget.draftId||oldWidget.totalFils!=widget.totalFils||oldWidget.invoiceNumber!=widget.invoiceNumber){
      generation++;busy=false;attempted=false;validated=null;message=null;
    }
  }
  Future<void> prepare() async{
    if(busy||attempted)return;
    final g=generation;
    setState((){busy=true;validated=null;message=null;});
    try{
      final r=await widget.call(widget.companyId,'prepare_submission',{'draft_id':widget.draftId});
      if(!mounted||generation!=g)return;
      setState((){
        if(validConfirmation(r,widget.companyId,widget.invoiceNumber,widget.totalFils)){validated=r;message='Provider validation passed. Review the amounts and confirm submission.';}
        else{message=productionMessage(r['reason']);}
      });
    }catch(_){if(mounted&&generation==g)setState(()=>message='Production readiness unavailable. No invoice was authorized.');}
    finally{if(mounted&&generation==g)setState(()=>busy=false);}
  }
  Future<void> confirm() async{
    final v=validated;
    if(busy||attempted||v==null||!validConfirmation(v,widget.companyId,widget.invoiceNumber,widget.totalFils))return;
    final g=generation;
    // Once confirmation is attempted, do not offer an automatic retry.
    setState((){busy=true;attempted=true;validated=null;message=null;});
    try{
      final r=await widget.call(widget.companyId,'confirm_submission',{'confirmed':true,'validation_id':v['validation_id'],'payload_sha256':v['payload_sha256']});
      if(!mounted||generation!=g)return;
      setState(()=>message=r['company_id']==widget.companyId&&r['environment']=='live'&&r['status']=='accepted'?'Provider accepted the submission. Follow buyer delivery and FTA reporting in Submission Status.':'Submission not confirmed. Check Submission Status before taking further action. Do not resend.');
    }catch(_){if(mounted&&generation==g)setState(()=>message='Submission outcome unknown. Check Submission Status. Do not resend.');}
    finally{if(mounted&&generation==g)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context){
    final v=validated;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Divider(),
      const Text('Production e-invoice',style:TextStyle(fontWeight:FontWeight.bold)),
      const Text('Check the exact saved invoice before sending. Only an authorized live confirmation can transmit it.'),
      if(!attempted&&v==null)OutlinedButton.icon(onPressed:busy?null:prepare,icon:const Icon(Icons.fact_check_outlined),label:const Text('Check submission readiness')),
      if(v!=null)...[
        Text('Invoice: ${widget.invoiceNumber}'),
        Text('Taxable: AED ${docMoney(v['net_fils'])}'),
        Text('VAT: AED ${docMoney(v['vat_fils'])}'),
        Text('Total: AED ${docMoney(widget.totalFils)}',style:const TextStyle(fontWeight:FontWeight.bold)),
        const Text('Confirmation authorizes transmission of this validated invoice to the accredited service provider.'),
        FilledButton.icon(onPressed:busy?null:confirm,icon:const Icon(Icons.send_outlined),label:const Text('Confirm & Submit E-Invoice')),
      ],
      if(busy)const LinearProgressIndicator(),
      if(message!=null)Text(message!),
    ]);
  }
}
