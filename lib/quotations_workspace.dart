import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'quotation_pdf.dart';
import 'invoices_workspace.dart';
import 'service_catalog.dart';

typedef QuoteRow=Map<String,dynamic>;
String _quoteId(){
  final r=Random.secure();
  final b=List<int>.generate(16,(_)=>r.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
class QuotationsWorkspace extends StatefulWidget{
  const QuotationsWorkspace({super.key,required this.companyId,required this.projectId,required this.kind});
  final int companyId;
  final String projectId,kind;
  @override
  State<QuotationsWorkspace> createState()=>_QuotationsWorkspaceState();
}
class _QuotationsWorkspaceState extends State<QuotationsWorkspace>{
  final client=Supabase.instance.client;
  List<QuoteRow> rows=[];
  Map<String,String> lpos={};
  bool loading=true,busy=false,failed=false;
  String? message;
  String get label=>widget.kind=='variation'?'Variation':'Quotation';
  @override
  void initState(){super.initState();load();}
  Future<void> load() async {
    if(!mounted)return;
    setState(()=>loading=true);
    try{
      final out=<QuoteRow>[];
      for(var offset=0;;offset+=200){
        final page=await client.from('erp_quotes').select().eq('company_id',widget.companyId).eq('project_id',widget.projectId).eq('kind',widget.kind).order('created_at',ascending:false).order('id').range(offset,offset+199);
        out.addAll(page);if(page.length<200)break;
      }
      final orders=<String,String>{};
      if(widget.kind=='variation'){
        for(var offset=0;offset<out.length;offset+=100){
          final ids=out.skip(offset).take(100).map((r)=>r['id'] as String).toList();
          final records=await client.from('erp_variation_lpos').select('quote_id,lpo_number').eq('company_id',widget.companyId).inFilter('quote_id',ids);
          for(final r in records){orders[r['quote_id'] as String]=r['lpo_number'] as String;}
        }
      }
      if(mounted)setState((){rows=out;lpos=orders;loading=false;});
    }catch(_){if(mounted)setState((){loading=false;failed=true;message='Unable to load quotations.';});}
  }
  Future<void> editor({QuoteRow? source,bool revise=false}) async {
    if(busy)return;
    setState(()=>busy=true);
    try{
      final settings=await client.from('erp_company').select('quotation_terms').eq('id',widget.companyId).single();
      final services=await loadServices(widget.companyId,activeOnly:true);
      if(!mounted)return;
      final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>QuoteEditor(
        companyId:widget.companyId,projectId:widget.projectId,kind:widget.kind,
        source:source,revise:revise,defaultTerms:settings['quotation_terms'] as String? ?? '',services:services,
      ));
      if(saved==true&&mounted)await load();
    }catch(_){if(mounted)setState((){failed=true;message='Could not open quotation editor.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> transition(QuoteRow row,String status) async {
    if(busy)return;
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text(status=='issued'?'Issue quotation?':status=='approved'?'Confirm customer approval?':'Mark rejected?'),
      content:Text(status=='issued'?'A number will be assigned and the issued content will become read-only. Future changes require a revision.':'Confirm the customer decision for this quotation version.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm'))],
    ));
    if(ok!=true||!mounted)return;
    setState((){busy=true;message=null;});
    try{
      await client.from('erp_quotes').update({'status':status}).eq('company_id',widget.companyId).eq('project_id',widget.projectId).eq('id',row['id'] as String).eq('version',row['version'] as int).select('id').single();
      if(mounted){setState((){failed=false;message='Quotation updated.';});await load();}
    }catch(_){if(mounted){setState((){failed=true;message='Update not confirmed. Refresh and review the latest version.';});await load();}}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> download(QuoteRow row) async {
    if(busy)return;
    setState(()=>busy=true);
    try{await saveQuotationPdf(row);}
    catch(_){if(mounted)setState((){failed=true;message='PDF export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> convert(QuoteRow row,String kind) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await openInvoiceEditor(context,companyId:widget.companyId,projectId:widget.projectId,kind:kind,quote:row);
      if(saved&&mounted)setState((){failed=false;message='Invoice draft saved. Review it in the project invoice tab.';});
    }catch(_){if(mounted)setState((){failed=true;message='Could not open invoice conversion.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> editLpo(QuoteRow row) async{
    if(busy)return;
    final id=row['id'] as String;
    final number=await showDialog<String>(context:context,builder:(_)=>VariationLpoEditor(initialValue:lpos[id]??''));
    if(number==null||!mounted)return;
    setState((){busy=true;message=null;});
    try{
      if(lpos.containsKey(id)){
        await client.from('erp_variation_lpos').update({'lpo_number':number}).eq('company_id',widget.companyId).eq('quote_id',id).select('quote_id').single();
      }else{
        await client.from('erp_variation_lpos').insert({'company_id':widget.companyId,'quote_id':id,'lpo_number':number}).select('quote_id').single();
      }
      if(mounted){setState((){failed=false;message='Variation LPO updated.';});await load();}
    }catch(_){if(mounted){setState((){failed=true;message='LPO save not confirmed. Refresh and retry.';});await load();}}
    finally{if(mounted)setState(()=>busy=false);}
  }
  bool latest(QuoteRow row)=>!rows.any((r)=>r['family_id']==row['family_id']&&(r['revision'] as num)>(row['revision'] as num));
  bool effective(QuoteRow row)=>row['status']=='approved'&&!rows.any((r)=>r['family_id']==row['family_id']&&r['status']=='approved'&&(r['revision'] as num)>(row['revision'] as num));
  Widget card(QuoteRow row){
    final draft=row['status']=='draft',current=latest(row);
    return Card(child:ExpansionTile(
      title:Text('${row['quote_number']??'Draft'} · ${row['subject']}'),
      subtitle:Text('${row['status']}${effective(row)?' · Current accepted version':''} · AED ${quoteMoney((row['total_fils'] as num).toInt())}'),
      childrenPadding:const EdgeInsets.all(16),
      children:[
        if(widget.kind=='variation'&&(row['status']=='issued'||row['status']=='approved'))
          ListTile(contentPadding:EdgeInsets.zero,title:Text((lpos[row['id']]??'').trim().isEmpty?'LPO not received':'LPO: ${lpos[row['id']]}'),trailing:OutlinedButton(onPressed:busy?null:()=>editLpo(row),child:const Text('Record LPO'))),
        if(row['revision']!=0)Align(alignment:Alignment.centerLeft,child:Text('Revision ${row['revision']}')),
        for(final item in row['lines'] as List)
          ListTile(contentPadding:EdgeInsets.zero,title:Text(item['description'].toString()),subtitle:Text('${item['quantity']} ${item['unit']} × AED ${item['rate']}'),trailing:Text(quoteMoney((item['gross_fils'] as num).toInt()))),
        Align(alignment:Alignment.centerRight,child:Text('Discount AED ${quoteMoney((row['discount_fils'] as num).toInt())} · VAT AED ${quoteMoney((row['vat_fils'] as num).toInt())}')),
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:8,children:[
          if(draft)...[
            OutlinedButton(onPressed:busy?null:()=>editor(source:row),child:const Text('Edit')),
            FilledButton(onPressed:busy?null:()=>transition(row,'issued'),child:const Text('Issue')),
          ]else...[
            OutlinedButton.icon(onPressed:busy?null:()=>download(row),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('PDF')),
            if(current)OutlinedButton(onPressed:busy?null:()=>editor(source:row,revise:true),child:const Text('Revise')),
            if(current&&row['status']=='issued')...[
              FilledButton(onPressed:busy?null:()=>transition(row,'approved'),child:const Text('Approve')),
              OutlinedButton(onPressed:busy?null:()=>transition(row,'rejected'),child:const Text('Reject')),
            ],
            if(effective(row))...[
              FilledButton(onPressed:busy?null:()=>convert(row,'invoice'),child:const Text('Convert to invoice')),
              OutlinedButton(onPressed:busy?null:()=>convert(row,'tax_invoice'),child:const Text('Create tax invoice')),
            ],
          ],
        ]),
      ],
    ));
  }
  @override
  Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
      Text('${rows.length} saved versions',style:Theme.of(context).textTheme.titleMedium),
      FilledButton.icon(onPressed:busy||loading?null:()=>editor(),icon:const Icon(Icons.add),label:Text('New $label')),
      IconButton(onPressed:busy||loading?null:load,icon:const Icon(Icons.refresh)),
    ]),
    if(message!=null)Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800)),
    if(loading||busy)const LinearProgressIndicator(),
    if(!loading&&rows.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('No quotations yet.')),
    for(final row in rows)card(row),
  ]);
}
class _Line{
  _Line([Map? row]):desc=TextEditingController(text:row?['description']?.toString()??''),qty=TextEditingController(text:row?['quantity']?.toString()??'1'),rate=TextEditingController(text:row?['rate']?.toString()??'0'),unit=row?['unit']?.toString()??'SQM';
  final TextEditingController desc,qty,rate;
  String unit;
  int? get amount=>quoteLineFils(qty.text,rate.text,unit);
  void dispose(){desc.dispose();qty.dispose();rate.dispose();}
  QuoteRow get payload=>{'description':desc.text.trim(),'quantity':qty.text.trim(),'rate':rate.text.trim(),'unit':unit};
}
class QuoteEditor extends StatefulWidget{
  const QuoteEditor({super.key,required this.companyId,required this.projectId,required this.kind,required this.defaultTerms,this.source,required this.revise,this.services=const []});
  final int companyId;
  final String projectId,kind,defaultTerms;
  final QuoteRow? source;
  final bool revise;
  final List<ServiceRow> services;
  @override
  State<QuoteEditor> createState()=>_QuoteEditorState();
}
class _QuoteEditorState extends State<QuoteEditor>{
  final client=Supabase.instance.client;
  late final String id=widget.source!=null&&!widget.revise?widget.source!['id'] as String:_quoteId();
  late final fields={for(final key in ['subject','attention','introduction','notes','terms'])key:TextEditingController(text:widget.source?[key]?.toString()??(key=='terms'?widget.defaultTerms:''))};
  late final lines=widget.source==null?<_Line>[_Line()]:[for(final item in widget.source!['lines'] as List)_Line(item as Map)];
  late String discountKind=widget.source?['discount_kind'] as String? ?? 'none';
  late final discount=TextEditingController(text:widget.source?['discount_value']?.toString()??'0');
  bool busy=false;
  String? error;
  QuoteTotals? get totals=>lines.any((l)=>l.amount==null)?null:calculateQuote(lines.map((l)=>l.amount!).toList(),discountKind,discount.text);
  @override
  void dispose(){for(final c in fields.values){c.dispose();}for(final l in lines){l.dispose();}discount.dispose();super.dispose();}
  Future<void> save() async {
    if(busy)return;
    if(totals==null||fields['subject']!.text.trim().isEmpty||fields['subject']!.text.trim().length>250||lines.any((l)=>l.desc.text.trim().isEmpty||l.desc.text.trim().length>1500)){
      setState(()=>error='Enter a subject, valid quantities, rates, descriptions and discount.');return;
    }
    final payload=<String,dynamic>{for(final e in fields.entries)e.key:e.value.text.trim(),'lines':lines.map((l)=>l.payload).toList(),'discount_kind':discountKind,'discount_value':discountKind=='none'?'0':discount.text.trim()};
    setState((){busy=true;error=null;});
    try{
      if(widget.source!=null&&!widget.revise){
        await client.from('erp_quotes').update(payload).eq('company_id',widget.companyId).eq('project_id',widget.projectId).eq('id',id).eq('version',widget.source!['version'] as int).eq('status','draft').select('id').single();
      }else{
        final exists=await client.from('erp_quotes').select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
        if(exists==null)await client.from('erp_quotes').insert({...payload,'id':id,'company_id':widget.companyId,'project_id':widget.projectId,'kind':widget.kind,if(widget.revise)'previous_id':widget.source!['id']}).select('id').single();
      }
      if(mounted)Navigator.pop(context,true);
    }catch(_){if(mounted)setState(()=>error='Save not confirmed. Retry or close and refresh; a newer version may exist.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> pickService(_Line line) async{
    final service=await showDialog<ServiceRow>(context:context,builder:(_)=>ServicePicker(services:widget.services));
    if(service==null||!mounted)return;
    setState((){
      line.desc.text=service['description'].toString();
      line.unit=service['unit'] as String;
      line.rate.text=serviceRateText(service);
      if((line.unit=='NOS'||line.unit=='L/S')&&(decimalScaled(line.qty.text,3)??0)%1000!=0){line.qty.text='1';}
    });
  }
  Widget field(TextEditingController c,String label,{bool numeric=false,int maxLines=1})=>Padding(padding:const EdgeInsets.only(top:10),child:TextField(controller:c,enabled:!busy,maxLines:maxLines,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label),onChanged:(_)=>setState((){})));
  @override
  Widget build(BuildContext context){
    final t=totals;
    return PopScope(canPop:!busy,child:AlertDialog(
      title:Text(widget.revise?'Revise quotation':widget.source==null?'New quotation':'Edit draft'),
      content:SizedBox(width:800,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        if(widget.revise)const Text('The original version will be retained. A revision number is assigned on issue.'),
        field(fields['subject']!,'Subject'),
        field(fields['attention']!,'Kind attention'),
        field(fields['introduction']!,'Introduction',maxLines:3),
        const SizedBox(height:16),
        for(var i=0;i<lines.length;i++)Card(key:ObjectKey(lines[i]),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[Expanded(child:Text('Item ${i+1}')),IconButton(onPressed:busy||lines.length==1?null:(){setState((){lines.removeAt(i).dispose();});},icon:const Icon(Icons.delete_outline))]),
          if(widget.services.isNotEmpty)Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:busy?null:()=>pickService(lines[i]),icon:const Icon(Icons.list_alt),label:const Text('Choose saved service'))),
          field(lines[i].desc,'Description',maxLines:3),
          Wrap(spacing:12,runSpacing:8,children:[
            SizedBox(width:116,child:field(lines[i].qty,'Quantity',numeric:true)),
            SizedBox(width:110,child:DropdownButton<String>(isExpanded:true,value:lines[i].unit,items:const ['SQM','RM','NOS','L/S'].map((u)=>DropdownMenuItem(value:u,child:Text(u))).toList(),onChanged:busy?null:(v)=>setState(()=>lines[i].unit=v!))),
            SizedBox(width:130,child:field(lines[i].rate,'Rate AED',numeric:true)),
          ]),
          Text('Amount: ${lines[i].amount==null?'Invalid':'AED ${quoteMoney(lines[i].amount!)}'}'),
        ]))),
        OutlinedButton.icon(onPressed:busy||lines.length>=200?null:()=>setState(()=>lines.add(_Line())),icon:const Icon(Icons.add),label:const Text('Add item')),
        const SizedBox(height:12),
        DropdownButtonFormField<String>(value:discountKind,decoration:const InputDecoration(labelText:'Discount'),items:const [
          DropdownMenuItem(value:'none',child:Text('No discount')),DropdownMenuItem(value:'amount',child:Text('Fixed amount')),DropdownMenuItem(value:'percent',child:Text('Percentage')),
        ],onChanged:busy?null:(v)=>setState(()=>discountKind=v!)),
        if(discountKind!='none')field(discount,discountKind=='amount'?'Discount AED':'Discount %',numeric:true),
        field(fields['notes']!,'Notes',maxLines:3),
        field(fields['terms']!,'Terms & conditions',maxLines:4),
        const SizedBox(height:16),
        if(t==null)const Text('Invalid calculation',style:TextStyle(color:Colors.red))
        else ...[
          for(final pair in [('Subtotal',t.subtotal),('Discount',t.discount),('Taxable amount',t.net),('VAT (5%)',t.vat),('Total AED',t.total)])
            Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Row(children:[Expanded(child:Text(pair.$1)),Text(quoteMoney(pair.$2),style:const TextStyle(fontWeight:FontWeight.bold))])),
          Text(amountWords(t.total)),
        ],
        if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
      ]))),
      actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:busy?null:save,child:Text(busy?'Saving…':'Save draft'))],
    ));
  }
}

class VariationLpoEditor extends StatefulWidget{
  const VariationLpoEditor({super.key,required this.initialValue});
  final String initialValue;
  @override
  State<VariationLpoEditor> createState()=>_VariationLpoEditorState();
}
class _VariationLpoEditorState extends State<VariationLpoEditor>{
  late final controller=TextEditingController(text:widget.initialValue);
  @override
  void dispose(){controller.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>AlertDialog(
    title:const Text('Variation LPO'),
    content:TextField(controller:controller,maxLength:200,decoration:const InputDecoration(labelText:'LPO number',helperText:'Leave blank if not received.')),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,controller.text.trim()),child:const Text('Save'))],
  );
}
