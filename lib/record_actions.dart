import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void actionFeedback(BuildContext context,String message){
  if(context.mounted){
    final messenger=ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(behavior:SnackBarBehavior.floating,content:Text(message),duration:const Duration(seconds:5),showCloseIcon:true));
  }
}
Future<bool> deleteUnusedRecord(BuildContext context,{required String table,required int companyId,required String id,required String label,int? version}) async{
  final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(scrollable:true,icon:Icon(Icons.delete_outline,color:Theme.of(context).colorScheme.error),title:Text('Delete $label?'),content:const Text('This record will be permanently removed. This action cannot be undone. Issued financial documents are protected.'),actions:[
    TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
    FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:()=>Navigator.pop(context,true),child:const Text('Delete permanently')),
  ]));
  if(ok!=true||!context.mounted)return false;
  try{
    var q=Supabase.instance.client.from(table).delete().eq('company_id',companyId).eq('id',id);
    if(version!=null){q=q.eq('version',version);}
    final result=await q.select('id').maybeSingle();
    if(result==null)throw StateError('Unable to delete');
    if(context.mounted)actionFeedback(context,'$label deleted successfully.');
    return true;
  }catch(_){
    if(context.mounted)await showDialog<void>(context:context,builder:(context)=>AlertDialog(title:const Text('Deletion not confirmed'),content:const Text('This record may have been updated, issued or linked to another document. Refresh the page before trying again.'),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('OK'))]));
    return false;
  }
}
class CancelExpenseDialog extends StatefulWidget{
  const CancelExpenseDialog({super.key});
  @override
  State<CancelExpenseDialog> createState()=>_CancelExpenseDialogState();
}
class _CancelExpenseDialogState extends State<CancelExpenseDialog>{
  final controller=TextEditingController();
  @override
  void dispose(){controller.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>AlertDialog(
    icon:Icon(Icons.warning_amber_rounded,color:Theme.of(context).colorScheme.error),
    title:const Text('Cancel expense?'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('This removes the amount from active balances. The original entry, attachments and history remain available.'),
      const SizedBox(height:12),
      TextField(controller:controller,maxLines:3,maxLength:500,decoration:const InputDecoration(labelText:'Reason for cancellation'),onChanged:(_)=>setState((){})),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Keep record')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:controller.text.trim().length<3?null:()=>Navigator.pop(context,controller.text.trim()),child:const Text('Confirm cancellation'))],
  );
}

class CancelQuoteDialog extends StatefulWidget{
  const CancelQuoteDialog({super.key,required this.number});
  final String number;
  @override
  State<CancelQuoteDialog> createState()=>_CancelQuoteDialogState();
}
class _CancelQuoteDialogState extends State<CancelQuoteDialog>{
  final reason=TextEditingController();
  @override
  void dispose(){reason.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>AlertDialog(
    icon:Icon(Icons.warning_amber_rounded,color:Theme.of(context).colorScheme.error),
    title:Text('Cancel ${widget.number}?'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Cancel this quotation and all its saved revisions. It will disappear from active quotations and contract totals. Original documents remain in cancellation history. Delete unfinished revisions and cancel linked invoices first.'),
      const SizedBox(height:12),
      TextField(controller:reason,maxLines:3,maxLength:1500,decoration:const InputDecoration(labelText:'Reason for cancellation'),onChanged:(_)=>setState((){})),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Keep document')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:reason.text.trim().length<5?null:()=>Navigator.pop(context,reason.text.trim()),child:const Text('Confirm cancellation'))],
  );
}

Future<Set<String>> loadRemovedRecords(int companyId,String entity) async{
  final ids=<String>{};
  for(var offset=0;;offset+=500){
    final page=await Supabase.instance.client.from('erp_record_removals').select('record_id').eq('company_id',companyId).eq('entity',entity).order('record_id').range(offset,offset+499);
    ids.addAll(page.map((r)=>r['record_id'] as String));
    if(page.length<500)return ids;
  }
}
Future<void> retainRemovedRecord(int companyId,String entity,String id) async{
  final client=Supabase.instance.client;
  try{
    await client.from('erp_record_removals').insert({'company_id':companyId,'entity':entity,'record_id':id}).select('record_id').single();
  }catch(_){
    final existing=await client.from('erp_record_removals').select('record_id').eq('company_id',companyId).eq('entity',entity).eq('record_id',id).maybeSingle();
    if(existing==null)rethrow;
  }
}
Future<bool> removeFromRegister(BuildContext context,{required int companyId,required String entity,required String id,required String label}) async{
  final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
    scrollable:true,icon:Icon(Icons.inventory_2_outlined,color:Theme.of(context).colorScheme.error),
    title:Text('Remove $label from active register?'),
    content:const Text('This cannot be undone from the app. The record and linked files will remain in Removed records for accounting history. Existing balances and payment obligations will not change. Use financial cancellation if the amount itself is incorrect.'),
    actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:()=>Navigator.pop(context,true),child:const Text('Remove permanently from register'))],
  ));
  if(ok!=true||!context.mounted)return false;
  try{
    await retainRemovedRecord(companyId,entity,id);
    if(context.mounted)actionFeedback(context,'Removed from active register. Linked records retained.');
    return true;
  }catch(_){
    if(context.mounted)actionFeedback(context,'Unable to confirm removal. Refresh the page before trying again.');
    return false;
  }
}
