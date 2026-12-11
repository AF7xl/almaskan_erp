import 'record_actions.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';

typedef CorrectionRow=Map<String,dynamic>;
String _id(){
  final r=Random.secure(),b=List<int>.generate(16,(_)=>0);
  for(var i=0;i<16;i++){b[i]=r.nextInt(256);}
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
int _f(Object? v)=>(v as num?)?.toInt()??0;

List<CorrectionRow> activeReceiptAllocations(List<CorrectionRow> events,String receiptId){
  final byInvoice=<String,CorrectionRow>{};
  for(final e in events.where((e)=>e['receipt_id']==receiptId)){
    final id=e['invoice_id'] as String;
    final old=byInvoice[id];
    byInvoice[id]={...e,'amount_fils':_f(old?['amount_fils'])+_f(e['amount_fils'])};
  }
  return byInvoice.values.where((e)=>_f(e['amount_fils'])>0).toList();
}
Future<bool> openCorrectionEditor(BuildContext context,{required int companyId,required String kind,required CorrectionRow original,List<CorrectionRow> allocations=const []}) async =>
  await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>CorrectionEditor(companyId:companyId,kind:kind,original:original,allocations:allocations))??false;

class CorrectionEditor extends StatefulWidget{
  const CorrectionEditor({super.key,required this.companyId,required this.kind,required this.original,required this.allocations});
  final int companyId;
  final String kind;
  final CorrectionRow original;
  final List<CorrectionRow> allocations;
  @override
  State<CorrectionEditor> createState()=>_CorrectionEditorState();
}
class _CorrectionEditorState extends State<CorrectionEditor>{
  final id=_id(),reason=TextEditingController();
  final amounts=<String,TextEditingController>{};
  bool busy=false,confirmed=false;
  String? error;
  bool get credit=>widget.kind=='credit';
  bool get release=>widget.kind=='unallocate';
  @override
  void initState(){
    super.initState();
    for(final a in widget.allocations){
      amounts[a['invoice_id'] as String]=TextEditingController(text:'0.00');
    }
  }
  @override
  void dispose(){reason.dispose();for(final c in amounts.values){c.dispose();}super.dispose();}
  Future<void> save() async{
    if(busy||!confirmed)return;
    final why=reason.text.trim();
    if(why.length<5||why.length>1500){setState(()=>error='Enter a reason of 5–1500 characters.');return;}
    final inputs=<CorrectionRow>[];
    if(release){
      for(final a in widget.allocations){
        final n=decimalScaled(amounts[a['invoice_id']]!.text,2);
        if(n==null||n>_f(a['amount_fils'])){setState(()=>error='Release amount must not exceed the active allocation.');return;}
        if(n>0){inputs.add({'invoice_id':a['invoice_id'],'amount_fils':n});}
      }
      if(inputs.isEmpty){setState(()=>error='Enter an amount to release.');return;}
    }
    setState((){busy=true;error=null;});
    try{
      final client=Supabase.instance.client;
      final table=credit?'erp_invoice_credits':'erp_receipt_corrections';
      final existing=await client.from(table).select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
      if(existing==null){
        await client.from(table).insert({
          'id':id,'company_id':widget.companyId,'reason':why,
          if(credit)'invoice_id':widget.original['id'],
          if(!credit)...{'receipt_id':widget.original['id'],'kind':widget.kind,'inputs':inputs},
        }).select('id').single();
      }
      if(mounted){actionFeedback(context,'Correction saved successfully.');Navigator.pop(context,true);}
    }on PostgrestException catch(e){if(mounted)setState(()=>error=e.message);}
    catch(_){if(mounted)setState(()=>error='Save not confirmed. Retry with the same form, or refresh the original record.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:Text(credit?'Delete / cancel invoice':release?'Release allocation':'Reverse receipt'),
    content:SizedBox(width:720,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      Text(credit?'Cancel this invoice by recording a full credit. Its balance is removed; the original invoice and credit note are retained. Release any active payment allocations before cancelling.':release?'Release the selected allocation back to customer credit. This does not reverse the actual receipt.':'Only reverse if the original receipt is erroneous or the payment has actually failed/been returned. This is not a refund command. All active allocations are reversed.'),
      const SizedBox(height:18),
      if(release)for(final a in widget.allocations)Padding(padding:const EdgeInsets.only(bottom:12),child:TextField(
        enabled:!busy,controller:amounts[a['invoice_id']],keyboardType:const TextInputType.numberWithOptions(decimal:true),
        decoration:InputDecoration(labelText:'${a['invoice_number']} — release AED',helperText:'Active AED ${quoteMoney(_f(a['amount_fils']))}'),
      )),
      if(!release)Text('Original amount AED ${quoteMoney(_f(widget.original[credit?'total_fils':'amount_fils']))}'),
      const SizedBox(height:12),
      TextField(controller:reason,enabled:!busy,maxLines:3,decoration:const InputDecoration(labelText:'Required correction reason')),
      CheckboxListTile(contentPadding:EdgeInsets.zero,value:confirmed,onChanged:busy?null:(v)=>setState(()=>confirmed=v??false),title:const Text('I confirm this permanent correction is accurate.')),
      if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
    ]))),
    actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),
      FilledButton(onPressed:busy||!confirmed?null:save,child:Text(busy?'Saving…':'Record correction'))],
  ));
}
