import 'dart:math';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'invoice_pdf.dart';
import 'payment_pdf.dart';
import 'correction_editor.dart';
import 'erp_theme.dart';
import 'document_editor_shell.dart';
import 'document_register.dart';

typedef InvoiceRow=Map<String,dynamic>;
int _fils(Object? v)=>(v as num?)?.toInt()??0;
String _id(){
  final r=Random.secure();
  final b=List<int>.generate(16,(_)=>r.nextInt(256));
  b[6]=(b[6]&15)|64;b[8]=(b[8]&63)|128;
  final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
  return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
}
String _today(){
  final d=DateTime.now().toUtc().add(const Duration(hours:4));
  return '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
}
String invoiceLabel(String kind)=>kind=='tax_invoice'?'Tax invoice':'Invoice';
const billingModes={'full':'Full remaining value','installment':'Installment percentage','items':'Item-wise work percentage'};
List<InvoiceRow> effectiveQuotes(List<InvoiceRow> rows){
  final latest=<String,InvoiceRow>{};
  for(final r in rows.where((r)=>r['status']=='approved')){
    final key=r['family_id'] as String;
    if(!latest.containsKey(key)||_fils(r['revision'])>_fils(latest[key]!['revision']))latest[key]=r;
  }
  return latest.values.toList();
}
Future<List<InvoiceRow>> _projectRows(String table,int companyId,String projectId) async {
  final result=<InvoiceRow>[];
  final client=Supabase.instance.client;
  for(var offset=0;;offset+=200){
    final page=await client.from(table).select().eq('company_id',companyId).eq('project_id',projectId).order('created_at',ascending:false).order('id').range(offset,offset+199);
    result.addAll(page);
    if(page.length<200)break;
  }
  return result;
}
Future<bool> openInvoiceEditor(BuildContext context,{required int companyId,required String projectId,required String kind,required InvoiceRow quote,InvoiceRow? draft,String projectLabel='',String customerLabel=''}) async {
  final history=await _projectRows('erp_invoices',companyId,projectId);
  final credits=await _projectRows('erp_invoice_credits',companyId,projectId);
  final credited=credits.map((r)=>r['invoice_id']).toSet();
  if(!context.mounted)return false;
  return await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog:true,builder:(_)=>InvoiceEditor(
    companyId:companyId,projectId:projectId,kind:kind,quote:quote,draft:draft,projectLabel:projectLabel,customerLabel:customerLabel,
    history:history.where((r)=>r['quote_id']==quote['id']&&r['status']=='issued'&&!credited.contains(r['id'])).toList(),
  )))??false;
}

class InvoicesWorkspace extends StatefulWidget {
  const InvoicesWorkspace({super.key,required this.companyId,required this.projectId,required this.kind,this.projectLabel='',this.customerLabel=''});
  final int companyId;
  final String projectId,kind,projectLabel,customerLabel;
  @override
  State<InvoicesWorkspace> createState()=>_InvoicesWorkspaceState();
}
class _InvoicesWorkspaceState extends State<InvoicesWorkspace>{
  final client=Supabase.instance.client;
  List<InvoiceRow> rows=[],quotes=[],credits=[];
  bool loading=true,busy=false,ready=false;
  final search=TextEditingController();
  String statusFilter='all';
  @override
  void dispose(){search.dispose();super.dispose();}
  String? message;
  bool failed=false;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    if(!mounted)return;
    setState((){loading=true;ready=false;});
    try{
      final data=await Future.wait([_projectRows('erp_invoices',widget.companyId,widget.projectId),_projectRows('erp_quotes',widget.companyId,widget.projectId),_projectRows('erp_invoice_credits',widget.companyId,widget.projectId)]);
      if(!mounted)return;
      setState((){rows=data[0];quotes=data[1];credits=data[2];loading=false;ready=true;});
    }catch(_){if(mounted)setState((){loading=false;failed=true;message='Could not load invoice records.';});}
  }
  Future<void> edit({InvoiceRow? row}) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      InvoiceRow? quote;
      if(row!=null){
        for(final q in quotes){if(q['id']==row['quote_id'])quote=q;}
      }else{
        final candidates=effectiveQuotes(quotes).where((q){
          final billed=rows.where((r)=>r['family_id']==q['family_id']&&r['status']=='issued'&&!credits.any((c)=>c['invoice_id']==r['id'])).fold<int>(0,(s,r)=>s+_fils(r['net_fils']));
          return billed<_fils(q['net_fils']);
        }).toList();
        if(candidates.isEmpty){setState((){failed=true;message='No approved quotation with remaining billable value.';});return;}
        quote=await showDialog<InvoiceRow>(context:context,builder:(context)=>SimpleDialog(
          title:const Text('Select approved quotation or variation'),
          children:[for(final q in candidates)SimpleDialogOption(onPressed:()=>Navigator.pop(context,q),child:Text('${q['quote_number']} · ${q['subject']}'))],
        ));
      }
      if(!mounted||quote==null)return;
      if(await openInvoiceEditor(context,companyId:widget.companyId,projectId:widget.projectId,kind:widget.kind,quote:quote,draft:row,projectLabel:widget.projectLabel,customerLabel:widget.customerLabel)&&mounted)await load();
    }catch(_){if(mounted)setState((){failed=true;message='Could not open invoice editor.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> issue(InvoiceRow row) async{
    if(busy)return;
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:Text('Issue ${invoiceLabel(widget.kind).toLowerCase()}?'),
      content:Text('Total AED ${quoteMoney(_fils(row['total_fils']))}. A permanent number will be assigned and the document locked.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Issue'))],
    ));
    if(ok!=true||!mounted)return;
    setState((){busy=true;message=null;});
    try{
      await client.from('erp_invoices').update({'status':'issued'}).eq('company_id',widget.companyId).eq('project_id',widget.projectId).eq('id',row['id'] as String).eq('version',row['version'] as int).select('id').single();
      if(mounted)setState((){failed=false;message='Invoice issued.';});
    }on PostgrestException catch(e){if(mounted)setState((){failed=true;message=e.message;});}
    catch(_){if(mounted)setState((){failed=true;message='Issue not confirmed. Refresh before retrying.';});}
    finally{if(mounted){await load();if(mounted)setState(()=>busy=false);}}
  }
  Future<void> pdf(InvoiceRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{await saveInvoicePdf(row);}
    catch(_){if(mounted)setState((){failed=true;message='PDF export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> correctInvoice(InvoiceRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      final saved=await openCorrectionEditor(context,companyId:widget.companyId,kind:'credit',original:row);
      if(saved&&mounted){await load();if(mounted)setState((){failed=false;message='Full credit recorded.';});}
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> creditPdf(InvoiceRow row) async{
    if(busy)return;
    setState(()=>busy=true);
    try{await saveInvoiceCreditPdf(row);}
    catch(_){if(mounted)setState((){failed=true;message='Credit PDF export failed.';});}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget invoiceCard(InvoiceRow row){
    final draft=row['status']=='draft';
    final credit=credits.where((c)=>c['invoice_id']==row['id']).firstOrNull;
    return Card(child:ExpansionTile(
      key:PageStorageKey('invoice-${row['id']}'),
      title:Text('${row['invoice_number']??'Draft'} · ${row['subject']}',style:Theme.of(context).textTheme.titleMedium),
      subtitle:Text('${row['quote_number']} · ${credit!=null?'fully credited':row['status']} · AED ${quoteMoney(_fils(row['total_fils']))}'),
      childrenPadding:const EdgeInsets.all(20),
      children:[
        if(credit!=null)Text('Full credit: ${credit['credit_number']} · ${credit['reason']}'),
        for(final item in row['lines'] as List)
          ListTile(contentPadding:EdgeInsets.zero,title:Text(item['description'].toString()),subtitle:Text(
            '${item['quantity']} ${item['unit']} × AED ${item['rate']}\n'
            'Previous work: ${item['previous_work_percent']??'—'}% · Current: ${item['work_percent']??'—'}%\n'
            'Previously billed AED ${quoteMoney(_fils(item['previous_billed_fils']))} · Remaining AED ${quoteMoney(_fils(item['remaining_fils']))}'
            '${item['billing_mode']=='display'?' · Informational only':''}'),
            trailing:Text(quoteMoney(_fils(item['charge_fils'])))),
        Align(alignment:Alignment.centerRight,child:Text('Net AED ${quoteMoney(_fils(row['net_fils']))} · VAT AED ${quoteMoney(_fils(row['vat_fils']))}')),
        const SizedBox(height:8),
        Wrap(spacing:8,runSpacing:8,children:[
          if(draft)...[
            OutlinedButton(onPressed:busy?null:()=>edit(row:row),child:const Text('Edit / refresh calculation')),
            FilledButton(onPressed:busy?null:()=>issue(row),child:const Text('Issue')),
          ]else ...[
            OutlinedButton.icon(onPressed:busy?null:()=>pdf(row),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Original PDF')),
            if(credit==null)OutlinedButton(onPressed:busy?null:()=>correctInvoice(row),child:const Text('Full credit'))
            else OutlinedButton.icon(onPressed:busy?null:()=>creditPdf(credit),icon:const Icon(Icons.picture_as_pdf_outlined),label:Text(credit['credit_number'].toString())),
          ],
        ]),
      ],
    ));
  }
  @override
  Widget build(BuildContext context){
    if(loading)return const Center(child:Padding(padding:EdgeInsets.all(24),child:CircularProgressIndicator()));
    if(!ready)return EditorPanel(title:'Invoice register unavailable',child:Column(children:[Text(message??'Could not load invoices.'),OutlinedButton(onPressed:load,child:const Text('Retry'))]));
    final all=rows.where((r)=>r['kind']==widget.kind).toList();
    final visible=filterDocuments(all,search.text,statusFilter,searchable:(r)=>'${r['invoice_number']??''} ${r['quote_number']??''} ${r['subject']}',state:(r)=>credits.any((c)=>c['invoice_id']==r['id'])?'credited':r['status'].toString());
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      DocumentRegisterToolbar(title:'${invoiceLabel(widget.kind)} register',description:'Review drafts, issued invoices and credited documents.',createLabel:'New ${invoiceLabel(widget.kind).toLowerCase()}',total:all.length,visible:visible.length,search:search,status:statusFilter,statuses:const {'all':'All documents','draft':'Draft','issued':'Issued','credited':'Fully credited'},onSearch:(_)=>setState((){}),onStatus:(v)=>setState(()=>statusFilter=v),onRefresh:load,onCreate:()=>edit(),disabled:busy),
      if(message!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800))),
      if(busy)const LinearProgressIndicator(),
      const SizedBox(height:16),
      if(visible.isEmpty)EditorPanel(title:all.isEmpty?'No invoices yet':'No matching invoices',child:Text(all.isEmpty?'Create an invoice from an approved quotation or variation.':'Try another search or status filter.'))
      else for(final row in visible)invoiceCard(row),
    ]);
  }
}

class _BillingItem{
  _BillingItem(this.line,this.prior,this.lastWork,Map? saved):mode=saved?['mode']?.toString()??'apply',
    work=TextEditingController(text:saved?['work_percent']?.toString()??lastWork?.toString()??'0'),
    manual=TextEditingController(text:saved==null?'0':(_fils(saved['charge_fils'])/100).toStringAsFixed(2));
  final Map line;
  final int prior;
  final num? lastWork;
  String mode;
  final TextEditingController work,manual;
  int get contract=>_fils(line['net_fils']);
  int? get percent=>decimalScaled(work.text,2);
  int? get charge{
    final p=percent;
    if(p==null||p<0||p>10000)return null;
    if(mode=='display')return decimalScaled(manual.text,2);
    return max(0,roundRatio(BigInt.from(contract)*BigInt.from(p),BigInt.from(10000))-prior);
  }
  Map<String,dynamic> get input=>{'line_no':line['line_no'],'mode':mode,'work_percent':work.text.trim(),if(mode=='display')'charge_fils':charge};
  void dispose(){work.dispose();manual.dispose();}
}
typedef InvoiceDraftSaver=Future<void> Function(String id,InvoiceRow payload);
class InvoiceEditor extends StatefulWidget{
  const InvoiceEditor({super.key,required this.companyId,required this.projectId,required this.kind,required this.quote,required this.history,this.draft,this.projectLabel='',this.customerLabel='',this.draftSaver});
  final int companyId;
  final String projectId,kind;
  final InvoiceRow quote;
  final List<InvoiceRow> history;
  final InvoiceRow? draft;
  final String projectLabel,customerLabel;
  final InvoiceDraftSaver? draftSaver;
  @override
  State<InvoiceEditor> createState()=>_InvoiceEditorState();
}
class _InvoiceEditorState extends State<InvoiceEditor>{
  late final id=widget.draft?['id'] as String? ?? _id();
  late final subject=TextEditingController(text:widget.draft?['subject']?.toString()??widget.quote['subject'].toString());
  late final notes=TextEditingController(text:widget.draft?['notes']?.toString()??'');
  late final percent=TextEditingController(text:widget.draft?['installment_percent']?.toString()??'30');
  late String supplyDate=widget.draft?['supply_date']?.toString()??_today();
  late String mode=widget.draft?['billing_mode']?.toString()??'full';
  late final List<_BillingItem> items=_makeItems();
  bool busy=false,closing=false;
  String? error;
  late final String initialPayload;
  InvoiceRow get payload=>{'billing_mode':mode,'installment_percent':mode=='installment'?percent.text.trim():'0','subject':subject.text.trim(),'notes':notes.text.trim(),'supply_date':supplyDate,'inputs':mode=='items'?items.map((i)=>i.input).toList():[]};
  bool get dirty=>jsonEncode(payload)!=initialPayload;
  @override
  void initState(){super.initState();initialPayload=jsonEncode(payload);}
  List<_BillingItem> _makeItems(){
    final result=<_BillingItem>[];
    final history=[...widget.history]..sort((a,b){final date=(b['issued_at'] as String).compareTo(a['issued_at'] as String);return date!=0?date:b['id'].toString().compareTo(a['id'].toString());});
    for(final line in widget.quote['lines'] as List){
      var prior=0;
      num? work;
      Map? saved;
      for(final r in history){
        for(final l in r['lines'] as List){
          if(l['line_no']==line['line_no']){
            prior+=_fils(l['charge_fils']);
            work??=l['work_percent'] as num?;
          }
        }
      }
      for(final input in (widget.draft?['inputs'] as List? ?? [])){
        if(input['line_no']==line['line_no'])saved=input as Map;
      }
      result.add(_BillingItem(line as Map,prior,work,saved));
    }
    return result;
  }
  int get priorNet=>widget.history.fold(0,(s,r)=>s+_fils(r['net_fils']));
  List<int>? get previewCharges{
    final pct=decimalScaled(percent.text,2);
    var total=0,cumulative=0;
    final charges=<int>[];
    for(final item in items){
      int? charge;
      if(mode=='full'){
        charge=item.contract-item.prior;
      }else if(mode=='installment'){
        if(pct==null||pct<=0||pct>10000)return null;
        cumulative+=item.contract;
        charge=roundRatio(BigInt.from(cumulative)*BigInt.from(pct),BigInt.from(10000))-total;
      }else{charge=item.charge;}
      if(charge==null||charge<0||charge+item.prior>item.contract)return null;
      total+=charge;charges.add(charge);
    }
    return charges;
  }
  int? get previewNet=>previewCharges?.fold<int>(0,(s,c)=>s+c);
  int? get previewVat=>previewCharges?.fold<int>(0,(s,c)=>s+roundRatio(BigInt.from(c)*BigInt.from(5),BigInt.from(100)));
  @override
  void dispose(){subject.dispose();notes.dispose();percent.dispose();for(final i in items){i.dispose();}super.dispose();}
  Future<void> save() async{
    final preview=previewNet;
    if(busy||closing)return;
    if(preview==null||preview<=0||subject.text.trim().isEmpty||subject.text.trim().length>250){setState(()=>error='Enter a valid positive invoice amount within remaining contract value.');return;}
    setState((){busy=true;error=null;});
    final values=payload;
    try{
      if(widget.draftSaver!=null){
        await widget.draftSaver!(id,values);
      }else{
        final client=Supabase.instance.client;
        if(widget.draft!=null){
          await client.from('erp_invoices').update(values).eq('company_id',widget.companyId).eq('project_id',widget.projectId).eq('id',id).eq('version',widget.draft!['version'] as int).eq('status','draft').select('id').single();
        }else{
          final exists=await client.from('erp_invoices').select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
          if(exists==null)await client.from('erp_invoices').insert({...values,'id':id,'company_id':widget.companyId,'project_id':widget.projectId,'quote_id':widget.quote['id'],'kind':widget.kind}).select('id').single();
        }
      }
      if(mounted)Navigator.pop(context,true);
    }on PostgrestException catch(e){if(mounted)setState(()=>error=e.message);}
    catch(_){if(mounted)setState(()=>error='Save not confirmed. Retry or refresh the invoice list.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(TextEditingController controller,String label,{bool numeric=false,int maxLines=1,Key? key})=>TextField(
    key:key,controller:controller,enabled:!busy,maxLines:maxLines,
    keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
    decoration:InputDecoration(labelText:label,alignLabelWithHint:maxLines>1),onChanged:(_)=>setState((){}),
  );
  Future<void> date() async{
    final now=DateTime.parse(supplyDate);
    final d=await showDatePicker(context:context,initialDate:now,firstDate:DateTime(2000),lastDate:DateTime(2099,12,31));
    if(d!=null&&mounted)setState(()=>supplyDate=d.toIso8601String().split('T').first);
  }
  Future<void> cancel() async{
    if(busy||closing)return;
    if(!dirty){Navigator.pop(context,false);return;}
    setState(()=>closing=true);
    final discard=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Discard unsaved changes?'),
      content:const Text('Your changes to this invoice draft have not been saved.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Keep editing')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Discard'))],
    ));
    if(!mounted)return;
    setState(()=>closing=false);
    if(discard==true)Navigator.pop(context,false);
  }
  Widget info(String label,String value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
    Text(label,style:const TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:ErpStyle.muted)),
    const SizedBox(height:6),Text(value,style:const TextStyle(fontSize:15,fontWeight:FontWeight.w700)),
  ]);
  String money(int value)=>'AED ${quoteMoney(value)}';
  Widget details()=>EditorPanel(title:'Invoice details',description:'Billing is linked to the approved quotation or variation.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(spacing:24,runSpacing:16,children:[
      info('QUOTATION',widget.quote['quote_number'].toString()),
      if(widget.projectLabel.isNotEmpty)info('PROJECT',widget.projectLabel),
      if(widget.customerLabel.isNotEmpty)info('CUSTOMER',widget.customerLabel),
    ]),
    const SizedBox(height:18),
    field(subject,'Subject / billing stage *',key:const ValueKey('invoice-subject')),
    const SizedBox(height:16),
    Align(alignment:Alignment.centerLeft,child:OutlinedButton.icon(onPressed:busy?null:date,icon:const Icon(Icons.calendar_today_outlined,size:18),label:Text('Supply date: $supplyDate'))),
  ]));
  Widget methodCard(String key,String label,String detail,IconData icon)=>Material(
    color:mode==key?const Color(0xFFF5EAED):Colors.white,borderRadius:BorderRadius.circular(12),
    child:InkWell(borderRadius:BorderRadius.circular(12),onTap:busy?null:()=>setState(()=>mode=key),child:Container(
      padding:const EdgeInsets.all(16),
      decoration:BoxDecoration(border:Border.all(color:mode==key?ErpStyle.brand:ErpStyle.line,width:mode==key?1.5:1),borderRadius:BorderRadius.circular(12)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Icon(icon,color:ErpStyle.brand),const Spacer(),Icon(mode==key?Icons.radio_button_checked:Icons.radio_button_unchecked,color:mode==key?ErpStyle.brand:ErpStyle.muted,size:20)]),
        const SizedBox(height:12),Text(label,style:const TextStyle(fontWeight:FontWeight.w700)),
        const SizedBox(height:6),Text(detail,style:Theme.of(context).textTheme.bodySmall),
      ]),
    )),
  );
  Widget methods()=>EditorPanel(title:'Billing method',description:'Choose how to calculate this invoice. All amounts below exclude VAT unless stated.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    LayoutBuilder(builder:(context,c){
      final columns=c.maxWidth>=720?3:c.maxWidth>=420?2:1;
      final width=(c.maxWidth-12*(columns-1))/columns;
      return Wrap(spacing:12,runSpacing:12,children:[
        SizedBox(width:width,child:methodCard('full','Full remaining value','Bill the remaining contract value not yet invoiced.',Icons.done_all)),
        SizedBox(width:width,child:methodCard('installment','Installment percentage','Bill a percentage of the original approved value now.',Icons.percent)),
        SizedBox(width:width,child:methodCard('items','Item-wise work percentage','Record cumulative completion and choose how much to charge.',Icons.format_list_numbered)),
      ]);
    }),
    if(mode=='installment')...[
      const SizedBox(height:18),
      SizedBox(width:300,child:field(percent,'Percentage to bill now (%)',numeric:true,key:const ValueKey('invoice-installment'))),
      const SizedBox(height:8),
      const Text('For example, 30 bills 30% of the original contract, not 30% of the remaining amount.'),
    ],
  ]));
  Widget itemMode(_BillingItem item)=>InputDecorator(
    decoration:const InputDecoration(labelText:'Percentage usage'),
    child:DropdownButtonHideUnderline(child:DropdownButton<String>(
      value:item.mode,isDense:true,isExpanded:true,
      items:const [DropdownMenuItem(value:'apply',child:Text('Apply to amount')),DropdownMenuItem(value:'display',child:Text('Display only'))],
      onChanged:busy?null:(v)=>setState(()=>item.mode=v!),
    )),
  );
  Widget itemRow(int index,List<int>? charges){
    final item=items[index],charge=charges?[index];
    return Container(key:ObjectKey(item),padding:const EdgeInsets.symmetric(vertical:18),decoration:const BoxDecoration(border:Border(bottom:BorderSide(color:ErpStyle.line))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(width:30,height:30,alignment:Alignment.center,decoration:BoxDecoration(color:const Color(0xFFF1F0F3),borderRadius:BorderRadius.circular(8)),child:Text('${index+1}',style:const TextStyle(fontWeight:FontWeight.w700))),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(item.line['description'].toString(),style:const TextStyle(fontWeight:FontWeight.w700,fontSize:15)),
          const SizedBox(height:6),Text('${item.line['quantity']} ${item.line['unit']} × AED ${item.line['rate']}',style:Theme.of(context).textTheme.bodySmall),
        ])),
      ]),
      const SizedBox(height:16),
      Wrap(spacing:24,runSpacing:14,children:[
        info('CONTRACT NET',money(item.contract)),info('PREVIOUSLY BILLED',money(item.prior)),
        info('REMAINING BEFORE BILLING',money(item.contract-item.prior)),
        if(mode=='items')info('PREVIOUS WORK COMPLETION',item.lastWork==null?'Not reported':'${item.lastWork}%'),
      ]),
      if(mode=='items')...[
        const SizedBox(height:18),
        LayoutBuilder(builder:(context,c){
          final progress=field(item.work,'Current cumulative work %',numeric:true,key:ValueKey('invoice-work-$index'));
          final usage=itemMode(item);
          final manual=field(item.manual,'Charge AED (excl. VAT)',numeric:true,key:ValueKey('invoice-manual-$index'));
          if(c.maxWidth<660){
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              progress,const SizedBox(height:12),usage,
              if(item.mode=='display')...[const SizedBox(height:12),manual],
            ]);
          }
          return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(child:progress),const SizedBox(width:12),Expanded(child:usage),
            if(item.mode=='display')...[const SizedBox(width:12),Expanded(child:manual)],
          ]);
        }),
        const SizedBox(height:8),Text(item.mode=='display'?'Progress is printed for information. The entered charge is billed.':'Cumulative completion value minus previously billed amount.',style:Theme.of(context).textTheme.bodySmall),
      ],
      const SizedBox(height:14),
      Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:const Color(0xFFF5EAED),borderRadius:BorderRadius.circular(9)),child:Wrap(alignment:WrapAlignment.spaceBetween,spacing:16,runSpacing:8,children:[
        info('CHARGE NOW',charge==null?'Check values':money(charge)),
        info('REMAINING AFTER THIS INVOICE',charge==null?'—':money(item.contract-item.prior-charge)),
      ])),
    ]));
  }
  Widget lineItems(){
    final charges=previewCharges;
    return EditorPanel(title:'Billing items',description:mode=='items'?'Enter total work completed to date, not only the increase since the previous invoice. Choose Apply to amount or Display only for each item.':'Review the original quotation items and the amount billed in this draft.',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(var i=0;i<items.length;i++)itemRow(i,charges),
    ]));
  }
  Widget totalLine(String name,int value)=>Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Expanded(child:Text(name)),const SizedBox(width:8),Flexible(child:Text(money(value),textAlign:TextAlign.right,style:const TextStyle(fontWeight:FontWeight.w700))),
  ]));
  Widget summary(){
    final net=previewNet,vat=previewVat,contract=_fils(widget.quote['net_fils']);
    return EditorPanel(title:'Invoice summary',description:'Live estimate · AED',child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      totalLine('Approved value (net)',contract),totalLine('Previously billed (net)',priorNet),totalLine('Remaining before invoice',contract-priorNet),
      const SizedBox(height:16),const Divider(),const SizedBox(height:8),
      if(net==null||vat==null||net<=0)const Text('Enter a positive invoice amount within the remaining contract value.',style:TextStyle(color:Colors.red))
      else...[
        totalLine('Current invoice net',net),totalLine('VAT (5%)',vat),totalLine('Remaining after invoice',contract-priorNet-net),
        const SizedBox(height:12),
        Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:const Color(0xFFF5EAED),borderRadius:BorderRadius.circular(12)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('TOTAL INCLUDING VAT',style:TextStyle(fontSize:11,fontWeight:FontWeight.w700,color:ErpStyle.brand)),
          const SizedBox(height:8),Text(money(net+vat),key:const ValueKey('invoice-total'),style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900,color:ErpStyle.brand)),
          const SizedBox(height:8),Text(amountWords(net+vat),style:const TextStyle(fontSize:12,color:ErpStyle.muted)),
        ])),
      ],
      const SizedBox(height:16),const Text('Review the server-calculated saved draft before issuing. A draft does not consume an invoice number.',style:TextStyle(fontSize:12,color:ErpStyle.muted)),
    ]));
  }
  Future<void> review() async{
    final charges=previewCharges,net=previewNet,vat=previewVat;
    if(busy)return;
    if(charges==null||net==null||vat==null||net<=0||subject.text.trim().isEmpty||subject.text.trim().length>250){
      setState(()=>error='Enter a valid positive invoice amount and subject.');return;
    }
    await showDialog<void>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Invoice draft review'),
      content:SizedBox(width:720,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        const Text('UNISSUED · Review only',style:TextStyle(color:ErpStyle.muted,fontWeight:FontWeight.w700)),
        const SizedBox(height:16),Text(subject.text,style:Theme.of(context).textTheme.titleLarge),
        Text('Quotation: ${widget.quote['quote_number']}'),Text('Supply date: $supplyDate'),
        const SizedBox(height:12),
        for(var i=0;i<items.length;i++)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(items[i].line['description'].toString(),style:const TextStyle(fontWeight:FontWeight.w700)),
          if(mode=='items')Text('Work completed: ${items[i].work.text}% · ${items[i].mode=='display'?'Informational only':'Applied to amount'}'),
          Text('Charge now: ${money(charges[i])}'),
        ])),
        const Divider(),totalLine('Net',net),totalLine('VAT (5%)',vat),totalLine('Total',net+vat),
        if(notes.text.trim().isNotEmpty)...[const SizedBox(height:12),Text(notes.text)],
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Back to editing'))],
    ));
  }
  @override
  Widget build(BuildContext context)=>PopScope(
    canPop:false,onPopInvokedWithResult:(didPop,result){if(!didPop)cancel();},
    child:DocumentEditorShell(
      title:'${widget.draft==null?'New':'Edit'} ${invoiceLabel(widget.kind).toLowerCase()}',
      subtitle:'Quotation ${widget.quote['quote_number']}',
      busy:busy,dirty:dirty,onCancel:cancel,onReview:review,onSave:save,error:error,
      main:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        details(),const SizedBox(height:20),methods(),const SizedBox(height:20),lineItems(),const SizedBox(height:20),
        EditorPanel(title:'Notes',description:'Optional information for the customer.',child:field(notes,'Notes',maxLines:4)),
      ]),
      summary:summary(),
    ),
  );
}
