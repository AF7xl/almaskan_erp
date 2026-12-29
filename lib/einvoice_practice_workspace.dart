import 'package:flutter/material.dart';
import 'commercial_document_format.dart';
import 'erp_theme.dart';

enum PracticeBilling {
  standard('Standard invoice', 100),
  advance('30% advance', 30),
  progress('60% progress', 60),
  finalClaim('10% final claim', 10);
  const PracticeBilling(this.label, this.percent);
  final String label;
  final int percent;
}

enum PracticeCondition {
  normal('Successful delivery'),
  missingBuyer('Missing buyer reference'),
  rejected('Simulated provider rejection');
  const PracticeCondition(this.label);
  final String label;
}

enum PracticeStage { ready, draft, invalid, validated, submitted, completed, rejected }

/// Completely local training model. No company IDs, account records, provider
/// credentials, API calls, legal document identifiers or financial persistence.
class EInvoicePracticeSession {
  PracticeBilling billing = PracticeBilling.standard;
  PracticeCondition condition = PracticeCondition.normal;
  PracticeStage stage = PracticeStage.ready;
  // Fictional AED 10,000 contract. Integer fils prevent rounding drift.
  static const contractFils = 1000000;
  int get netFils => contractFils * billing.percent ~/ 100;
  int get vatFils => (netFils * 5 + 50) ~/ 100;
  int get totalFils => netFils + vatFils;
  bool get canEdit => stage == PracticeStage.ready || stage == PracticeStage.draft ||
      stage == PracticeStage.invalid;
  bool get canValidate => stage == PracticeStage.draft || stage == PracticeStage.invalid;
  bool get canSubmit => stage == PracticeStage.validated;
  bool get canTrack => stage == PracticeStage.submitted;
  void create() {
    if (stage == PracticeStage.ready) stage = PracticeStage.draft;
  }
  void setBilling(PracticeBilling value) {
    if (canEdit) {
      billing = value;
      if (stage != PracticeStage.ready) stage = PracticeStage.draft;
    }
  }
  void setCondition(PracticeCondition value) {
    if (canEdit) {
      condition = value;
      if (stage != PracticeStage.ready) stage = PracticeStage.draft;
    }
  }
  void validate() {
    if (!canValidate) return;
    stage = condition == PracticeCondition.missingBuyer
        ? PracticeStage.invalid : PracticeStage.validated;
  }
  void submit() {
    if (canSubmit) stage = PracticeStage.submitted;
  }
  void track() {
    if (!canTrack) return;
    stage = condition == PracticeCondition.rejected
        ? PracticeStage.rejected : PracticeStage.completed;
  }
  void reset() {
    billing = PracticeBilling.standard;
    condition = PracticeCondition.normal;
    stage = PracticeStage.ready;
  }
}

class EInvoicePracticeWorkspace extends StatefulWidget {
  const EInvoicePracticeWorkspace({super.key});

  @override
  State<EInvoicePracticeWorkspace> createState() => _EInvoicePracticeWorkspaceState();
}

class _EInvoicePracticeWorkspaceState extends State<EInvoicePracticeWorkspace> {
  final session = EInvoicePracticeSession();

  Widget panel(Widget child) => Card(child: Padding(
    padding: const EdgeInsets.all(20), child: child,
  ));

  String get statusText => switch(session.stage) {
    PracticeStage.ready => 'Ready to practice',
    PracticeStage.draft => 'Practice draft created',
    PracticeStage.invalid => 'Practice validation failed',
    PracticeStage.validated => 'Practice checks passed',
    PracticeStage.submitted => 'Practice submission queued',
    PracticeStage.completed => 'Practice delivery completed',
    PracticeStage.rejected => 'Practice submission rejected',
  };

  int get step => switch(session.stage) {
    PracticeStage.ready => 0,
    PracticeStage.draft || PracticeStage.invalid => 1,
    PracticeStage.validated => 2,
    PracticeStage.submitted => 3,
    PracticeStage.completed || PracticeStage.rejected => 4,
  };

  Color get statusColor => switch(session.stage) {
    PracticeStage.invalid || PracticeStage.rejected => const Color(0xFFB42318),
    PracticeStage.validated || PracticeStage.completed => const Color(0xFF167548),
    _ => ErpStyle.brand,
  };

  Future<void> confirmPractice() async {
    final confirmed = await showDialog<bool>(context: context, builder: (context) =>
      AlertDialog(
        title: const Text('Simulate sending this practice invoice?'),
        content: Text('Practice total: AED ${docMoney(session.totalFils)}. This is a local exercise. No ASP, buyer or tax authority will receive anything.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context,false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context,true), child: const Text('Confirm simulation')),
        ],
      ));
    if (mounted && confirmed == true) setState(session.submit);
  }

  Widget stageTile(String label, int index) => Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(step > index ? Icons.check_circle_outline :
      step == index ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      color: step >= index ? ErpStyle.brand : ErpStyle.muted, size: 20),
    const SizedBox(width: 6),
    Text(label, style: TextStyle(fontWeight: step == index ? FontWeight.w700 : FontWeight.w400)),
  ]);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = session;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.school_outlined, color: ErpStyle.brand, size: 32),
        const SizedBox(height: 8),
        Text('Practice e-invoicing', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 6),
        const Text('Learn the workflow using a fictional interior-fit-out invoice. Start immediately — no ASP account or e-invoicing activation is needed.'),
        const SizedBox(height: 12),
        const Text('Local simulator only. It does not certify compliance, call Wafeq, create accounting records, or send information to the FTA.'),
        const SizedBox(height: 18),
        Wrap(spacing: 14, runSpacing: 10, children: [
          stageTile('Create',0), stageTile('Validate',1), stageTile('Submit (simulate)',2),
          stageTile('Track (simulate)',3),
        ]),
      ])),
      const SizedBox(height: 12),
      panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Practice invoice',style:theme.textTheme.titleLarge)),
          Text('TEST ONLY',style:TextStyle(color:statusColor,fontWeight:FontWeight.w700)),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 14, runSpacing: 12, children: [
          SizedBox(width: 246,child: DropdownButtonFormField<PracticeBilling>(
            key: ValueKey(s.billing), value:s.billing, isExpanded:true,
            decoration:const InputDecoration(labelText:'Billing example'),
            items:[for(final b in PracticeBilling.values) DropdownMenuItem(value:b,child:Text(b.label))],
            onChanged:s.canEdit ? (value){if(value!=null)setState(()=>s.setBilling(value));} : null,
          )),
          SizedBox(width: 270,child: DropdownButtonFormField<PracticeCondition>(
            key: ValueKey(s.condition), value:s.condition, isExpanded:true,
            decoration:const InputDecoration(labelText:'Practice outcome'),
            items:[for(final condition in PracticeCondition.values) DropdownMenuItem(value:condition,child:Text(condition.label,maxLines:1,overflow:TextOverflow.ellipsis))],
            onChanged:s.canEdit ? (value){if(value!=null)setState(()=>s.setCondition(value));} : null,
          )),
        ]),
        const SizedBox(height: 18),
        const Text('Seller: Fictional Fit-Out Company'),
        Text('Buyer: ${s.condition == PracticeCondition.missingBuyer ? "Reference missing" : "Fictional Test Customer"}'),
        const Text('Description: Gypsum ceiling installation (training example)'),
        const SizedBox(height: 14),
        const Text('Example contract: AED 10,000.00. Each billing example is a standalone exercise.'),
        const Divider(height: 24),
        Wrap(spacing: 24,runSpacing:12,children:[
          _amount('Taxable amount',s.netFils,theme),
          _amount('Sample VAT (5%)',s.vatFils,theme),
          _amount('Practice total',s.totalFils,theme),
        ]),
        const Divider(height: 28),
        Text(statusText,key:const ValueKey('practice-stage'),style:TextStyle(
          color:statusColor,fontWeight:FontWeight.w700,fontSize:16)),
        const SizedBox(height: 8),
        if(s.stage==PracticeStage.invalid)
          const Text('Required reference is missing in this exercise. Correct the practice outcome, then validate again.')
        else if(s.stage==PracticeStage.validated)
          const Text('Sample amounts reconcile and required training fields are present. These are basic local checks, not ASP validation.')
        else if(s.stage==PracticeStage.submitted)
          const Text('Simulated queue receipt only. Track the practice result to see what happens next.')
        else if(s.stage==PracticeStage.completed)...[
          const Text('Buyer delivery: Delivered (simulated)'),
          const Text('Tax reporting: Reported (simulated)'),
          const SizedBox(height: 6),
          const Text('No document was transmitted, and no real reporting occurred.'),
        ]else if(s.stage==PracticeStage.rejected)...[
          const Text('Buyer delivery: Not delivered (simulated)'),
          const Text('Tax reporting: Not reported (simulated)'),
          const Text('In a real workflow, inspect the provider result before deciding whether correction or recovery is required. Never blindly resend.'),
        ],
        const SizedBox(height: 14),
        Wrap(spacing: 10,runSpacing: 8,children: [
          if(s.stage==PracticeStage.ready)
            FilledButton.icon(onPressed:()=>setState(s.create),icon:const Icon(Icons.add),label:const Text('Create practice invoice')),
          if(s.canValidate)
            FilledButton.icon(onPressed:()=>setState(s.validate),icon:const Icon(Icons.fact_check_outlined),label:const Text('Validate practice invoice')),
          if(s.canSubmit)
            FilledButton.icon(onPressed:confirmPractice,icon:const Icon(Icons.send_outlined),label:const Text('Simulate submission')),
          if(s.canTrack)
            FilledButton.icon(onPressed:()=>setState(s.track),icon:const Icon(Icons.track_changes_outlined),label:const Text('Track simulated status')),
          if(s.stage!=PracticeStage.ready)
            OutlinedButton.icon(onPressed:()=>setState(s.reset),icon:const Icon(Icons.restart_alt),label:const Text('Start a new practice')),
        ]),
      ])),
    ]);
  }

  Widget _amount(String label,int value,ThemeData theme) => Column(
    crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
      Text(label,style:theme.textTheme.bodySmall),
      Text('AED ${docMoney(value)}',style:theme.textTheme.titleMedium),
    ],
  );
}
