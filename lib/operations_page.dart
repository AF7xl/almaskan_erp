import 'package:flutter/material.dart';
import 'maintenance_page.dart';

typedef OperationsCommand = Future<void> Function(
  int company, String action, int revision, String reason, String reference);

class OperationsPage extends StatefulWidget {
  const OperationsPage({super.key, required this.overview,
    required this.onRefresh, required this.onSignOut, required this.onCommand,this.onRegistration});
  final VoidCallback? onRegistration;
  final Map<String, dynamic> overview;
  final Future<void> Function() onRefresh, onSignOut;
  final OperationsCommand onCommand;
  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  String query = '';
  String filter = 'all';
  bool busy = false;
  String? notice;

  String money(Object? fils) => 'AED ${((fils is num ? fils : 0) / 100).toStringAsFixed(2)}';
  String label(Object? state) => switch (state) {
    'active' => 'Active',
    'trial' => 'Trial',
    'grace' => 'Grace period',
    'billing_review' => 'Under review',
    'expired' => 'Expired',
    'scheduled' => 'Scheduled',
    'unsubscribed' => 'Not subscribed',
    _ => 'Unknown',
  };

  Future<void> change(Map company, String action) async {
    if (busy) return;
    String reference = '';
    String reason = action == 'start_trial' ? 'approved_trial' :
      action == 'release_hold' ? 'review_resolved' : 'payment_mismatch';
    final result = await showDialog<(String,String)>(context: context,
      builder: (context) => StatefulBuilder(builder: (context, setDialogState) {
        final title = switch (action) {
          'start_trial' => 'Start 14-day trial',
          'hold' => 'Restrict billing access',
          _ => 'Resolve billing review',
        };
        return AlertDialog(title: Text(title),
          content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(company['legal_name']?.toString() ?? 'Company',
                style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(action == 'hold'
                ? 'Access will be restricted. Records will be retained. No payment is refunded.'
                : action == 'release_hold'
                  ? 'Only resolve this review after independently checking the evidence. Subscription rules still apply.'
                  : 'Confirm the owner has approved the trial. No automatic charge is created.'),
              if (action == 'hold') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(value: reason,
                  decoration: const InputDecoration(labelText: 'Reason'),
                  items: const [
                    DropdownMenuItem(value:'payment_mismatch',child:Text('Payment mismatch')),
                    DropdownMenuItem(value:'refund_review',child:Text('Refund review')),
                    DropdownMenuItem(value:'dispute_review',child:Text('Dispute review')),
                    DropdownMenuItem(value:'customer_request',child:Text('Customer request')),
                  ], onChanged: (value) { if (value != null) setDialogState(() => reason = value); }),
              ],
              const SizedBox(height: 12),
              TextField(onChanged:(value)=>reference=value,maxLength:150,
                decoration:const InputDecoration(labelText:'Approval or case reference',
                  helperText:'No passwords, card details or personal information.')),
            ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context),child:const Text('Cancel')),
            FilledButton(onPressed: () {
              final text=reference.trim();
              if (text.isNotEmpty) Navigator.pop(context,(reason,text));
            },child:const Text('Confirm')),
          ]);
      }));
    if (result == null || !mounted) return;
    setState(() { busy = true; notice = null; });
    try {
      await widget.onCommand((company['id'] as num).toInt(),action,
        action == 'start_trial' ? 0 : (company['hold_revision'] as num).toInt(),
        result.$1,result.$2);
      if (mounted) setState(() => notice = 'Operation recorded.');
      await widget.onRefresh();
    } catch (_) {
      if (mounted) setState(() => notice = 'Operation not confirmed. Refresh before retrying.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary=widget.overview['summary'] as Map? ?? {};
    final all=(widget.overview['companies'] as List? ?? []).whereType<Map>().toList();
    final list=all.where((c) => (filter=='all'||c['state']==filter) &&
      ('${c['legal_name']} ${c['id']}').toLowerCase().contains(query.toLowerCase())).toList();
    final cards=<String,String>{
      'Companies':'${summary['total_companies'] ?? 0}',
      'Active subscriptions':'${summary['paid_active'] ?? 0}',
      'Trials':'${summary['trials'] ?? 0}',
      'Under review':'${summary['billing_review'] ?? 0}',
      'Active plan value':money(widget.overview['active_plan_value_fils']),
      'Recorded payments':money(widget.overview['recorded_paid_periods_fils']),
    };
    return Scaffold(
      appBar: AppBar(title:const Text('ERP Operations'),actions:[
        if(widget.onRegistration!=null)IconButton(tooltip:'Company access requests',onPressed:busy?null:widget.onRegistration,icon:const Icon(Icons.person_add_alt_1_outlined)),
        IconButton(tooltip:'Maintenance centre',onPressed:busy?null:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>const MaintenancePage())),icon:const Icon(Icons.monitor_heart_outlined)),
        IconButton(tooltip:'Refresh',onPressed:busy?null:widget.onRefresh,icon:const Icon(Icons.refresh)),
        TextButton(onPressed:busy?null:widget.onSignOut,child:const Text('Sign out')),
      ]),
      body: Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1200),
        child:ListView(padding:const EdgeInsets.all(24),children:[
          Text('Company subscriptions',style:Theme.of(context).textTheme.headlineSmall),
          const Text('Managed companies only. Recorded payments are not net revenue or bank balances.'),
          const SizedBox(height:16),
          Wrap(spacing:12,runSpacing:12,children:[
            for (final entry in cards.entries)
              SizedBox(width:172,child:Card(child:Padding(padding:const EdgeInsets.all(16),
                child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(entry.key,style:Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height:6),
                  Text(entry.value,style:Theme.of(context).textTheme.titleLarge),
                ])))),
          ]),
          const SizedBox(height:20),
          TextField(onChanged:(value)=>setState(()=>query=value),
            decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Search companies')),
          const SizedBox(height:8),
          Wrap(spacing:8,runSpacing:6,children:[
            for (final status in ['all','active','trial','grace','billing_review','expired','scheduled','unsubscribed'])
              ChoiceChip(label:Text(status=='all'?'All':label(status)),selected:filter==status,
                onSelected:(_)=>setState(()=>filter=status)),
          ]),
          if (notice != null) Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(notice!)),
          if (busy) const LinearProgressIndicator(),
          const SizedBox(height:12),
          if (list.isEmpty) const Padding(padding:EdgeInsets.all(24),child:Text('No matching companies.')),
          for (final company in list) Card(child:Padding(padding:const EdgeInsets.all(16),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(company['legal_name']?.toString() ?? 'Company',style:Theme.of(context).textTheme.titleMedium),
              Text('Company #${company['id']} • ${label(company['state'])} • ${company['active_members'] ?? 0} active members'),
              if (company['access_ends_before'] != null) Text('Access ends before ${company['access_ends_before']} (UAE)'),
              const SizedBox(height:8),
              Wrap(spacing:8,children:[
                if (company['state']=='unsubscribed')
                  OutlinedButton(onPressed:busy?null:()=>change(company,'start_trial'),child:const Text('Start trial')),
                if (company['state']=='billing_review')
                  OutlinedButton(onPressed:busy?null:()=>change(company,'release_hold'),child:const Text('Resolve review'))
                else
                  OutlinedButton(onPressed:busy?null:()=>change(company,'hold'),child:const Text('Billing review')),
              ]),
            ]))),
          if ((summary['total_companies'] as num? ?? 0)>all.length)
            const Text('Showing the first 100 companies.'),
        ]))),
    );
  }
}
