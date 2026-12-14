import 'package:flutter/material.dart';
import 'wafeq_live_setup.dart';
import 'commercial_document_format.dart';

String submissionLabel(Map row){
  final status=row['status'],delivery=row['delivery_status'],reporting=row['reporting_status'];
  if(status=='reserved'){return 'Reserved — not sent';}
  if(status=='submitting'||status=='uncertain'){return 'Submission unconfirmed';}
  if(status!='accepted'){return 'Status unavailable';}
  if(const ['failed','rejected','attention_required'].contains(delivery)||const ['rejected','withdrawn'].contains(reporting)||row['submission_status']=='failed'){return 'Needs attention';}
  if(delivery=='delivered_confirmed'&&reporting=='reported'){return 'Delivered and reported';}
  if(delivery=='not_applicable'&&reporting=='reported'){return 'Reported only';}
  if(delivery=='delivered_confirmed'){return 'Delivered — reporting pending';}
  if(reporting=='reported'){return 'Reported — delivery pending';}
  if(row['observed_at']==null){return 'Accepted — verification pending';}
  return 'Processing';
}
class EInvoiceSubmissionRegister extends StatefulWidget{
  const EInvoiceSubmissionRegister({super.key,required this.companyId,this.call=callLiveSetup});
  final int companyId;
  final LiveSetupCall call;
  @override
  State<EInvoiceSubmissionRegister> createState()=>_EInvoiceSubmissionRegisterState();
}
class _EInvoiceSubmissionRegisterState extends State<EInvoiceSubmissionRegister>{
  late Future<Map<String,dynamic>> future;
  final search=TextEditingController();
  String filter='All';
  @override
  void initState(){super.initState();load();}
  void load(){future=widget.call(widget.companyId,'list_submissions');}
  @override
  void didUpdateWidget(covariant EInvoiceSubmissionRegister oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.companyId!=widget.companyId||oldWidget.call!=widget.call){search.clear();filter='All';load();}
  }
  @override
  void dispose(){search.dispose();super.dispose();}
  String text(Object? v)=>v?.toString()??'—';
  String amount(Object? v)=>v is int?'AED '+docMoney(v):'—';
  bool attention(Map r)=>const ['Needs attention','Submission unconfirmed','Status unavailable'].contains(submissionLabel(r));
  bool complete(Map r)=>const ['Delivered and reported','Reported only'].contains(submissionLabel(r));
  void details(Map r)=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
    title:Text(text(r['invoice_number'])),
    content:SizedBox(width:430,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(text(r['buyer_name'])),Text(amount(r['total_fils'])),const Divider(),
      Text(submissionLabel(r),style:const TextStyle(fontWeight:FontWeight.bold)),
      Text('Buyer delivery: '+text(r['delivery_status'])),
      Text('FTA reporting: '+text(r['reporting_status'])),
      Text('Last verified (UTC): '+text(r['observed_at'])),
      if(r['failures'] is int&&(r['failures'] as int)>0)const Text('Latest lookup was unsuccessful. Previous verified status retained.'),
      const Divider(),const Text('Historical production record. A status lookup never resends an invoice.'),
      ExpansionTile(tilePadding:EdgeInsets.zero,title:const Text('Technical details'),children:[SelectableText('Provider document: '+text(r['document_id'])),SelectableText('Submission ID: '+text(r['id']))]),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  ));
  @override
  Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Production submission status',style:Theme.of(context).textTheme.titleLarge),
    const SizedBox(height:6),
    const Text('Actual production records only. Sandbox tests and local drafts are not submissions. Sending is currently locked.'),
    const SizedBox(height:12),
    Wrap(spacing:12,runSpacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[
      SizedBox(width:250,child:TextField(controller:search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(labelText:'Invoice or customer',prefixIcon:Icon(Icons.search)))),
      DropdownButton<String>(value:filter,items:const ['All','Processing','Completed','Needs attention'].map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),onChanged:(v)=>setState(()=>filter=v??'All')),
      OutlinedButton.icon(onPressed:()=>setState(load),icon:const Icon(Icons.refresh),label:const Text('Refresh status')),
    ]),
    const SizedBox(height:12),
    FutureBuilder<Map<String,dynamic>>(future:future,builder:(context,state){
      if(state.connectionState!=ConnectionState.done){return const LinearProgressIndicator();}
      final data=state.data;
      if(state.hasError||data==null||data['company_id']!=widget.companyId||data['environment']!='live'||data['send_enabled']!=false||data['rows'] is! List){return const Text('Production status unavailable. Refresh to try again.');}
      final rows=(data['rows'] as List).whereType<Map>().where((r)=>r['company_id']==widget.companyId).toList();
      final q=search.text.trim().toLowerCase();
      final visible=rows.where((r)=>(text(r['invoice_number'])+' '+text(r['buyer_name'])).toLowerCase().contains(q)&&(filter=='All'||(filter=='Completed'&&complete(r))||(filter=='Needs attention'&&attention(r))||(filter=='Processing'&&!complete(r)&&!attention(r)))).toList();
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:8,runSpacing:8,children:[
          Chip(label:Text('Loaded: '+rows.length.toString())),
          Chip(label:Text('Completed: '+rows.where(complete).length.toString())),
          Chip(label:Text('Needs attention: '+rows.where(attention).length.toString())),
        ]),
        if(data['truncated']==true)const Text('Showing only the latest 50 production records.'),
        const SizedBox(height:8),
        if(visible.isEmpty)Text(rows.isEmpty?'No production submissions yet.':'No records match the filters.')
        else for(final r in visible)Card(child:ListTile(
          title:Text(text(r['invoice_number'])+' • '+amount(r['total_fils'])),
          subtitle:Text(text(r['buyer_name'])+'\n'+submissionLabel(r)),
          trailing:const Icon(Icons.chevron_right),onTap:()=>details(r),
        )),
      ]);
    }),
  ])));
}
