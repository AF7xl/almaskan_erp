import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'document_editor_shell.dart';
import 'quote_math.dart';
import 'lpo_pdf.dart';
import 'pdf_export_dialog.dart';
import 'private_files.dart';

typedef LpoRow = Map<String, dynamic>;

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
  List<LpoRow> orders = [], quotes = [];
  String direction = 'received';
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
      if (mounted) setState(() { orders = result; quotes = approved; loading = false; ready = true; });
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

  Future<void> exportOrder(LpoRow row) async {
    if(busy||!ready)return;
    setState((){busy=true;message=null;});
    try{
      final bytes=await buildSupplierLpoPdf(row);
      if(mounted)await showPdfExport(context,'${row['reference']}-R${row['revision']}.pdf',bytes);
    }catch(_){
      if(mounted)setState(()=>message='Unable to export this supplier order.');
    }finally{
      if(mounted)setState(()=>busy=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final superseded = orders.map((r) => r['previous_id']).whereType<String>().toSet();
    final visible = orders.where((r) => r['direction'] == direction);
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
        ]),
        if (direction == 'received' && ready && quotes.isEmpty)
          const Padding(padding: EdgeInsets.only(top: 12), child: Text('Approve a quotation before registering a customer LPO.')),
        if (loading || busy) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator()),
        if (message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(message!)),
        if (ready && visible.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Text('No orders recorded yet.')),
        for (final row in visible) ...[
          const SizedBox(height: 12),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(row['reference'].toString(), style: Theme.of(context).textTheme.titleMedium),
            Text('${row['counterparty']} · ${row['order_date']} · Revision ${row['revision']}'),
            const SizedBox(height: 8),
            Text(row['description'].toString()),
            Text('Net AED ${quoteMoney(row['net_fils'] as int)} · VAT AED ${quoteMoney(row['vat_fils'] as int)}'),
            Text('Total AED ${quoteMoney((row['net_fils'] as int) + (row['vat_fils'] as int))}'),
            Text(superseded.contains(row['id']) ? 'Superseded' : row['status'] == 'cancelled' ? 'Cancelled' : 'Recorded'),
            if (!superseded.contains(row['id']) && row['status'] == 'recorded')
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(onPressed: busy || !ready ? null : () => edit(row), child: const Text('Revise')),
                if(row['direction']=='issued') OutlinedButton.icon(onPressed:busy||!ready?null:()=>exportOrder(row),icon:const Icon(Icons.picture_as_pdf_outlined),label:const Text('Export LPO PDF')),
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
        description.text = q['subject'].toString();
        net.text = _plainFils(q['net_fils'] as int);
        vat.text = _plainFils(q['vat_fils'] as int);
      }
    });
  }

  Future<void> save() async {
    if (busy) return;
    final n = received ? decimalScaled(net.text, 2) : itemTotal, v = decimalScaled(vat.text, 2);
    if (n == null || n <= 0 || v == null || n > 1000000000000 || v > 1000000000000 ||
        description.text.trim().isEmpty || (received && (quoteId == null || reference.text.trim().isEmpty)) ||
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
        'p_counterparty': counterparty.text.trim(), 'p_description': description.text.trim(),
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
    final n = received ? decimalScaled(net.text, 2) : itemTotal, v = decimalScaled(vat.text, 2);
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
                DropdownMenuItem(value: q['id'] as String, child: Text('${q['quote_number']} · ${q['subject']}', overflow: TextOverflow.ellipsis))],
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
        field('Description / scope', description, 1500),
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
        field('VAT amount as shown on order (AED)', vat, 14, numeric: true),
        if (received) const Padding(padding: EdgeInsets.only(top: 12),
          child: Text('A partial order is recorded for reference only; it does not change the existing approved quotation or invoice limits.')),
      ])),
      summary: EditorPanel(title: 'Order summary', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Net: AED ${n == null ? '—' : quoteMoney(n)}'),
        Text('VAT: AED ${v == null ? '—' : quoteMoney(v)}'),
        const Divider(),
        Text('Total: AED ${n == null || v == null ? '—' : quoteMoney(n + v)}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        const Text('This records a commercial order, not a tax invoice, actual expense or payment. No document is transmitted automatically.'),
      ])),
    );
  }
}
