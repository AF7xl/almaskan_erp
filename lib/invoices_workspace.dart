import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'quote_math.dart';
import 'invoice_pdf.dart';
import 'payment_pdf.dart';
import 'correction_editor.dart';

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
Future<bool> openInvoiceEditor(BuildContext context,{required int companyId,required String projectId,required String kind,required InvoiceRow quote,InvoiceRow? draft}) async {
  final history=await _projectRows('erp_invoices',companyId,projectId);
  final credits=await _projectRows('erp_invoice_credits',companyId,projectId);
  final credited=credits.map((r)=>r['invoice_id']).toSet();
  if(!context.mounted)return false;
  return await showDialog<bool>(context:context,barrierDismissible:false,builder:(_)=>InvoiceEditor(
    companyId:companyId,projectId:projectId,kind:kind,quote:quote,draft:draft,
    history:history.where((r)=>r['quote_id']==quote['id']&&r['status']=='issued'&&!credited.contains(r['id'])).toList(),
  ))??false;
}

class InvoicesWorkspace extends StatefulWidget {
  const InvoicesWorkspace({super.key,required this.companyId,required this.projectId,required this.kind});
  final int companyId;
  final String projectId,kind;
  @override
  State<InvoicesWorkspace> createState()=>_InvoicesWorkspaceState();
}
class _InvoicesWorkspaceState extends State<InvoicesWorkspace>{
  final client=Supabase.instance.client;
  List<InvoiceRow> rows=[],quotes=[],credits=[];
  bool loading=true,busy=false;
  String? message;
  bool failed=false;
  @override
  void initState(){super.initState();load();}
  Future<void> load() async{
    if(!mounted)return;
    setState(()=>loading=true);
    try{
      final data=await Future.wait([_projectRows('erp_invoices',widget.companyId,widget.projectId),_projectRows('erp_quotes',widget.companyId,widget.projectId),_projectRows('erp_invoice_credits',widget.companyId,widget.projectId)]);
      if(!mounted)return;
      setState((){rows=data[0];quotes=data[1];credits=data[2];loading=false;});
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
      if(await openInvoiceEditor(context,companyId:widget.companyId,projectId:widget.projectId,kind:widget.kind,quote:quote,draft:row)&&mounted)await load();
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
      title:Text('${row['invoice_number']??'Draft'} · ${row['subject']}'),
      subtitle:Text('${row['quote_number']} · ${credit!=null?'fully credited':row['status']} · AED ${quoteMoney(_fils(row['total_fils']))}'),
      childrenPadding:const EdgeInsets.all(16),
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
    final visible=rows.where((r)=>r['kind']==widget.kind).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,children:[
        Text('${visible.length} documents',style:Theme.of(context).textTheme.titleMedium),
        FilledButton.icon(onPressed:busy||loading?null:()=>edit(),icon:const Icon(Icons.add),label:Text('New ${invoiceLabel(widget.kind).toLowerCase()}')),
        IconButton(onPressed:busy||loading?null:load,icon:const Icon(Icons.refresh)),
      ]),
      if(message!=null)Text(message!,style:TextStyle(color:failed?Colors.red.shade800:Colors.green.shade800)),
      if(loading||busy)const LinearProgressIndicator(),
      if(!loading&&visible.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('No invoices yet.')),
      for(final row in visible)invoiceCard(row),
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
class InvoiceEditor extends StatefulWidget{
  const InvoiceEditor({super.key,required this.companyId,required this.projectId,required this.kind,required this.quote,required this.history,this.draft});
  final int companyId;
  final String projectId,kind;
  final InvoiceRow quote;
  final List<InvoiceRow> history;
  final InvoiceRow? draft;
  @override
  State<InvoiceEditor> createState()=>_InvoiceEditorState();
}
class _InvoiceEditorState extends State<InvoiceEditor>{
  final client=Supabase.instance.client;
  late final id=widget.draft?['id'] as String? ?? _id();
  late final subject=TextEditingController(text:widget.draft?['subject']?.toString()??widget.quote['subject'].toString());
  late final notes=TextEditingController(text:widget.draft?['notes']?.toString()??'');
  late final percent=TextEditingController(text:widget.draft?['installment_percent']?.toString()??'30');
  late String supplyDate=widget.draft?['supply_date']?.toString()??_today();
  late String mode=widget.draft?['billing_mode']?.toString()??'full';
  late final List<_BillingItem> items=_makeItems();
  bool busy=false;
  String? error;
  List<_BillingItem> _makeItems(){
    final result=<_BillingItem>[];
    final history=[...widget.history]..sort((a,b)=>(b['issued_at'] as String).compareTo(a['issued_at'] as String));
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
    if(busy)return;
    if(preview==null||preview<=0||subject.text.trim().isEmpty||subject.text.trim().length>250){setState(()=>error='Enter a valid positive invoice amount within remaining contract value.');return;}
    setState((){busy=true;error=null;});
    final payload=<String,dynamic>{'billing_mode':mode,'installment_percent':mode=='installment'?percent.text.trim():'0',
      'subject':subject.text.trim(),'notes':notes.text.trim(),'supply_date':supplyDate,
      'inputs':mode=='items'?items.map((i)=>i.input).toList():[]};
    try{
      if(widget.draft!=null){
        await client.from('erp_invoices').update(payload).eq('company_id',widget.companyId).eq('project_id',widget.projectId).eq('id',id).eq('version',widget.draft!['version'] as int).eq('status','draft').select('id').single();
      }else{
        final exists=await client.from('erp_invoices').select('id').eq('company_id',widget.companyId).eq('id',id).maybeSingle();
        if(exists==null)await client.from('erp_invoices').insert({...payload,'id':id,'company_id':widget.companyId,'project_id':widget.projectId,'quote_id':widget.quote['id'],'kind':widget.kind}).select('id').single();
      }
      if(mounted)Navigator.pop(context,true);
    }on PostgrestException catch(e){if(mounted)setState(()=>error=e.message);}
    catch(_){if(mounted)setState(()=>error='Save not confirmed. Retry or refresh the invoice list.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Widget field(TextEditingController controller,String label,{bool numeric=false})=>Padding(padding:const EdgeInsets.only(top:10),child:TextField(controller:controller,enabled:!busy,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,decoration:InputDecoration(labelText:label),onChanged:(_)=>setState((){})));
  Future<void> date() async{
    final now=DateTime.parse(supplyDate);
    final d=await showDatePicker(context:context,initialDate:now,firstDate:DateTime(2000),lastDate:DateTime(2099,12,31));
    if(d!=null&&mounted)setState(()=>supplyDate=d.toIso8601String().split('T').first);
  }
  @override
  Widget build(BuildContext context){
    final net=previewNet;
    final vat=previewVat;
    return PopScope(canPop:!busy,child:AlertDialog(
      title:Text('${widget.draft==null?'New':'Edit'} ${invoiceLabel(widget.kind).toLowerCase()}'),
      content:SizedBox(width:760,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        Text('Quotation: ${widget.quote['quote_number']} · ${widget.quote['subject']}'),
        Text('Approved net AED ${quoteMoney(_fils(widget.quote['net_fils']))} · Billed AED ${quoteMoney(priorNet)}'),
        field(subject,'Subject / billing stage'),
        field(notes,'Notes'),
        OutlinedButton.icon(onPressed:busy?null:date,icon:const Icon(Icons.calendar_today),label:Text('Supply date: $supplyDate')),
        DropdownButtonFormField<String>(value:mode,decoration:const InputDecoration(labelText:'Billing method'),items:billingModes.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:busy?null:(v)=>setState(()=>mode=v!)),
        if(mode=='installment')field(percent,'Percentage of original quotation to bill now',numeric:true),
        if(mode=='items')...[
          const Padding(padding:EdgeInsets.symmetric(vertical:12),child:Text('Apply uses cumulative work completed, less previous billing. Informational mode shows progress but uses the amount you enter.')),
          for(final item in items)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(item.line['description'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
            Text('${item.line['quantity']} ${item.line['unit']} × AED ${item.line['rate']}'),
            Text('Contract net AED ${quoteMoney(item.contract)} · Previously billed AED ${quoteMoney(item.prior)}'),
            Text('Previous reported completion: ${item.lastWork==null?'Not reported':'${item.lastWork}%'}'),
            field(item.work,'Current work completed %',numeric:true),
            DropdownButtonFormField<String>(value:item.mode,isExpanded:true,decoration:const InputDecoration(labelText:'How to apply percentage'),items:const [
              DropdownMenuItem(value:'apply',child:Text('Apply to amount')),
              DropdownMenuItem(value:'display',child:Text('Display only / enter charge')),
            ],onChanged:busy?null:(v)=>setState(()=>item.mode=v!)),
            if(item.mode=='display')field(item.manual,'Billable amount AED (excluding VAT)',numeric:true),
            Text('Charge now: ${item.charge==null?'Invalid':'AED ${quoteMoney(item.charge!)}'}'),
          ]))),
        ],
        const SizedBox(height:14),
        if(net==null||vat==null)const Text('Invalid or exceeds remaining value.',style:TextStyle(color:Colors.red))
        else ...[
          Text('Current net: AED ${quoteMoney(net)}'),
          Text('VAT: AED ${quoteMoney(vat)}'),
          Text('Total: AED ${quoteMoney(net+vat)}',style:Theme.of(context).textTheme.titleLarge),
          const Text('Review the server-calculated saved draft before issuing.'),
        ],
        if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
      ]))),
      actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:busy?null:save,child:Text(busy?'Saving…':'Save draft'))],
    ));
  }
}
