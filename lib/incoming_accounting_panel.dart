import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';
import 'einvoice_production_panel.dart';

int? incomingFils(String raw){
 final s=raw.trim();if(!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(s))return null;
 final p=s.split('.');return int.parse(p[0])*100+(p.length==2?int.parse(p[1].padRight(2,'0')):0);
}
String _money(Object? v)=>v is int?'AED ${docMoney(v)}':'—';
String _request(){
 final r=Random.secure(),b=List<int>.generate(16,(_)=>r.nextInt(256));b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
 final s=b.map((n)=>n.toRadixString(16).padLeft(2,'0')).join();
 return '${s.substring(0,8)}-${s.substring(8,12)}-${s.substring(12,16)}-${s.substring(16,20)}-${s.substring(20)}';
}
class IncomingAccountingDialog extends StatefulWidget{
 const IncomingAccountingDialog({super.key,required this.companyId,required this.row,required this.call});
 final int companyId;final Map row;final ProductionCall call;
 @override State<IncomingAccountingDialog> createState()=>_IncomingAccountingDialogState();
}
class _IncomingAccountingDialogState extends State<IncomingAccountingDialog>{
 final amount=TextEditingController(text:'0'),reason=TextEditingController();
 bool supply=false,period=false,payment=false,busy=false,confirmed=false,attempted=false;
 String kind='material';String? project;String? message;
 late final Future<List<Map<String,dynamic>>> projects;
 bool get posting=>widget.row['status']=='vat_reviewed';
 @override void initState(){super.initState();projects=posting?_loadProjects():Future.value([]);}
 Future<List<Map<String,dynamic>>> _loadProjects()async{
  final p=await Supabase.instance.client.from('erp_projects').select('id,name,project_number').eq('company_id',widget.companyId).order('project_number').limit(200);
  return List<Map<String,dynamic>>.from(p);
 }
 @override void dispose(){amount.dispose();reason.dispose();super.dispose();}
 Future<void> submit()async{
  if(busy||attempted||!confirmed)return;
  final net=widget.row['net_fils'],vat=widget.row['vat_fils'],rec=incomingFils(amount.text);
  if(!posting&&(rec==null||vat is! int||rec>vat||!supply||(rec>0&&(!period||!payment||widget.row['due_date']==null))))return;
  setState((){busy=true;attempted=true;});
  try{
   final r=await widget.call(widget.companyId,posting?'post_incoming_expense':'review_incoming_vat',{
    'document_id':widget.row['id'],'evidence_sha256':widget.row['evidence_sha256'],'confirmed':true,
    if(posting)...{'kind':kind,'description':reason.text.trim(),'allocations':kind=='material'&&project!=null?[{'project_id':project,'net_fils':net}]:[]}
    else ...{'recoverable_fils':rec,'reference':reason.text.trim(),'supply_verified':supply,'tax_period_confirmed':period,'payment_intention_confirmed':payment},
   });
   if(!mounted)return;
   if(r['company_id']==widget.companyId&&r['id']==widget.row['id']&&r['status']==(posting?'posted':'vat_reviewed')&&r['financial_posted']==posting){Navigator.pop(context);return;}
   setState(()=>message='Operation not confirmed. Close and refresh the inbox.');
  }catch(_){if(mounted)setState(()=>message='Operation unavailable. Close and refresh before retrying.');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>AlertDialog(title:Text(posting?'Post verified supplier expense':'Independent input VAT review'),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
  Text('Invoice: ${widget.row['invoice_number']} · ${_money(widget.row['total_fils'])}'),
  if(posting)...[
   Text('Reviewed recoverable VAT: ${_money(widget.row['recoverable_fils'])}'),
   DropdownButtonFormField<String>(initialValue:kind,items:const [DropdownMenuItem(value:'material',child:Text('Material expense')),DropdownMenuItem(value:'admin',child:Text('Administrative expense'))],onChanged:busy||attempted?null:(v)=>setState((){kind=v!;project=null;})),
   if(kind=='material')FutureBuilder<List<Map<String,dynamic>>>(future:projects,builder:(context,s){
    if(s.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
    if(s.hasError)return const Text('Project list unavailable. Leave unallocated or close and retry.');
    return DropdownButtonFormField<String>(initialValue:project,isExpanded:true,decoration:const InputDecoration(labelText:'Allocate full taxable amount to project (optional)'),items:[const DropdownMenuItem<String>(value:null,child:Text('Unallocated')),for(final p in s.data??[])DropdownMenuItem(value:p['id'] as String,child:Text('${p['project_number']} · ${p['name']}',overflow:TextOverflow.ellipsis))],onChanged:busy||attempted?null:(v)=>setState(()=>project=v));
   }),
  ]else ...[
   const Text('A different authorized reviewer must confirm the actual supply, tax eligibility and timing. Zero recovery is allowed. This is not a VAT return.'),
   Text('Document VAT: ${_money(widget.row['vat_fils'])}'),
   TextField(controller:amount,enabled:!busy&&!attempted,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Approved recoverable VAT (AED)'),onChanged:(_)=>setState((){})),
   CheckboxListTile(value:supply,title:const Text('Supply and supporting evidence verified'),onChanged:busy||attempted?null:(v)=>setState(()=>supply=v??false)),
   CheckboxListTile(value:period,title:const Text('Eligible tax period and recovery confirmed'),onChanged:busy||attempted?null:(v)=>setState(()=>period=v??false)),
   CheckboxListTile(value:payment,title:const Text('Required payment or payment intention confirmed'),onChanged:busy||attempted?null:(v)=>setState(()=>payment=v??false)),
  ],
  TextField(controller:reason,enabled:!busy&&!attempted,maxLength:800,maxLines:2,decoration:InputDecoration(labelText:posting?'Expense description':'Tax review evidence reference'),onChanged:(_)=>setState((){})),
  CheckboxListTile(value:confirmed,title:Text(posting?'Confirm accounting posting (no payment)':'Confirm independent review'),onChanged:busy||attempted?null:(v)=>setState(()=>confirmed=v??false)),
  if(message!=null)Text(message!),if(busy)const LinearProgressIndicator(),
 ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Close')),FilledButton(onPressed:busy||attempted||!confirmed||reason.text.trim().length<(posting?3:8)||(!posting&&!supply)?null:submit,child:Text(posting?'Post expense':'Save VAT review'))]);
}
class SupplierPayablesDialog extends StatefulWidget{
 const SupplierPayablesDialog({super.key,required this.companyId,required this.call});
 final int companyId;final ProductionCall call;
 @override State<SupplierPayablesDialog> createState()=>_SupplierPayablesDialogState();
}
class _SupplierPayablesDialogState extends State<SupplierPayablesDialog>{
 late Future<Map<String,dynamic>> future;
 bool busy=false;
 @override void initState(){super.initState();load();}
 void load(){future=widget.call(widget.companyId,'list_supplier_payables',{});}
 Future<void> change(Map row,{Map? payment})async{
  if(busy)return;
  final result=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_SupplierPaymentInput(row:row,payment:payment));
  if(!mounted||result==null||busy)return;
  setState(()=>busy=true);
  try{
   final r=await widget.call(widget.companyId,payment==null?'record_supplier_payment':'reverse_supplier_payment',result);
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(r['company_id']==widget.companyId&&r['status']==(payment==null?'recorded':'reversed')&&r['transfer_initiated']==false?'Payment record updated. No transfer initiated.':'Payment record not confirmed.')));
  }catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Payment record unavailable. Refresh before retrying.')));}
  finally{if(mounted)setState((){busy=false;load();});}
 }
 @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Supplier payables'),content:SizedBox(width:650,child:FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,s){
  if(s.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
  final d=s.data;if(s.hasError||d==null||d['company_id']!=widget.companyId||d['environment']!='live'||d['rows'] is! List)return const Text('Payables unavailable.');
  final rows=(d['rows'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId);
  final enabled=d['payment_enabled']==true;
  return SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
   const Text('Recorded payments only — no bank transfers.'),
   if(d['truncated']==true)const Text('Latest 50 payables only.'),
   if(rows.isEmpty)const Text('No posted supplier payables.'),
   for(final row in rows)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text('${row['supplier_name']} · ${row['invoice_number']}',style:const TextStyle(fontWeight:FontWeight.bold)),
    Text('Total ${_money(row['total_fils'])} · Paid ${_money(row['paid_fils'])} · Outstanding ${_money(row['outstanding_fils'])}'),
    Text('Due: ${row['due_date']??'Not specified'}'),
    if(enabled&&row['outstanding_fils'] is int&&(row['outstanding_fils'] as int)>0)TextButton(onPressed:busy?null:()=>change(row),child:const Text('Record payment')),
    for(final p in (row['payments'] as List? ?? []).whereType<Map>())ListTile(contentPadding:EdgeInsets.zero,title:Text('${_money(p['amount_fils'])} · ${p['date']}'),subtitle:Text('${p['reference']}${p['reversed']==true?' · Reversed':''}'),trailing:enabled&&p['reversed']!=true?TextButton(onPressed:busy?null:()=>change(row,payment:p),child:const Text('Reverse record')):null),
   ]))),
  ]));
 })),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Close'))]);
}
class _SupplierPaymentInput extends StatefulWidget{
 const _SupplierPaymentInput({required this.row,this.payment});
 final Map row;final Map? payment;
 @override State<_SupplierPaymentInput> createState()=>_SupplierPaymentInputState();
}
class _SupplierPaymentInputState extends State<_SupplierPaymentInput>{
 final amount=TextEditingController(),reference=TextEditingController(),date=TextEditingController();
 bool confirmed=false;
 @override void dispose(){amount.dispose();reference.dispose();date.dispose();super.dispose();}
 @override Widget build(BuildContext context){
  final reverse=widget.payment!=null,n=incomingFils(amount.text),remaining=widget.row['outstanding_fils'];
  final valid=confirmed&&(reverse?reference.text.trim().length>=8:n!=null&&n>0&&remaining is int&&n<=remaining&&RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.text)&&reference.text.trim().length>=3);
  return AlertDialog(title:Text(reverse?'Reverse payment record':'Record supplier payment'),content:SizedBox(width:400,child:Column(mainAxisSize:MainAxisSize.min,children:[
   if(!reverse)...[Text('Outstanding: ${_money(remaining)}'),TextField(controller:amount,decoration:const InputDecoration(labelText:'Amount (AED)'),onChanged:(_)=>setState((){})),TextField(controller:date,decoration:const InputDecoration(labelText:'Actual payment date (YYYY-MM-DD)'),onChanged:(_)=>setState((){}))],
   TextField(controller:reference,decoration:InputDecoration(labelText:reverse?'Reversal reason':'Payment evidence reference'),onChanged:(_)=>setState((){})),
   CheckboxListTile(value:confirmed,title:const Text('Confirm record only — no money transfer'),onChanged:(v)=>setState(()=>confirmed=v??false)),
  ])),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:valid?()=>Navigator.pop(context,{'confirmed':true,if(reverse)...{'payment_id':widget.payment!['id'],'reason':reference.text.trim()}else ...{'document_id':widget.row['id'],'request_id':_request(),'amount_fils':n,'payment_date':date.text,'reference':reference.text.trim()}}):null,child:const Text('Confirm'))]);
 }
}
