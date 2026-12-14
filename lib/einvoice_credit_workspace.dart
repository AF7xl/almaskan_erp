import 'package:flutter/material.dart';
import 'wafeq_live_setup.dart';
import 'commercial_document_format.dart';

int? creditFils(String value){
  final raw=value.trim();
  if(!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(raw))return null;
  final parts=raw.split('.');
  return int.parse(parts.first)*100+(parts.length==2?int.parse(parts[1].padRight(2,'0')):0);
}
Map<String,int>? creditPreview(Map original,int? net){
  final base=original['net_fils'],vat=original['vat_fils'],available=original['available_net_fils'],availableVat=original['available_vat_fils'];
  if(base is! int||vat is! int||available is! int||availableVat is! int||net==null||base<=0||base>1000000000000||available<0||available>base||net<=0||net>available)return null;
  int roundedVat(int n)=>(n*5+50)~/100;
  final prior=base-available,priorVat=vat-availableVat;
  if(vat!=roundedVat(base)||priorVat!=roundedVat(prior))return null;
  final reduction=roundedVat(prior+net)-priorVat;
  return {'net_fils':net,'vat_fils':reduction,'total_fils':net+reduction,'remaining_net_fils':available-net,'remaining_vat_fils':availableVat-reduction};
}
String money(Object? value)=>value is int?'AED ${docMoney(value)}':'—';
class EInvoiceCreditWorkspace extends StatefulWidget{
  const EInvoiceCreditWorkspace({super.key,required this.companyId,this.call=callLiveSetup});
  final int companyId;
  final LiveSetupCall call;
  @override
  State<EInvoiceCreditWorkspace> createState()=>_EInvoiceCreditWorkspaceState();
}
class _EInvoiceCreditWorkspaceState extends State<EInvoiceCreditWorkspace>{
  late Future<Map<String,dynamic>> future;
  final search=TextEditingController();
  @override
  void initState(){super.initState();load();}
  void load(){future=widget.call(widget.companyId,'list_credit_workspace');}
  @override
  void didUpdateWidget(covariant EInvoiceCreditWorkspace oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.call!=widget.call){search.clear();load();}
  }
  @override
  void dispose(){search.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Electronic credit notes',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:6),
    const Text('Prepare corrections against verified original e-invoices. This workspace is read-only; previews are not issued credit notes and do not change balances or VAT.'),
    const SizedBox(height:12),
    Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      SizedBox(width:260,child:TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Search original invoice or customer',prefixIcon:Icon(Icons.search)))),
      OutlinedButton.icon(onPressed:()=>setState(load),icon:const Icon(Icons.refresh),label:const Text('Refresh')),
    ]),
    const SizedBox(height:12),
    FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,state){
      if(state.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
      final data=state.data;
      if(state.hasError||data==null||data['company_id']!=widget.companyId||data['environment']!='live'||data['send_enabled']!=false||data['financial_posted']!=false||data['originals'] is! List||data['plans'] is! List)return const Text('Credit note workspace unavailable. Refresh to try again.');
      final originals=(data['originals'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId).toList();
      final plans=(data['plans'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId).toList();
      final q=search.text.trim().toLowerCase();
      final visible=originals.where((r)=>('${r['invoice_number']} ${r['buyer_name']}').toLowerCase().contains(q));
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:8,children:[Chip(label:Text('Verified originals: ${originals.length}')),Chip(label:Text('Active plans: ${plans.where((r)=>r['status']=='planned_locally').length}'))]),
        if(data['truncated']==true)const Text('Latest 50 originals and 50 plans only.'),
        const SizedBox(height:12),
        Text('Original invoices',style:Theme.of(context).textTheme.titleMedium),
        if(visible.isEmpty)Text(originals.isEmpty?'No verified production invoices are available for credit.':'No original invoices match your search.')
        else for(final r in visible)Card(child:ListTile(title:Text('${r['invoice_number']??'—'}'),subtitle:Text('${r['buyer_name']??'—'} • Available taxable credit: ${money(r['available_net_fils'])}'),trailing:OutlinedButton(onPressed:r['available_net_fils'] is int&&(r['available_net_fils'] as int)>0?()=>showDialog<void>(context:context,builder:(_)=>CreditPreviewDialog(original:r)):null,child:const Text('Preview credit')))),
        const Divider(height:30),
        Text('Credit draft history',style:Theme.of(context).textTheme.titleMedium),
        if(plans.isEmpty)const Text('No credit drafts yet.')
        else for(final p in plans)Card(child:ListTile(title:Text('${p['original_invoice_number']??'—'} • ${money(p['total_fils'])}'),subtitle:Text('${p['reason']??'—'}\n${p['status']=='abandoned'?'Abandoned':'Planned — not issued'}'),isThreeLine:true)),
      ]);
    }),
  ])));
}
class CreditPreviewDialog extends StatefulWidget{
  const CreditPreviewDialog({super.key,required this.original});
  final Map original;
  @override
  State<CreditPreviewDialog> createState()=>_CreditPreviewDialogState();
}
class _CreditPreviewDialogState extends State<CreditPreviewDialog>{
  final amount=TextEditingController(),reason=TextEditingController();
  bool full=false;
  @override
  void dispose(){amount.dispose();reason.dispose();super.dispose();}
  @override
  Widget build(BuildContext context){
    final available=widget.original['available_net_fils'];
    final net=full&&available is int?available:creditFils(amount.text);
    final p=creditPreview(widget.original,net);
    return AlertDialog(title:Text('Credit preview • ${widget.original['invoice_number']}'),
      content:SizedBox(width:480,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Available taxable amount: ${money(available)}'),
        SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Full remaining credit'),value:full,onChanged:(v)=>setState(()=>full=v)),
        if(!full)TextField(controller:amount,keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Taxable credit amount (AED)')),
        TextField(controller:reason,maxLength:800,maxLines:2,decoration:const InputDecoration(labelText:'Correction reason (preview only)')),
        const Divider(),
        if(p==null)const Text('Enter a valid amount within the available credit.')
        else ...[
          Text('Taxable credit: ${money(p['net_fils'])}'),
          Text('VAT reduction: ${money(p['vat_fils'])}'),
          Text('Total credit: ${money(p['total_fils'])}',style:const TextStyle(fontWeight:FontWeight.bold)),
          Text('Remaining taxable credit capacity: ${money(p['remaining_net_fils'])}'),
        ],
        const SizedBox(height:12),
        const Text('Preview only. Saving, issuing, sending and posting are not enabled.'),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
    );
  }
}
