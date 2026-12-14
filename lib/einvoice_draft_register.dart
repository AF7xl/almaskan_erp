import 'package:flutter/material.dart';
import 'wafeq_sandbox_connection.dart';
import 'commercial_document_format.dart';

/// Historical evidence, never an approval or submission queue.
class EInvoiceDraftRegister extends StatefulWidget {
  const EInvoiceDraftRegister({super.key,required this.companyId,required this.call});
  final int companyId;
  final SandboxConnectionCall call;
  @override
  State<EInvoiceDraftRegister> createState()=>_EInvoiceDraftRegisterState();
}
class _EInvoiceDraftRegisterState extends State<EInvoiceDraftRegister> {
  late Future<Map<String,dynamic>> future;
  final search=TextEditingController();
  @override
  void initState(){super.initState();future=widget.call(widget.companyId,'list_local_drafts');}
  @override
  void didUpdateWidget(covariant EInvoiceDraftRegister oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.call!=widget.call){
      search.clear();future=widget.call(widget.companyId,'list_local_drafts');
    }
  }
  @override
  void dispose(){search.dispose();super.dispose();}
  String text(Object? x)=>x?.toString()??'—';
  String amount(Object? x)=>x is int?'AED ${docMoney(x)}':'—';
  String sourceLabel(Object? x)=>switch(x){
    'version_matches'=>'Source version matches — re-review required',
    'source_changed'=>'Source changed — rebuild and review',
    'removed'=>'Removed — blocked',
    'credited'=>'Credited — blocked',
    'not_eligible'=>'Not eligible — blocked',
    _=>'Source unavailable — blocked',
  };
  void details(Map row)=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
    title:const Text('Archived local draft'),
    content:SizedBox(width:520,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      SelectableText('Draft ID: ${text(row['id'])}'),
      Text('Invoice: ${text(row['invoice_number'])}'),
      Text('Customer: ${text(row['buyer_name'])}'),
      Text('Prepared (UTC): ${text(row['prepared_at'])}'),
      Text('Source version: ${text(row['source_version'])}'),
      Text('Stage: ${text(row['stage'])}'),
      const Divider(),
      Text('Taxable: ${amount(row['net_fils'])}'),
      Text('VAT: ${amount(row['vat_fils'])}'),
      Text('Total: ${amount(row['total_fils'])}'),
      const Divider(),
      Text(sourceLabel(row['source_state'])),
      const Text('Outstanding review requirements:',style:TextStyle(fontWeight:FontWeight.bold)),
      for(final code in (row['requirements'] is List?row['requirements'] as List:const []))Text('• ${text(code).replaceAll('_',' ')}'),
      const SizedBox(height:8),
      SelectableText('Evidence fingerprint: ${text(row['content_sha256'])}'),
      const SizedBox(height:8),
      const Text('Historical evidence only. Not approved, not ASP validated, and sending disabled.'),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  ));
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Outgoing e-invoice draft register',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:6),
    const Text('Saved immutable draft history for the selected company. Latest 50 drafts. No production submission or approval.'),
    const SizedBox(height:12),
    Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      SizedBox(width:280,child:TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Search invoice or customer',prefixIcon:Icon(Icons.search)))),
      OutlinedButton.icon(onPressed:()=>setState(()=>future=widget.call(widget.companyId,'list_local_drafts')),icon:const Icon(Icons.refresh),label:const Text('Refresh draft register')),
    ]),
    const SizedBox(height:12),
    FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,state){
      if(state.connectionState!=ConnectionState.done)return const LinearProgressIndicator();
      final result=state.data;
      if(state.hasError||result==null||result['send_enabled']!=false||result['draft_rows'] is! List)return const Text('Draft register unavailable. Verify company access and refresh.');
      final rows=(result['draft_rows'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId&&r['send_enabled']==false).toList();
      final q=search.text.trim().toLowerCase();
      final visible=rows.where((r)=>'${text(r['invoice_number'])} ${text(r['buyer_name'])}'.toLowerCase().contains(q)).toList();
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('${visible.length} of ${rows.length} loaded drafts • Sending disabled'),
        if(result['truncated']==true)const Text('Older history exists. This view is limited to the newest 50 drafts.'),
        const SizedBox(height:8),
        if(visible.isEmpty)Text(rows.isEmpty?'No saved local drafts.':'No drafts match your search.')
        else for(final r in visible)Card(child:ListTile(
          title:Text('${text(r['invoice_number'])} • ${amount(r['total_fils'])}'),
          subtitle:Text('${text(r['buyer_name'])}\n${text(r['prepared_at'])} • ${sourceLabel(r['source_state'])}'),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>details(r),
        )),
      ]);
    }),
  ])));
}
