import 'dart:math';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'document_editor_shell.dart';
import 'estimate_math.dart';
import 'cost_templates.dart';
import 'quote_math.dart';
import 'report_export.dart';

typedef EstimateRow = Map<String, dynamic>;

String _estimateId() {
  final random = Random.secure();
  final b = List<int>.generate(16, (_) => random.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

const _costKeys = ['material', 'labour', 'transport', 'subcontract', 'other'];
const _costLabels = ['Material', 'Labour', 'Transportation', 'Subcontractor', 'Other'];
String _aed(int fils) => 'AED ${quoteMoney(fils)}';

class EstimationWorkspace extends StatefulWidget {
  const EstimationWorkspace({super.key, required this.companyId,
    required this.projectId, required this.projectLabel});
  final int companyId;
  final String projectId, projectLabel;
  @override
  State<EstimationWorkspace> createState() => _EstimationWorkspaceState();
}

class _EstimationWorkspaceState extends State<EstimationWorkspace> {
  final client = Supabase.instance.client;
  List<EstimateRow> estimates = [];
  Map<String, String> links = {};
  int? recordedMaterialCost;
  bool busy = false, loading = true, ready = false;
  String? message;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() { loading = true; ready = false; message = null; recordedMaterialCost=null; });
    try {
      final rows = <EstimateRow>[];
      final conversions = <String, String>{};
      for (var offset = 0;; offset += 200) {
        final page = await client.from('erp_project_estimates').select()
          .eq('company_id', widget.companyId).eq('project_id', widget.projectId)
          .order('created_at', ascending: false).order('id').range(offset, offset + 199);
        rows.addAll(page);
        if (page.length < 200) break;
      }
      for (var offset = 0;; offset += 200) {
        final page = await client.from('erp_estimate_quote_links').select('estimate_id,quote_id')
          .eq('company_id', widget.companyId).eq('project_id', widget.projectId)
          .order('estimate_id').range(offset, offset + 199);
        for (final row in page) {
          conversions[row['estimate_id'] as String] = row['quote_id'] as String;
        }
        if (page.length < 200) break;
      }
      int? material;
      try{
        final now=DateTime.now().toUtc().add(const Duration(hours:4));
        final day=now.toIso8601String().substring(0,10);
        final response=await client.rpc('erp_financial_report',params:{'p_company':widget.companyId,'p_start':day,'p_end':day});
        if(response is Map){
          final matches=reportRows(Map<String,dynamic>.from(response),'projects').where((p)=>p['id']==widget.projectId);
          if(matches.length==1&&matches.first['material_cost_fils']!=null){
            material=reportFils(matches.first['material_cost_fils']);
          }
        }
      }catch(_){/* Estimates remain available; never show missing actuals as zero. */}
      if (!mounted) return;
      setState(() { estimates = rows; links = conversions; loading = false; ready = true; recordedMaterialCost=material; });
    } catch (_) {
      if (mounted) setState(() { loading = false; message = 'Could not load estimates. Refresh to try again.'; });
    }
  }

  Future<void> edit([EstimateRow? source]) async {
    if (busy || loading || !ready) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true, builder: (_) => EstimateEditor(
        companyId: widget.companyId, projectId: widget.projectId,
        projectLabel: widget.projectLabel, source: source)));
    if (saved == true && mounted) await load();
  }

  Future<void> convert(EstimateRow row) async {
    if (busy || loading || !ready || estimates.any((r) => r['previous_id'] == row['id'])) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Create quotation draft?'),
      content: const Text('Only descriptions, quantities, units and proposed selling rates will be copied. The estimate remains unchanged. Review the draft under Quotations before issuing it.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Create draft')),
      ],
    ));
    if (confirmed != true || !mounted) return;
    setState(() { busy = true; message = null; });
    try {
      await client.rpc('erp_convert_project_estimate', params: {
        'p_company': widget.companyId, 'p_project': widget.projectId,
        'p_estimate': row['id'], 'p_confirmed': true,
      });
      if (!mounted) return;
      await load();
      if (mounted) setState(() => message = 'Quotation draft created. Open the Quotations tab to review it.');
    } catch (_) {
      if (mounted) setState(() => message = 'Conversion not confirmed. Refresh and retry; repeated conversion cannot create another quotation.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final superseded = estimates.map((row) => row['previous_id']).whereType<String>().toSet();
    return EditorPanel(title: 'Estimation & BOQ',
      description: 'Internal costing and proposed selling rates. Estimates do not post to accounts.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: busy || loading || !ready ? null : () => edit(),
            icon: const Icon(Icons.add), label: const Text('New estimate')),
          OutlinedButton.icon(onPressed:busy||loading||!ready?null:()=>openCostTemplates(context,widget.companyId),
            icon:const Icon(Icons.library_books_outlined),label:const Text('Cost templates')),
          OutlinedButton.icon(onPressed: busy || loading ? null : load,
            icon: const Icon(Icons.refresh), label: const Text('Refresh')),
        ]),
        if (loading || busy) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator()),
        if (message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(message!)),
        if (!loading && estimates.isEmpty && message == null) const Padding(
          padding: EdgeInsets.symmetric(vertical: 24), child: Text('No estimates yet. Create your first project cost estimate.')),
        for (final row in estimates) ...[
          const SizedBox(height: 12),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(row['subject'].toString(), style: Theme.of(context).textTheme.titleMedium),
            Text('Revision ${row['revision']} · ${superseded.contains(row['id']) ? 'Superseded' : 'Saved'}'),
            const SizedBox(height: 12),
            Wrap(spacing: 24, runSpacing: 8, children: [
              Text('Cost  ${_aed(row['cost_fils'] as int)}'),
              Text('Selling  ${_aed(row['selling_fils'] as int)}'),
              Text('Estimated profit  ${_aed((row['selling_fils'] as int) - (row['cost_fils'] as int))}'),
              if(recordedMaterialCost!=null)...[
                Text('Estimated material: ${_aed((row['category_fils'] as List).first as int)}'),
                Text('Recorded project material-register costs: ${_aed(recordedMaterialCost!)}'),
              ]else const Text('Recorded material costs unavailable.'),
            ]),
            const SizedBox(height: 8),
            const Text('Comparison only: the material register may include other allocated purchases; labour and other actual costs are not fully tracked. This is not actual project profit.'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(onPressed: busy || loading || !ready || superseded.contains(row['id']) ? null : () => edit(row), child: const Text('Create revision')),
              if (links.containsKey(row['id'])) const Chip(label: Text('Quotation linked'))
              else FilledButton(onPressed: busy || loading || !ready || superseded.contains(row['id']) || (row['selling_fils'] as int) <= 0 ? null : () => convert(row), child: const Text('Create quotation draft')),
            ]),
          ]))),
        ],
      ]));
  }
}

typedef EstimateSaveCall=Future<dynamic> Function(Map<String,dynamic> params);
Future<dynamic> _saveProjectEstimate(Map<String,dynamic> params) async=>
  await Supabase.instance.client.rpc('erp_save_project_estimate',params:params);

class EstimateEditor extends StatefulWidget {
  const EstimateEditor({super.key,required this.companyId, required this.projectId,
    required this.projectLabel, this.source,this.templateLoader=loadCompanyCostTemplates,this.saveCall=_saveProjectEstimate});
  final int companyId;
  final String projectId, projectLabel;
  final EstimateRow? source;
  final Future<List<CostTemplate>> Function(int) templateLoader;
  final EstimateSaveCall saveCall;
  @override
  State<EstimateEditor> createState() => _EstimateEditorState();
}

class _EstimateEditorState extends State<EstimateEditor> {
  late String subject, markup;
  late List<Map<String, String>> rows;
  List<CostTemplate> templates=[];
  bool templatesLoading=true,templatesUnavailable=false;
  final requestId = _estimateId();
  bool busy = false;
  bool attempted = false;
  String? error;
  Map<String, String> newLine() => {
    'description': '', 'section': '', 'quantity': '1', 'unit': 'SQM',
    for (final k in _costKeys) k: '0',
  };
  @override
  void initState() {
    super.initState();
    final source = widget.source;
    subject = source?['subject'] as String? ?? '';
    final bps = source?['markup_bps'] as int? ?? 2000;
    markup = '${bps ~/ 100}.${(bps % 100).toString().padLeft(2, '0')}';
    rows = source == null ? [newLine()] : [
      for (final item in source['lines'] as List)
        {...newLine(), for (final entry in (item as Map).entries) entry.key.toString(): entry.value.toString()},
    ];
    loadTemplates();
  }

  Future<void> loadTemplates() async{
    if(!mounted)return;
    setState((){templatesLoading=true;templatesUnavailable=false;});
    try{
      final result=await widget.templateLoader(widget.companyId);
      if(mounted)setState((){templates=result;templatesLoading=false;});
    }catch(_){
      if(mounted)setState((){templates=[];templatesLoading=false;templatesUnavailable=true;});
    }
  }

  Future<void> saveLineTemplate(int index) async{
    if(busy||attempted)return;
    final saved=await saveBoqItemAsTemplate(context,widget.companyId,rows[index]);
    if(saved==true&&mounted)await loadTemplates();
  }

  void selectTemplate(int index,CostTemplate template){
    if(busy||attempted)return;
    // Replace this row only: ObjectKey resets the dependent form field
    // initial values, preserving the user's quantity and section.
    setState(()=>rows[index]=applyCostTemplate(rows[index],template));
  }

  EstimateLine input(Map<String,String> r)=>EstimateLine(description:r['description']!,quantity:r['quantity']!,
    unit:r['unit']!,material:r['material']!,labour:r['labour']!,
    transport:r['transport']!,subcontract:r['subcontract']!,other:r['other']!);
  EstimateTotals? get totals=>calculateEstimate(rows.map(input).toList(),markup);
  String? lineIssue(int i){
    final row=rows[i];
    if(row['section']!.trim().length>200)return 'Section must be 200 characters or fewer.';
    final issue=estimateLineIssue(input(row));
    if(issue!=null)return issue;
    if(estimateMarkupIssue(markup)==null&&calculateEstimate([input(row)],markup)==null)return 'Cost or selling amount exceeds the supported limit.';
    return null;
  }
  String? get calculationIssue{
    final issue=estimateMarkupIssue(markup);
    if(issue!=null)return issue;
    for(var i=0;i<rows.length;i++){
      final problem=lineIssue(i);
      if(problem!=null)return 'BOQ item ${i+1}: $problem';
    }
    if(totals==null)return 'Combined estimate exceeds the supported amount or item limit.';
    return null;
  }
  String? get saveIssue{
    if(subject.trim().isEmpty)return 'Enter the estimate subject at the top of the form.';
    if(subject.trim().length>300)return 'Subject must be 300 characters or fewer.';
    return calculationIssue;
  }

  Future<void> save() async {
    if (busy) return;
    final issue=saveIssue;
    if(issue!=null){
      setState(()=>error=issue);
      return;
    }
    setState(() { busy = true; attempted = true; error = null; });
    try {
      final response = await widget.saveCall({
        'p_company': widget.companyId, 'p_project': widget.projectId,
        'p_id': requestId, 'p_previous': widget.source?['id'], 'p_subject': subject.trim(),
        'p_markup': markup.trim(), 'p_lines': [for (final row in rows) normalizedEstimateLine(row)],
      });
      if (!mounted) return;
      final result = Map<String, dynamic>.from(response as Map);
      if (result['id'] != requestId || result['cost_fils'] != totals?.costFils ||
          result['selling_fils'] != totals?.sellingFils) {
        setState(() => error = 'Saved totals could not be reconciled. Return to the register and refresh before creating any quotation.');
        return;
      }
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => error = 'Save not confirmed. Retry without changing the details, or return to the register and refresh.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(String label, String value, ValueChanged<String> change,
      {bool numeric = false, int maxLength = 1500}) => TextFormField(
    initialValue: value, enabled: !busy && !attempted,
    maxLength: maxLength,
    keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
    decoration: InputDecoration(labelText: label, counterText: ''),
    onChanged: (v) => setState(() {change(v);error=null;}),
  );

  @override
  Widget build(BuildContext context) {
    final t = totals;
    return DocumentEditorShell(
      title: widget.source == null ? 'New project estimate' : 'New estimate revision',
      subtitle: widget.projectLabel, busy: busy, error: error, dirty: true,
      saveLabel: 'Save estimate', onCancel: () => Navigator.pop(context, attempted),
      onSave: save,
      main: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        EditorPanel(title: 'Estimate details', child: Column(children: [
          field('Subject', subject, (v) => subject = v, maxLength: 300),
          const SizedBox(height: 12),
          field('Profit markup on cost (%)', markup, (v) => markup = v, numeric: true, maxLength: 12),
        ])),
        const SizedBox(height: 16),
        if(templatesLoading)const LinearProgressIndicator(),
        if(templatesUnavailable)Row(children:[
          const Expanded(child:Text('Cost suggestions unavailable. You can still enter costs manually.')),
          TextButton(onPressed:busy||attempted?null:loadTemplates,child:const Text('Retry')),
        ]),
        const SizedBox(height:12),
        for (var i = 0; i < rows.length; i++) ...[
          KeyedSubtree(key: ObjectKey(rows[i]), child: EditorPanel(title: 'BOQ item ${i + 1}', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            field('Section / heading (optional)', rows[i]['section']!, (v) => rows[i]['section'] = v, maxLength: 200),
            const SizedBox(height: 12),
            if(busy||attempted)
              field('Work description', rows[i]['description']!, (v) => rows[i]['description'] = v)
            else CostTemplateDescriptionField(
              value:rows[i]['description']!,templates:templates,
              onChanged:(v)=>setState((){rows[i]['description']=v;error=null;}),
              onSelected:(template)=>selectTemplate(i,template),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              SizedBox(width: 132, child: field('Quantity', rows[i]['quantity']!, (v) => rows[i]['quantity'] = v, numeric: true, maxLength: 14)),
              SizedBox(width: 132, child: field('Unit (e.g. SQM)', rows[i]['unit']!, (v) => rows[i]['unit'] = v, maxLength: 20)),
            ]),
            const SizedBox(height: 16),
            const Text('Estimated costs per unit (AED) · Blank costs count as zero'),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (var k = 0; k < _costKeys.length; k++)
                SizedBox(width: 180, child: field(_costLabels[k], rows[i][_costKeys[k]]!,
                  (v) => rows[i][_costKeys[k]] = v, numeric: true, maxLength: 14)),
            ]),
            if(lineIssue(i)!=null)Padding(padding:const EdgeInsets.only(top:12),
              child:Text(lineIssue(i)!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
            if(calculateEstimate([input(rows[i])],markup) case final lineTotals?)
              Padding(padding:const EdgeInsets.only(top:12),child:Text('Line cost: ${_aed(lineTotals.costFils)} · Proposed selling rate: ${_aed(lineTotals.lines.single.sellingRateFils)} · Selling amount: ${_aed(lineTotals.sellingFils)}')),
            Align(alignment: Alignment.centerRight, child: Wrap(spacing:8,runSpacing:4,children:[
              TextButton.icon(onPressed:busy||attempted?null:()=>saveLineTemplate(i),
                icon:const Icon(Icons.save_outlined),label:const Text('Save as cost template')),
              TextButton.icon(onPressed: busy || attempted || rows.length == 1 ? null : () => setState(() => rows.removeAt(i)),
                icon: const Icon(Icons.delete_outline), label: const Text('Remove item')),
            ])),
          ]))),
          const SizedBox(height: 12),
        ],
        OutlinedButton.icon(onPressed: busy || attempted || rows.length >= 200 ? null : () => setState(() => rows.add(newLine())),
          icon: const Icon(Icons.add), label: const Text('Add BOQ item')),
      ]),
      summary: EditorPanel(title: 'Cost and profit summary', child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (t == null) Text(calculationIssue??'Enter valid BOQ items to see totals.') else ...[
          for (var k = 0; k < _costLabels.length; k++)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('${_costLabels[k]}: ${_aed(t.categoryFils[k])}')),
          const Divider(),
          Text('Estimated cost: ${_aed(t.costFils)}'),
          Text('Proposed quotation (excl. VAT): ${_aed(t.sellingFils)}', style: Theme.of(context).textTheme.titleMedium),
          Text('Estimated profit: ${_aed(t.profitFils)}'),
          Text('Expected margin: ${t.marginBasisPoints == null ? '—' : (t.marginBasisPoints! / 100).toStringAsFixed(2)}%'),
        ],
        if(t!=null&&saveIssue!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(saveIssue!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
        const SizedBox(height: 16),
        const Text('Internal estimates only. Costs should include non-recoverable VAT where applicable. Actual financial documents use the existing quotation and invoice rules.'),
      ])),
    );
  }
}
