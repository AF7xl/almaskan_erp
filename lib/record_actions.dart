import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void actionFeedback(BuildContext context,String message){
  if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior:SnackBarBehavior.floating,content:Text(message),duration:const Duration(seconds:5)));
}
Future<bool> deleteUnusedRecord(BuildContext context,{required String table,required int companyId,required String id,required String label,int? version}) async{
  final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(title:Text('Delete $label?'),content:const Text('Permanently remove this record? This cannot be undone. Finalized financial documents are protected.'),actions:[
    TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),
    FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:()=>Navigator.pop(context,true),child:const Text('Delete permanently')),
  ]));
  if(ok!=true||!context.mounted)return false;
  try{
    var q=Supabase.instance.client.from(table).delete().eq('company_id',companyId).eq('id',id);
    if(version!=null){q=q.eq('version',version);}
    final result=await q.select('id').maybeSingle();
    if(result==null)throw StateError('Deletion not confirmed');
    if(context.mounted)actionFeedback(context,'$label deleted successfully.');
    return true;
  }catch(_){
    if(context.mounted)await showDialog<void>(context:context,builder:(context)=>AlertDialog(title:const Text('Deletion not confirmed'),content:const Text('The record may have changed, be finalized or have linked records. Refresh before trying again.'),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('OK'))]));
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
    title:const Text('Delete / cancel expense?'),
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
    title:Text('Delete / cancel ${widget.number}?'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('Cancel this quotation and all its saved revisions. It will disappear from active quotations and contract totals. Original documents remain in cancellation history. Delete unfinished revisions and cancel linked invoices first.'),
      const SizedBox(height:12),
      TextField(controller:reason,maxLines:3,maxLength:1500,decoration:const InputDecoration(labelText:'Reason for cancellation'),onChanged:(_)=>setState((){})),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Keep document')),FilledButton(style:FilledButton.styleFrom(backgroundColor:Theme.of(context).colorScheme.error),onPressed:reason.text.trim().length<5?null:()=>Navigator.pop(context,reason.text.trim()),child:const Text('Confirm cancellation'))],
  );
}
