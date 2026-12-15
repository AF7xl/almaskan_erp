import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'document_editor_shell.dart';
import 'quote_math.dart';
import 'lpo_pdf.dart';
import 'document_design.dart';
import 'document_design_store.dart';
import 'pdf_export_dialog.dart';
import 'private_files.dart';

typedef LpoRow = Map<String, dynamic>;

/// Determine current orders from the complete revision history before filtering
/// by status. A cancelled latest revision must never revive its predecessor.
List<LpoRow> visibleLpoOrders(List<LpoRow> orders,String direction,{bool history=false}){
  final superseded=orders.map((r)=>r['previous_id']).whereType<String>().toSet();
  return orders.where((r)=>r['direction']==direction&&
    (history?(superseded.contains(r['id'])||r['status']=='cancelled'):
      (!superseded.contains(r['id'])&&r['status']=='recorded'))).toList();
}

/// Supplier references stay constant across revisions. Match history belongs to
/// the order family, not only its latest immutable row.
List<LpoRow> supplierOrderMatches(LpoRow order,List<LpoRow> orders,List<LpoRow> matches){
  if(order['direction']!='issued')return [];
  final ids=orders.where((r)=>r['direction']=='issued'&&r['company_id']==order['company_id']&&r['project_id']==order['project_id']&&r['reference']==order['reference']).map((r)=>r['id']).toSet();
  return matches.where((m)=>ids.contains(m['lpo_id'])).toList();
}

String _newLpoId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

String _plainFils(int v) => '${v ~/ 100}.${(v % 100).toString().padLeft(2, '0')}';
String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class LpoWorkspace extends StatefulWidget {
  const LpoWorkspace({super.key, required this.companyId, required this.projectId,
    required this.projectLabel, required this.customerLabel, this.legacyReference = ''});
  final int companyId;
  final String projectId, projectLabel, customerLabel, legacyReference;
  @override
  State<LpoWorkspace> createState() => _LpoWorkspaceState();
}

class _LpoWorkspaceState extends State<LpoWorkspace> {
  final client = Supabase.instance.client;
  List<LpoRow> orders = [], quotes = [], expenseMatches = [], materialExpenses = [];
  String direction = 'received';
  bool showHistory=false;
  bool loading = true, busy = false, ready = false;
  String? message;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() { loading = true; ready = false; message = null; });
    try {
      final result = <LpoRow>[], approved = <LpoRow>[];
      for (var offset = 0;; offset += 200) {
        final page = await client.from('erp_project_lpos').select()
          .eq('company_id', widget.companyId).eq('project_id', widget.projectId)
          .order('created_at', ascending: false).order('id').range(offset, offset + 199);
        result.addAll(page);
        if (page.length < 200) break;
      }
      for (var offset = 0;; offset += 200) {
        final page = await client.from('erp_quotes').select('id,family_id,revision,quote_number,subject,net_fils,vat_fils')
          .eq('company_id', widget.companyId).eq('project_id', widget.projectId).eq('status', 'approved')
          .order('revision', ascending: false).order('id').range(offset, offset + 199);
        approved.addAll(page);
        if (page.length < 200) break;
      }
      final seen = <String>{};
      approved.retainWhere((q) => seen.add(q['family_id'] as String));
      final matches=<LpoRow>[], expenses=<LpoRow>[];
      for(var offset=0;;offset+=200){
        final page=await client.from('erp_lpo_expense_matches').select().eq('company_id',widget.companyId).eq('project_id',widget.projectId).order('id').range(offset,offset+199);
        matches.addAll(page);
        if(page.length<200)break;
      }
      for(var offset=0;;offset+=200){
        final page=await client.from('erp_expenses').select('id,version,supplier,invoice_reference,expense_date,allocations,is_void').eq('company_id',widget.companyId).eq('kind','material').order('id').range(offset,offset+199);
        expenses.addAll(page.where((e)=>allocation(e)>0||matches.any((m)=>m['expense_id']==e['id'])));
        if(page.length<200)break;
      }
      if (mounted) setState(() { orders = result; quotes = approved; expenseMatches=matches; materialExpenses=expenses; loading = false; ready = true; });
    } catch (_) {
      if (mounted) setState(() { loading = false; message = 'LPO register unavailable. Retry after database verification.'; });
    }
  }

  Future<void> edit([LpoRow? row]) async {
    if (busy || loading || !ready) return;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(fullscreenDialog: true,
      builder: (_) => _LpoEditor(companyId: widget.companyId, projectId: widget.projectId,
        projectLabel: widget.projectLabel, customerLabel: widget.customerLabel,
        direction: row?['direction'] as String? ?? direction, approvedQuotes: quotes, source: row)));
    if (changed == true && mounted) await load();
  }

  Future<void> cancel(LpoRow row) async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Record order cancellation?'),
      content: const Text('The previous order will remain in the history. This action does not cancel quotations, invoices, expenses or payments.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm cancellation')),
      ],
    ));
    if (confirmed != true || !mounted || busy) return;
    setState(() { busy = true; message = null; });
    try {
      await client.rpc('erp_save_simple_lpo', params: {
        'p_company': widget.companyId, 'p_project': widget.projectId,
        'p_id': _newLpoId(), 'p_previous': row['id'], 'p_direction': row['direction'],
        'p_quote': row['quote_id'], 'p_reference': row['reference'], 'p_date': row['order_date'],
        'p_counterparty': row['counterparty'], 'p_description': row['description'],
        'p_net': row['net_fils'], 'p_vat': row['vat_fils'], 'p_cancel': true, 'p_items': row['items'],
      });
      if (mounted) await load();
    } catch (_) {
      if (mounted) setState(() => message = 'Cancellation not confirmed. Refresh before retrying.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  int allocation(LpoRow expense) {
    var total=0;
    for(final a in expense['allocations'] as List? ?? []){
      if(a['project_id']==widget.projectId)total+=(a['net_fils'] as num).toInt();
    }
    return total;
  }

  bool matchCurrent(LpoRow match){
    final rows=materialExpenses.where((e)=>e['id']==match['expense_id']);
    return rows.length==1&&rows.first['version']==match['expense_version']&&rows.first['is_void']==false&&allocation(rows.first)==match['matched_net_fils'];
  }

  Future<void> matchExpense(LpoRow order) async {
    if(busy||!ready)return;
    final existing=supplierOrderMatches(order,orders,expenseMatches);
    if(existing.any((m)=>!matchCurrent(m))){
      setState(()=>message='An expense linked to this order has changed. Review the original records before making additional matches.');
      return;
    }
    final remaining=(order['net_fils'] as int)-existing.fold<int>(0,(s,m)=>s+(m['matched_net_fils'] as int));
    final candidates=materialExpenses.where((e)=>e['is_void']==false&&e['supplier'].toString().trim().toLowerCase()==order['counterparty'].toString().trim().toLowerCase()&&allocation(e)>0&&allocation(e)<=remaining&&!expenseMatches.any((m)=>m['expense_id']==e['id'])).toList();
    if(candidates.isEmpty){
      setState(()=>message='No unmatched material expense with the same supplier and an eligible project allocation. Record the actual supplier invoice in Material expenses first.');
      return;
    }
    final selected=await showDialog<LpoRow>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Link existing material expense'),
      content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Select the matching supplier invoice. This does not create another expense or payment.'),
        for(final e in candidates) ListTile(
          title:Text(e['invoice_reference'].toString()),
          subtitle:Text('${e['expense_date']} · Project net AED ${quoteMoney(allocation(e))}'),
          onTap:()=>Navigator.pop(context,e)),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel'))],
    ));
    if(selected==null||!mounted)return;
    final ok=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('Confirm expense match?'),
      content:Text('Link invoice ${selected['invoice_reference']} to ${order['reference']} for AED ${quoteMoney(allocation(selected))} excluding VAT.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('Confirm'))],
    ));
    if(ok!=true||!mounted)return;
    setState((){busy=true;message=null;});
    try{
      await client.rpc('erp_match_lpo_expense',params:{
        'p_company':widget.companyId,'p_project':widget.projectId,'p_id':_newLpoId(),'p_lpo':order['id'],
        'p_expense':selected['id'],'p_version':selected['version'],'p_confirmed':true,
      });
      if(mounted)await load();
    }catch(_){
      if(mounted)setState(()=>message='Match not confirmed. Refresh and review the expense and order before retrying.');
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }

  Future<void> exportOrder(LpoRow row) async {
    if(busy||!ready)return;
    setState((){busy=true;message=null;});
    try{
      final project=await client.from('erp_projects').select('name').eq('company_id',widget.companyId).eq('id',widget.projectId).single();
      final issuer=Map<String,dynamic>.from(row['issuer_snapshot'] as Map);
      // Old orders predate saved logo paths. Use the current logo only when
      // the legal identity matches, and never replace saved fiscal details.
      final current=await client.from('erp_company').select('legal_name,phone,email').eq('id',widget.companyId).single();
      if(current['legal_name']==issuer['legal_name']){
        for(final k in ['phone','email']){
          if((issuer[k]?.toString()??'').trim().isEmpty)issuer[k]=current[k];
        }
        if(!issuer.containsKey('document_assets')){
          issuer['document_assets']=await client.rpc('erp_current_document_assets',params:{'p_company':widget.companyId});
        }
      }
      final design=await issuedDocumentDesign(row,'lpo');
      final assets=await withIssuedLetterhead(await supplierLpoLogo(issuer),design,widget.companyId);
      final bytes=await buildSupplierLpoPdf({...row,'issuer_snapshot':issuer,'project_name':project['name']},assets:assets,design:design??DocumentDesign.classic);
      if(mounted)await showPdfExport(context,documentPdfFilename(row['reference'].toString(),project['name']?.toString()),bytes);
    }catch(_){
      if(mounted)setState(()=>message='Unable to export this supplier order.');
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final superseded = orders.map((r) => r['previous_id']).whereType<String>().toSet();
    final visible = visibleLpoOrders(orders,direction,history:showHistory);
    return EditorPanel(title: 'LPO management',
      description: 'Customer orders and supplier purchase orders. These records do not create accounting entries or change quotation billing limits.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.legacyReference.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 12),
          child: Text('Existing project LPO reference: ${widget.legacyReference} (historical text; not an additional order).')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final item in ['received', 'issued'])
            ChoiceChip(label: Text(item == 'received' ? 'Received LPOs' : 'Issued LPOs'),
              selected: direction == item, onSelected: busy ? null : (_) => setState(() => direction = item)),
          FilledButton.icon(onPressed: loading || busy || !ready || (direction == 'received' && quotes.isEmpty) ? null : () => edit(),
            icon: const Icon(Icons.add), label: Text(direction == 'received' ? 'Register customer LPO' : 'New supplier LPO')),
          OutlinedButton.icon(onPressed: loading || busy ? null : load, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
          TextButton.icon(onPressed:loading||busy||!ready?null:()=>setState(()=>showHistory=!showHistory),
            icon:Icon(showHistory?Icons.list_alt:Icons.history),label:Text(showHistory?'Back to active LPOs':'View history')),
        ]),
        if (direction == 'received' && ready && quotes.isEmpty)
          const Padding(padding: EdgeInsets.only(top: 12), child: Text('Approve a quotation before registering a customer LPO.')),
        if (loading || busy) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator()),
        if (message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(message!)),
        if(showHistory) const Padding(padding:EdgeInsets.only(top:12),child:Text('History · Cancelled and superseded orders (read-only)')),
        if (ready && visible.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text(showHistory?'No cancelled or superseded orders.':'No active LPOs.')),
        for (final row in visible) ...[
          const SizedBox(height: 12),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('LPO reference: ${row['reference']}', style: Theme.of(context).textTheme.titleMedium),
            Text('${row['counterparty']} · ${row['order_date']} · Revision ${row['revision']}'),
            const SizedBox(height: 8),
            if(row['direction']=='issued') Text(row['description'].toString()),
            Text('Net AED ${quoteMoney(row['net_fils'] as int)} · VAT AED ${quoteMoney(row['vat_fils'] as int)}'),
            Text('Total AED ${quoteMoney((row['net_fils'] as int) + (row['vat_fils'] as int))}'),
            Text(superseded.contains(row['id']) ? 'Superseded' : row['status'] == 'cancelled' ? 'Cancelled' : 'Recorded'),
            for(final m in supplierOrderMatches(row,orders,expenseMatches).where((m)=>!showHistory||m['lpo_id']==row['id']))
              Text('Expense match: AED ${quoteMoney(m['matched_net_fils'] as int)} net · ${matchCurrent(m)?'Recorded version verified':'Changed — review required'}'),
            if (!superseded.contains(row['id']) && row['status'] == 'recorded')
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(onPressed: busy || !ready ? null : () => edit(row), child: const Text('Revise')),
                if(row['direction']=='issued') ...[
                  OutlinedButton.icon(onPressed:busy||!ready?null:()=>exportOrder(row),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Export LPO PDF')),
                  OutlinedButton.icon(onPressed:busy||!ready||supplierOrderMatches(row,orders,expenseMatches).fold<int>(0,(s,m)=>s+(m['matched_net_fils'] as int))>=(row['net_fils'] as int)?null:()=>matchExpense(row),icon:const Icon(Icons.link),label:const Text('Match expense')),
                ],
                TextButton(onPressed: busy || !ready ? null : () => cancel(row), child: const Text('Cancel order')),
              ]),
          ]))),
        ],
        const SizedBox(height: 12),
        const Text('Order values are informational only. Partial orders do not authorize additional billing. Supplier order commitments are not actual expenses.'),
        const SizedBox(height:16),
        if(direction=='received'&&ready) ExpansionTile(title:const Text('Original LPO documents'),subtitle:const Text('Shared private project documents. Include the LPO reference in the filename.'),children:[
          PrivateFilesPanel(key:ValueKey('lpo-files-${widget.companyId}-${widget.projectId}'),companyId:widget.companyId,projectId:widget.projectId),
        ]),
      ]));
  }
}

class _LpoEditor extends StatefulWidget {
  const _LpoEditor({required this.companyId, required this.projectId,
    required this.projectLabel, required this.customerLabel, required this.direction,
    required this.approvedQuotes, this.source});
  final int companyId;
  final String projectId, projectLabel, customerLabel, direction;
  final List<LpoRow> approvedQuotes;
  final LpoRow? source;
  @override
  State<_LpoEditor> createState() => _LpoEditorState();
}

class _LpoEditorState extends State<_LpoEditor> {
  late final TextEditingController reference, counterparty, description, net, vat;
  late String date;
  String? quoteId, error;
  late List<Map<String,String>> items;
  Map<String,String> newItem()=>{'description':'','quantity':'1','unit':'NOS','rate':'0'};
  int? get itemTotal {
    var total=0;
    for(final item in items){
      if(item['description']!.trim().isEmpty||!RegExp(r'^[A-Z0-9][A-Z0-9 ./_-]{0,19}$').hasMatch(item['unit']!.trim()))return null;
      final amount=quoteLineFils(item['quantity']!,item['rate']!,item['unit']!.trim());
      if(amount==null)return null;
      total+=amount;
      if(total>1000000000000)return null;
    }
    return items.isEmpty?null:total;
  }
  final requestId = _newLpoId();
  bool busy = false, attempted = false;
  bool get received => widget.direction == 'received';
  int? orderVat(int? netFils)=>received?decimalScaled(vat.text,2):supplierLpoVat(netFils);

  @override
  void initState() {
    super.initState();
    final row = widget.source;
    reference = TextEditingController(text: row?['reference'] as String? ?? '');
    counterparty = TextEditingController(text: row?['counterparty'] as String? ?? '');
    description = TextEditingController(text: row?['description'] as String? ?? '');
    net = TextEditingController(text: row == null ? '' : _plainFils(row['net_fils'] as int));
    vat = TextEditingController(text: row == null ? '0' : _plainFils(row['vat_fils'] as int));
    date = row?['order_date'] as String? ?? _day(DateTime.now());
    quoteId = row?['quote_id'] as String?;
    items = received ? [] : row == null ? [newItem()] : [for(final item in row['items'] as List) {for(final k in ['description','quantity','unit','rate']) k:item[k].toString()}];
  }

  @override
  void dispose() {
    reference.dispose(); counterparty.dispose(); description.dispose(); net.dispose(); vat.dispose();
    super.dispose();
  }

  void chooseQuote(String? id) {
    setState(() {
      quoteId = id;
      if (id != null) {
        final q = widget.approvedQuotes.firstWhere((r) => r['id'] == id);
        net.text = _plainFils(q['net_fils'] as int);
        vat.text = _plainFils(q['vat_fils'] as int);
      }
    });
  }

  Future<void> save() async {
    if (busy) return;
    final n = received ? decimalScaled(net.text, 2) : itemTotal;
    final v=orderVat(n);
    final orderDescription=received?reference.text.trim():description.text.trim();
    if (n == null || n <= 0 || v == null || n > 1000000000000 || v > 1000000000000 ||
        orderDescription.isEmpty || (received && (quoteId == null || reference.text.trim().isEmpty)) ||
        (!received && counterparty.text.trim().isEmpty)) {
      setState(() => error = 'Enter valid order details, amounts and reference.');
      return;
    }
    setState(() { attempted = true; busy = true; error = null; });
    try {
      final result = await Supabase.instance.client.rpc('erp_save_simple_lpo', params: {
        'p_company': widget.companyId, 'p_project': widget.projectId,
        'p_id': requestId, 'p_previous': widget.source?['id'], 'p_direction': widget.direction,
        'p_quote': quoteId, 'p_reference': reference.text.trim(), 'p_date': date,
        'p_counterparty': counterparty.text.trim(), 'p_description': orderDescription,
        'p_net': n, 'p_vat': v, 'p_cancel': false,
        'p_items': [for(final item in items) item.map((key,value)=>MapEntry(key,value.trim()))],
      });
      if (!mounted) return;
      if (result is! Map || result['id'] != requestId || result['net_fils'] != n || result['vat_fils'] != v) {
        setState(() => error = 'Order could not be reconciled. Return and refresh.');
        return;
      }
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => error = 'Save not confirmed. Retry the same order or return and refresh.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(String label, TextEditingController controller, int maxLength, {bool numeric = false}) => TextFormField(
    controller: controller, enabled: !busy && !attempted, maxLength: maxLength,
    decoration: InputDecoration(labelText: label, counterText: ''),
    keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
    onChanged: (_) => setState(() {}),
  );

  @override
  Widget build(BuildContext context) {
    final n = received ? decimalScaled(net.text, 2) : itemTotal;
    final v=orderVat(n);
    return DocumentEditorShell(title: received ? 'Customer LPO' : 'Supplier LPO',
      subtitle: widget.projectLabel, busy: busy, dirty: true, error: error,
      onCancel: () => Navigator.pop(context, attempted), onSave: save, saveLabel: 'Record LPO',
      main: EditorPanel(title: 'Order details', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (received) ...[
          Text('Customer: ${widget.customerLabel}'),
          const SizedBox(height: 12),
          if (widget.source == null)
            DropdownButton<String>(
              value: quoteId, isExpanded: true, hint: const Text('Choose approved quotation'),
              items: [for (final q in widget.approvedQuotes)
                DropdownMenuItem(value: q['id'] as String, child: Text(q['quote_number'].toString(), overflow: TextOverflow.ellipsis))],
              onChanged: busy || attempted ? null : chooseQuote,
            )
          else const Text('Quotation link retained from original order.'),
          field('Customer LPO reference', reference, 120),
        ] else ...[
          Text(widget.source == null ? 'LPO number assigned automatically on save.' : 'Order number: ${reference.text}'),
          const SizedBox(height: 12),
          field('Supplier name', counterparty, 300),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: busy || attempted ? null : () async {
          final picked = await showDatePicker(context: context,
            initialDate: DateTime.tryParse(date) ?? DateTime.now(),
            firstDate: DateTime(2000), lastDate: DateTime(2099, 12, 31));
          if (picked != null && mounted) setState(() => date = _day(picked));
        }, icon: const Icon(Icons.calendar_today_outlined), label: Text('Order date: $date')),
        const SizedBox(height: 12),
        if(!received) field('Description / scope', description, 1500),
        const SizedBox(height: 12),
        if(received) field('Order value excluding VAT (AED)', net, 14, numeric: true)
        else ...[
          Text('Supplier order items',style:Theme.of(context).textTheme.titleMedium),
          for(var i=0;i<items.length;i++) KeyedSubtree(key:ObjectKey(items[i]),child:Padding(
            padding:const EdgeInsets.symmetric(vertical:8),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text('Item ${i+1}'),
              for(final entry in const {'description':'Description','quantity':'Quantity','unit':'Unit','rate':'Unit rate (AED)'}.entries)
                Padding(padding:const EdgeInsets.only(top:8),child:TextFormField(
                  initialValue:items[i][entry.key],enabled:!busy&&!attempted,
                  maxLength:entry.key=='description'?1500:20,
                  keyboardType:entry.key=='quantity'||entry.key=='rate'?const TextInputType.numberWithOptions(decimal:true):TextInputType.text,
                  decoration:InputDecoration(labelText:entry.value,counterText:''),
                  onChanged:(v)=>setState(()=>items[i][entry.key]=v))),
              TextButton(onPressed:busy||attempted||items.length==1?null:()=>setState(()=>items.removeAt(i)),child:const Text('Remove item')),
              const Divider(),
            ]))),
          OutlinedButton.icon(onPressed:busy||attempted||items.length>=200?null:()=>setState(()=>items.add(newItem())),icon:const Icon(Icons.add),label:const Text('Add item')),
          Text('Calculated subtotal: AED ${n==null?'—':quoteMoney(n)}'),
        ],
        const SizedBox(height: 12),
        if(received) field('VAT amount as shown on order (AED)', vat, 14, numeric: true)
        else Text('VAT (5%, automatic): AED ${v==null?'—':quoteMoney(v)}'),
        if (received) const Padding(padding: EdgeInsets.only(top: 12),
          child: Text('A partial order is recorded for reference only; it does not change the existing approved quotation or invoice limits.')),
      ])),
      summary: EditorPanel(title: 'Order summary', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Net: AED ${n == null ? '—' : quoteMoney(n)}'),
        Text('${received?'VAT':'VAT (5%)'}: AED ${v == null ? '—' : quoteMoney(v)}'),
        const Divider(),
        Text('Total: AED ${n == null || v == null ? '—' : quoteMoney(n + v)}', style: Theme.of(context).textTheme.titleMedium),

      ])),
    );
  }
}
