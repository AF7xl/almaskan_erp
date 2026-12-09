import 'package:flutter/material.dart';
import 'demo_data.dart';
import 'operations.dart';
import 'exports.dart';

const _ink = Color(0xFF501425);
const _accent = Color(0xFFA44758);
const _muted = Color(0xFF78656C);
const _nav = ['Dashboard', 'Projects', 'Customers', 'Finance', 'Expenses', 'Workforce', 'Documents', 'Reports', 'Settings'];
const _icons = [Icons.space_dashboard_outlined, Icons.folder_open_outlined,
  Icons.groups_outlined, Icons.account_balance_wallet_outlined,
  Icons.receipt_long_outlined, Icons.badge_outlined, Icons.description_outlined, Icons.bar_chart_outlined, Icons.settings_outlined];

class Workspace extends StatefulWidget {
  const Workspace({super.key});
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  final data = DemoData();
  int page = 0;
  Job? selectedJob;
  Client? selectedClient;
  String tab = 'Overview', search = '', status = 'All', docFilter = 'All';
  String financeTab = 'Payments';
  String expenseFilter = 'All', workforceTab = 'Attendance';
  final operations = Operations();
  int previewWorker = 0;
  int previewDriver = 0;
  bool rosterTomorrow = true;
  void navigate(int index) => setState(() {
    page = index; selectedJob = null; selectedClient = null;
    search = ''; status = 'All'; docFilter = 'All'; financeTab = 'Payments';
  });
  void openJob(Job job) => setState(() {
    page = 1; selectedJob = job; selectedClient = null; tab = 'Overview';
    search = ''; docFilter = 'All';
  });
  void coming(String feature) => showDialog<void>(context: context,
    builder: (context) => AlertDialog(
      title: Text(feature),
      content: const Text('This is the design preview. Creating and saving real records will be enabled after the secure database and validation are implemented.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    ));

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final wide = constraints.maxWidth >= 900;
    return Scaffold(
      appBar: wide ? null : AppBar(title: const Text('Al Maskan ERP')),
      drawer: wide ? null : Drawer(child: sidebar(close: true)),
      body: Row(children: [
        if (wide) SizedBox(width: 234, child: sidebar()),
        Expanded(child: Column(children: [
          Container(
            color: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(children: [
              Expanded(child: Text('WORKSPACE / ${_nav[page].toUpperCase()}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: _muted))),
              const Icon(Icons.science_outlined, size: 17, color: _muted),
              const SizedBox(width: 6),
              const Text('Demo only', style: TextStyle(color: _muted, fontSize: 12)),
            ]),
          ),
          Expanded(child: SingleChildScrollView(
            padding: EdgeInsets.all(wide ? 28 : 16),
            child: Center(child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: content(),
            )),
          )),
        ])),
      ]),
    );
  });

  Widget sidebar({bool close = false}) => Container(
    color: _ink,
    child: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Padding(padding: EdgeInsets.fromLTRB(22, 28, 16, 24),
        child: Row(children: [
          Icon(Icons.apartment_rounded, color: _accent, size: 34),
          SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('AL MASKAN', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
            Text('PROJECT WORKSPACE', style: TextStyle(color: Color(0xFFE6BEC8), fontSize: 9, letterSpacing: 1.1)),
          ])),
        ])),
      Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
        for (var i = 0; i < _nav.length; i++)
          Padding(padding: const EdgeInsets.only(bottom: 5), child: Material(
            color: i == page ? const Color(0xFF853749) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              leading: Icon(_icons[i], color: i == page ? const Color(0xFFFFD3D7) : const Color(0xFFE6BEC8)),
              title: Text(_nav[i], style: const TextStyle(color: Colors.white, fontSize: 14)),
              selected: i == page,
              onTap: () { if (close) Navigator.pop(context); navigate(i); },
            ),
          )),
      ])),
      const Padding(padding: EdgeInsets.all(22), child: Text('Internal company software\nDesign preview · 0.2', style: TextStyle(color: Color(0xFFE6BEC8), fontSize: 11, height: 1.6))),
    ])),
  );

  Widget content() => switch (page) {
    0 => dashboard(),
    1 => selectedJob == null ? projects() : jobDetail(selectedJob!),
    2 => selectedClient == null ? customers() : clientDetail(selectedClient!),
    3 => finance(),
    4 => expenseCenter(),
    5 => workforce(),
    6 => documents(),
    7 => reports(),
    _ => settings(),
  };

  Widget section(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [for (var i = 0; i < children.length; i++) ...[
      if (i > 0) const SizedBox(height: 18), children[i],
    ]],
  );

  Widget heading(String title, String subtitle, {Widget? action}) => Wrap(
    alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center,
    runSpacing: 12, spacing: 20, children: [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: _ink, letterSpacing: -1)),
        const SizedBox(height: 5), Text(subtitle, style: const TextStyle(color: _muted)),
      ]),
      if (action != null) action,
    ],
  );

  Widget panel(Widget child) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFEADDE0))),
    child: child,
  );

  Widget action(String title, IconData icon, VoidCallback callback) =>
      FilledButton.icon(onPressed: callback, icon: Icon(icon, size: 18), label: Text(title));

  Widget metrics(List<(String, String, IconData)> values) => LayoutBuilder(builder: (context, c) {
    final columns = c.maxWidth >= 1040 ? 4 : c.maxWidth >= 510 ? 2 : 1;
    final width = (c.maxWidth - 12 * (columns - 1)) / columns;
    return Wrap(spacing: 12, runSpacing: 12, children: [
      for (final item in values) SizedBox(width: width, child: panel(Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(item.$3, size: 22, color: _accent),
          const SizedBox(height: 12),
          Text(item.$1, style: const TextStyle(color: _muted, fontSize: 12)),
          const SizedBox(height: 6),
          Text(item.$2, style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 20)),
        ],
      ))),
    ]);
  });

  Widget caption(String text) => Text(text, style: const TextStyle(color: _ink, fontSize: 17, fontWeight: FontWeight.w700));
  Widget searchBox(String hint) => TextField(
    key: ValueKey('search-$page-${selectedJob?.id ?? selectedClient?.id ?? ""}'),
    decoration: InputDecoration(hintText: hint, prefixIcon: const Icon(Icons.search)),
    onChanged: (v) => setState(() => search = v.toLowerCase().trim()),
  );
  Widget choices(List<String> items, String current, ValueChanged<String> change) => Wrap(
    spacing: 8, runSpacing: 8, children: [
      for (final item in items) ChoiceChip(label: Text(item), selected: current == item,
        onSelected: (_) => change(item)),
    ],
  );
  Widget rows(Iterable<Widget> items, {String empty = 'No matching records'}) {
    final list = items.toList();
    return panel(list.isEmpty ? Text(empty, style: const TextStyle(color: _muted)) :
      Column(children: [for (var i = 0; i < list.length; i++) ...[
        if (i > 0) const Divider(height: 20), list[i],
      ]]));
  }
  Widget record(String title, String subtitle, String value, {VoidCallback? tap}) =>
    ListTile(contentPadding: EdgeInsets.zero, title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle), trailing: value.isEmpty ? const Icon(Icons.chevron_right) :
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600, color: _ink, fontSize: 12)), onTap: tap);

  int costTotal([String? job]) => data.spent(job) + operations.labour(job);
  int result([String? job]) => data.billedNet(job) - costTotal(job);
  Widget profitPanel([String? job]) {
    final revenue = data.billedNet(job);
    final cost = costTotal(job);
    final balance = result(job);
    final max = revenue > cost ? revenue : cost;
    return panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Provisional ${balance < 0 ? 'loss' : 'profit'}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: _ink)),
      const SizedBox(height: 8),
      Text(aed(balance), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: balance < 0 ? Colors.red.shade800 : Colors.green.shade800)),
      const Text('Billed revenue excluding VAT minus recorded costs. Not final accounting profit.', style: TextStyle(color: _muted, fontSize: 12)),
      const SizedBox(height: 18),
      for (final item in [('Billed revenue', revenue, const Color(0xFF853749)), ('Recorded costs', cost, const Color(0xFFB9A2A8))]) ...[
        Row(children: [Expanded(child: Text(item.$1)), Text(aed(item.$2))]),
        const SizedBox(height: 6),
        LinearProgressIndicator(value: max == 0 ? 0 : item.$2 / max, color: item.$3, minHeight: 10, borderRadius: BorderRadius.circular(8)),
        const SizedBox(height: 12),
      ],
    ]));
  }
  Widget tileGrid(Iterable<Widget> items) => LayoutBuilder(builder: (context, c) {
    final columns = c.maxWidth >= 960 ? 3 : c.maxWidth >= 520 ? 2 : 1;
    final list = items.toList();
    if (list.isEmpty) return panel(const Text('No matching records'));
    return Wrap(spacing: 14, runSpacing: 14, children: [
      for (final item in list) SizedBox(width: (c.maxWidth - (columns-1)*14)/columns, child: item),
    ]);
  });
  Widget dashboard() => section([
    heading('Company overview', 'One place to understand the work, billing and collections.',
      action: action('View projects', Icons.arrow_forward, () => navigate(1))),
    panel(const Text('DEMO WORKSPACE  •  All figures are fictional. No real records are saved or issued.',
      style: TextStyle(color: _muted, fontWeight: FontWeight.w600))),
    metrics([
      ('Ongoing projects', '${data.jobs.where((j) => j.status == ProjectStatus.ongoing).length}', Icons.folder_open),
      ('Approved contracts · incl. VAT', aed(data.contract()), Icons.handshake_outlined),
      ('Payments received', aed(data.received()), Icons.payments_outlined),
      ('Outstanding invoices', aed(data.outstanding()), Icons.schedule),
      ('Unbilled contract value', aed(data.unbilled()), Icons.receipt_long_outlined),
      ('Recorded costs', aed(costTotal()), Icons.account_balance_wallet_outlined),
    ]),
    profitPanel(),
    caption('Ongoing projects'),
    rows(data.jobs.where((j) => j.status == ProjectStatus.ongoing).map(jobRow)),
    caption('Variations awaiting approval'),
    rows(data.docs.where((d) => d.kind == DocKind.variation && d.status == 'Sent').map((d) =>
      record(d.title, '${data.jobName(d.jobId)} · Awaiting approval', aed(d.total),
        tap: () { openJob(data.jobs.firstWhere((j) => j.id == d.jobId)); setState(() => tab = 'Variations'); }))),
  ]);

  Widget jobRow(Job job) => InkWell(onTap: () => openJob(job), child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.business_outlined, color: _accent, size: 24),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(job.name, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('${job.id} · ${job.location} · ${data.clientName(job.clientId)}', style: const TextStyle(color: _muted, fontSize: 12)),
        ])),
        const SizedBox(width: 8),
        Text(job.status.label, style: const TextStyle(color: _ink, fontSize: 12)),
        const Icon(Icons.chevron_right),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: LinearProgressIndicator(value: job.progress / 100, minHeight: 5, borderRadius: BorderRadius.circular(8))),
        const SizedBox(width: 10), Text('${job.progress}%'),
      ]),
    ]),
  ));

  Widget projectCard(Job job) => panel(InkWell(onTap: () => openJob(job), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Row(children: [const Icon(Icons.apartment, color: _accent), const Spacer(), Text(job.status.label, style: const TextStyle(color: _muted))]),
    const SizedBox(height: 16),
    Text(job.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19, color: _ink)),
    Text('${job.id} · ${job.location}', style: const TextStyle(color: _muted)),
    Text(data.clientName(job.clientId), style: const TextStyle(color: _muted)),
    const SizedBox(height: 12),
    Text('Contract: ${aed(data.contract(job.id))}'),
    Text('Provisional ${result(job.id) < 0 ? 'loss' : 'profit'}: ${aed(result(job.id))}', style: TextStyle(color: result(job.id) < 0 ? Colors.red.shade800 : Colors.green.shade800)),
    Text('Outstanding: ${aed(data.outstanding(job.id))}'),
    Text(operations.lpo(job) == null ? 'LPO pending' : 'LPO received', style: TextStyle(color: operations.lpo(job) == null ? Colors.orange.shade900 : Colors.green.shade800)),
    const SizedBox(height: 12),
    LinearProgressIndicator(value: job.progress / 100, minHeight: 6, borderRadius: BorderRadius.circular(6)),
    const SizedBox(height: 6), Text('${job.progress}% complete'),
  ])));
  Widget projects() => section([
    heading('Projects', 'Every project is its own commercial and financial workspace.',
      action: action('New project', Icons.add, () => coming('New project'))),
    searchBox('Search project, client or location'),
    choices(['All', ...ProjectStatus.values.map((s) => s.label)], status, (v) => setState(() => status = v)),
    tileGrid(data.jobs.where((j) =>
      (status == 'All' || j.status.label == status) &&
      '${j.name} ${j.id} ${j.location} ${data.clientName(j.clientId)}'.toLowerCase().contains(search)).map(projectCard)),
  ]);

  Widget jobDetail(Job job) => section([
    Align(alignment: Alignment.centerLeft, child: TextButton.icon(
      onPressed: () => navigate(1), icon: const Icon(Icons.arrow_back), label: const Text('All projects'))),
    heading(job.name, '${job.id} · ${data.clientName(job.clientId)} · ${job.location}',
      action: action('Create document', Icons.add, () => documentMenu(job))),
    panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${job.status.label} · ${job.scope}'), const SizedBox(height: 12),
      LinearProgressIndicator(value: job.progress / 100, minHeight: 6, borderRadius: BorderRadius.circular(6)),
      const SizedBox(height: 6), Text('Site progress: ${job.progress}%'),
    ])),
    panel(Row(children: [Expanded(child: Text(operations.lpo(job) == null ? 'LPO: Not received' : 'LPO received: ${operations.lpo(job)}', style: const TextStyle(fontWeight: FontWeight.w700))), TextButton(onPressed: () => editLpo(job), child: const Text('Update LPO'))])),
    choices(['Overview', 'Quotations', 'Variations', 'Invoices', 'Tax invoices', 'Payments', 'Expenses', 'Workforce', 'Files'],
      tab, (v) => setState(() => tab = v)),
    if (tab == 'Overview') ...[
      metrics([
        ('Approved contract · incl. VAT', aed(data.contract(job.id)), Icons.handshake_outlined),
        ('Invoiced · incl. VAT', aed(data.billed(job.id)), Icons.receipt_long_outlined),
        ('Received', aed(data.received(job.id)), Icons.payments_outlined),
        ('Outstanding', aed(data.outstanding(job.id)), Icons.schedule),
        ('Remaining to bill', aed(data.unbilled(job.id)), Icons.pending_actions),
        ('Recorded costs', aed(costTotal(job.id)), Icons.wallet_outlined),
      ]),
      profitPanel(job.id),
      caption('Document history'), rows(data.documents(job.id).map(docRow)),
    ] else if (tab == 'Payments') ...[
      action('Record payment', Icons.add, () => coming('Record payment')),
      rows(data.payments(job.id).map(paymentRow)),
    ] else if (tab == 'Expenses') ...[
      action('Add expense', Icons.add, () => addExpense(job.id)),
      rows(data.expenses(job.id).where((c) => c.category != 'Labour').map(costRow)),
    ] else if (tab == 'Workforce') ...[
      caption('Total labour cost: ${aed(data.expenses(job.id).where((c) => c.category == 'Labour').fold<int>(0,(s,c) => s+c.amount) + operations.labour(job.id))}'),
      rows(operations.shifts.where((s) => s.jobId == job.id).map((s) => record(operations.workers.firstWhere((e) => e.id == s.workerId).name, '${s.day} · ${operations.driverName(s.driverId)}', aed(s.cost)))),
    ] else if (tab == 'Files') ...[
      panel(const Text('No attachments in the sample project. Secure file storage is planned.')),
    ] else rows(data.documents(job.id).where((d) => d.kind == (switch (tab) {
      'Quotations' => DocKind.quotation, 'Variations' => DocKind.variation,
      'Invoices' => DocKind.invoice, _ => DocKind.taxInvoice,
    })).map(docRow)),
  ]);

  void documentMenu(Job job) => showDialog<void>(context: context, builder: (context) =>
    SimpleDialog(title: Text('Create document · ${job.id}'), children: [
      for (final label in [...DocKind.values.map((d) => d.label), 'Tax credit note', 'Payment receipt', 'Statement of account'])
        SimpleDialogOption(onPressed: () {
          Navigator.pop(context); coming(label);
        }, child: Text(label)),
    ]));

  Widget docRow(JobDoc d) => record('${d.id} · ${d.title}',
    '${d.kind.label} · ${d.status}${d.billingId == null ? "" : " · Linked to ${d.billingId}"}',
    aed(d.total), tap: () => showDialog<void>(context: context, builder: (context) =>
      AlertDialog(title: Text(d.id), content: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(d.title), Text(data.jobName(d.jobId)), const SizedBox(height: 12),
          Text('Net: ${aed(d.net)}'), Text('VAT: ${aed(d.tax)}'),
          Text('Total: ${aed(d.total)}'), Text('Status: ${d.status}'),
          const SizedBox(height: 12), const Text('Sample document — not valid for issue.'),
        ]), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))])));

  Widget paymentRow(Receipt p) => record(p.id, '${p.method} · ${p.invoiceId} · ${data.jobName(p.jobId)}', aed(p.amount));
  Widget costRow(Cost c) => record(c.title, '${c.category} · ${c.date} · ${data.jobName(c.jobId)}', aed(c.amount));

  Widget customers() => section([
    heading('Customers', 'Contact information and the complete project relationship.',
      action: action('New customer', Icons.person_add_alt, () => coming('New customer'))),
    searchBox('Search customer'),
    tileGrid(data.clients.where((c) => '${c.name} ${c.id}'.toLowerCase().contains(search)).map((c) =>
      panel(InkWell(onTap: () => setState(() => selectedClient = c), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.business, color: _accent, size: 28), const SizedBox(height: 14),
        Text(c.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
        Text(c.id), const SizedBox(height: 10),
        Text('${data.jobs.where((j) => j.clientId == c.id).length} projects'),
        Text('Outstanding: ${aed(data.jobs.where((j) => j.clientId == c.id).fold<int>(0,(s,j) => s+data.outstanding(j.id)))}'),
        const SizedBox(height: 8), TextButton(onPressed: () => statement(c), child: const Text('Statement of account')),
      ]))))),
  ]);
  Widget clientDetail(Client c) => section([
    Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => navigate(2),
      icon: const Icon(Icons.arrow_back), label: const Text('All customers'))),
    heading(c.name, '${c.id} · ${c.contact}', action: action('Statement of account', Icons.description, () => statement(c))),
    metrics([
      ('Outstanding invoices', aed(data.jobs.where((j) => j.clientId == c.id).fold(0, (s,j) => s + data.outstanding(j.id))), Icons.schedule),
      ('Payments received', aed(data.jobs.where((j) => j.clientId == c.id).fold(0, (s,j) => s + data.received(j.id))), Icons.payments),
    ]),
    caption('Project history'),
    rows(data.jobs.where((j) => j.clientId == c.id).map(jobRow)),
  ]);
  Widget finance() => section([
    heading('Finance', 'Collections, unpaid billing and recorded costs.'),
    metrics([
      ('Collected', aed(data.received()), Icons.payments),
      ('Outstanding', aed(data.outstanding()), Icons.schedule),
      ('Billed incl. VAT', aed(data.billed()), Icons.receipt_long_outlined),
      ('Billed excl. VAT', aed(data.billedNet()), Icons.receipt_long_outlined),
      ('Purchase bills incl. VAT', aed(data.costs.where((c) => c.category != 'Labour').fold<int>(0, (s,c) => s+c.gross)), Icons.receipt_long_outlined),
      ('Recorded costs', aed(costTotal()), Icons.wallet_outlined),
      ('Admin costs', aed(data.categoryCost('Admin')), Icons.business),
      ('Material costs', aed(data.categoryCost('Material')), Icons.construction),
      ('Labour costs', aed(data.categoryCost('Labour') + operations.labour()), Icons.groups),
      ('Output VAT', aed(data.outputVat()), Icons.receipt),
      ('VAT marked recoverable', aed(data.inputVat), Icons.receipt_outlined),
      ('Unbilled contracts', aed(data.unbilled()), Icons.schedule),
    ]),
    profitPanel(),
    choices(['Payments', 'Outstanding', 'Expenses'], financeTab, (v) => setState(() => financeTab = v)),
    if (financeTab == 'Payments') rows(data.payments().map(paymentRow))
    else if (financeTab == 'Expenses') ...[action('Open expense centre', Icons.arrow_forward, () => navigate(4)), rows(data.expenses().map(costRow))]
    else rows(data.jobs.where((j) => data.outstanding(j.id) > 0).map((j) =>
      record(j.name, data.clientName(j.clientId), aed(data.outstanding(j.id)), tap: () => openJob(j)))),
  ]);
  Future<void> exportAction(Future<void> Function() callback) async {
    try {
      await callback();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Export failed: $error')));
    }
  }
  Future<void> editLpo(Job job) async {
    final controller = TextEditingController(text: operations.lpo(job) ?? '');
    final value = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Record LPO reference'),
      content: TextField(controller: controller, decoration: const InputDecoration(labelText: 'LPO number (blank = not received)')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () { Navigator.pop(context, controller.text.trim()); }, child: const Text('Record'))],
    ));
    controller.dispose();
    if (value != null && mounted) setState(() => operations.lpoOverrides[job.id] = value);
  }
  void statement(Client c) {
    final jobs = data.jobs.where((j) => j.clientId == c.id).map((j) => j.id).toSet();
    final invoices = data.docs.where((d) => jobs.contains(d.jobId) && d.kind == DocKind.taxInvoice && d.status == 'Issued');
    final receipts = data.receipts.where((r) => jobs.contains(r.jobId));
    final total = invoices.fold<int>(0,(s,d) => s+d.total);
    final paid = receipts.fold<int>(0,(s,r) => s+r.amount);
    showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text('Statement of account · ${c.name}'),
      content: SizedBox(width: 560, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('DEMO ONLY · All sample transactions'),
        const SizedBox(height: 12), const Text('Issued invoices'),
        for (final d in invoices) record(d.id, data.jobName(d.jobId), aed(d.total)),
        const Divider(), const Text('Receipts'),
        for (final r in receipts) record(r.id, r.invoiceId, aed(r.amount)),
        const Divider(), Text('Billed: ${aed(total)}'), Text('Received: ${aed(paid)}'),
        Text('Outstanding: ${aed(total-paid)}', style: const TextStyle(fontWeight: FontWeight.w800)),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
        FilledButton(onPressed: () => exportAction(() => saveStatement(data,c)), child: const Text('Export demo PDF'))],
    ));
  }
  Widget expenseCenter() => section([
    heading('Expenses', 'Enter once. Allocate to a project or company overhead.',
      action: action('Add expense', Icons.add, () => addExpense())),
    metrics([
      ('Admin expenses', aed(data.categoryCost('Admin')), Icons.business),
      ('Material expenses', aed(data.categoryCost('Material')), Icons.construction),
      ('VAT marked recoverable', aed(data.inputVat), Icons.receipt_outlined),
    ]),
    panel(const Text('Admin and material purchases are separate. Attendance labour is tracked under Workforce, not as a VAT purchase. Demo edits reset when the app closes.')),
    choices(['All','Admin','Material'], expenseFilter, (v) => setState(() => expenseFilter = v)),
    Align(alignment: Alignment.centerRight, child: OutlinedButton.icon(onPressed: exportPeriod, icon: const Icon(Icons.download), label: const Text('Export VAT expense Excel'))),
    rows(data.costs.where((c) => c.category != 'Labour' && (expenseFilter == 'All' || c.category == expenseFilter)).map(costRow)),
  ]);
  Future<void> exportPeriod() async {
    final now = uaeToday();
    final range = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime(now.year+2),
      initialDateRange: DateTimeRange(start: DateTime(now.year,now.month), end: DateTime(now.year,now.month+1,0)));
    if (range != null && mounted) {
      await exportAction(() => saveExpenses(data, dayKey(range.start), dayKey(range.end)));
    }
  }
  Future<void> addExpense([String? project]) async {
    final form = GlobalKey<FormState>();
    final title = TextEditingController(), net = TextEditingController(), vat = TextEditingController(text:'0');
    final supplier = TextEditingController(), reference = TextEditingController(), trn = TextEditingController();
    String category = 'Material', jobId = project ?? '', date = dayKey(uaeToday());
    bool recoverable = false;
    final expense = await showDialog<Cost>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, refresh) => AlertDialog(
      title: const Text('Add demo expense'),
      content: SizedBox(width: 460, child: SingleChildScrollView(child: Form(key: form, child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Sample data only. Do not enter company records.'), const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: category, decoration: const InputDecoration(labelText: 'Expense category'),
            items: ['Admin','Material'].map((s) => DropdownMenuItem(value:s,child:Text(s))).toList(),
            onChanged: (s) => refresh(() => category=s!)),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(value: jobId, isExpanded:true, decoration: const InputDecoration(labelText:'Allocate to'),
            items: [const DropdownMenuItem(value:'',child:Text('Company overhead')), ...data.jobs.map((j) => DropdownMenuItem(value:j.id,child:Text(j.name)))],
            onChanged: (s) => refresh(() => jobId=s!)),
          const SizedBox(height:10),
          TextButton.icon(onPressed: () async {
            final picked=await showDatePicker(context: context, initialDate: DateTime.parse(date), firstDate:DateTime(2020),lastDate:DateTime(DateTime.now().year+2));
            if (picked != null && context.mounted) refresh(() => date=dayKey(picked));
          },icon:const Icon(Icons.calendar_today),label:Text(date)),
          for (final field in [(title,'Description'),(supplier,'Supplier'),(reference,'Invoice reference'),(trn,'Supplier TRN')]) ...[
            const SizedBox(height:10), TextFormField(controller:field.$1,decoration:InputDecoration(labelText:field.$2),
              validator: (v) => field.$1 == title && (v == null || v.trim().isEmpty) ? 'Required' : null),
          ],
          for (final field in [(net,'Net amount AED'),(vat,'VAT amount AED')]) ...[
            const SizedBox(height:10), TextFormField(controller:field.$1,keyboardType:const TextInputType.numberWithOptions(decimal:true),
              decoration:InputDecoration(labelText:field.$2),validator:(v) => parseFils(v ?? '') == null || (field.$1 == net && parseFils(v ?? '') == 0) ? 'Enter a valid AED amount' : null),
          ],
          CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('VAT marked recoverable (review required)'),
            value:recoverable,onChanged:(v) => refresh(() => recoverable=v ?? false)),
        ],
      )))),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child:const Text('Cancel')),
        FilledButton(onPressed: () {
          if (!(form.currentState?.validate() ?? false)) return;
          if (recoverable && (reference.text.trim().isEmpty || !RegExp(r'^\d{15}$').hasMatch(trn.text.trim()))) {
            ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content:Text('Enter a supplier invoice reference and 15-digit TRN before marking VAT recoverable.'))); return;
          }
          Navigator.pop(dialogContext, Cost(title.text.trim(),jobId,parseFils(net.text)!,category:category,date:date,
            supplier:supplier.text.trim(),reference:reference.text.trim(),trn:trn.text.trim(),vat:parseFils(vat.text)!,recoverable:recoverable));
        },child:const Text('Add demo expense'))],
    )));
    for(final c in [title,net,vat,supplier,reference,trn]) { c.dispose(); }
    if(expense != null && mounted) setState(() => data.costs.add(expense));
  }
  Widget workforce() {
    final today = dayKey(uaeToday());
    final tomorrow = dayKey(uaeToday().add(const Duration(days: 1)));
    final rosterDay = rosterTomorrow ? tomorrow : today;
    final employee = operations.workers[previewWorker];
    final driver = operations.drivers[previewDriver];
    final currentSite = operations.assignment(employee.id, today);
    final nextSite = operations.assignment(employee.id, tomorrow);
    final attendance = operations.attendance(employee.id, today);
    final crew = operations.workers.where((w) => operations.assignedDriver(w.id, today) == driver.id).toList();
    return section([
      heading('Workforce', 'Drivers record attendance; supervisors arrange site and driver allocations.'),
      metrics([
        ('Sample employees', '${operations.workers.length}', Icons.groups),
        ('Present today', '${operations.shifts.where((s) => s.day == today && s.present).length}', Icons.check_circle_outline),
        ('Allocated labour cost', aed(operations.labour()), Icons.payments_outlined),
      ]),
      panel(const Text('Demo role previews only. Driver, supervisor and employee permissions will be enforced by secure login in the backend. Changes reset on restart.')),
      choices(['Attendance','Site assignments','Employee preview'], workforceTab, (v) => setState(() => workforceTab = v)),
      if (workforceTab == 'Attendance') ...[
        caption('Driver attendance · $today'),
        panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Select demo driver'),
          DropdownButton<int>(value: previewDriver, isExpanded: true,
            items: [for (var i = 0; i < operations.drivers.length; i++)
              DropdownMenuItem(value: i, child: Text(operations.drivers[i].name))],
            onChanged: (v) => setState(() => previewDriver = v!)),
          Text('${crew.length} workers assigned to this driver'),
        ])),
        rows(crew.map((e) {
          final shift = operations.attendance(e.id, today);
          final site = operations.assignment(e.id, today);
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(e.name),
            subtitle: Text('${data.jobName(site)} · ${shift == null ? "Not marked" : shift.present ? "Present" : "Absent"}'),
            trailing: Wrap(spacing: 4, children: [
              TextButton(onPressed: () => setState(() { operations.markByDriver(driver.id,e.id,today,true); }), child: const Text('Present')),
              TextButton(onPressed: () => setState(() { operations.markByDriver(driver.id,e.id,today,false); }), child: const Text('Absent')),
            ]),
          );
        }), empty: 'No workers assigned. In Site assignments, select Today and allocate a project and driver.'),
      ] else if (workforceTab == 'Site assignments') ...[
        choices(['Today','Tomorrow'], rosterTomorrow ? 'Tomorrow' : 'Today',
          (v) => setState(() => rosterTomorrow = v == 'Tomorrow')),
        caption('Supervisor site roster · $rosterDay'),
        rows(operations.workers.map((e) {
          final site = operations.assignment(e.id, rosterDay);
          final locked = operations.attendance(e.id, rosterDay) != null;
          return record(e.name, site.isEmpty ? 'Not assigned' :
            '${data.jobName(site)} · ${operations.driverName(operations.assignedDriver(e.id, rosterDay))}',
            locked ? 'Attendance marked' : 'Assign', tap: locked ? null : () => assignWorker(e, rosterDay));
        })),
      ] else ...[
        caption('Employee portal preview — read only'),
        panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButton<int>(value: previewWorker, isExpanded: true,
            items: [for (var i = 0; i < operations.workers.length; i++)
              DropdownMenuItem(value: i, child: Text(operations.workers[i].name))],
            onChanged: (v) => setState(() => previewWorker = v!)),
          const SizedBox(height: 12), Text(employee.trade),
          const SizedBox(height: 16), const Text('Today’s site'),
          Text(currentSite.isEmpty ? 'Awaiting supervisor assignment' : data.jobName(currentSite)),
          if (currentSite.isNotEmpty) Text('Driver: ${operations.driverName(operations.assignedDriver(employee.id,today))}'),
          const SizedBox(height: 12),
          Text(attendance == null ? 'Attendance not marked' : attendance.present ? 'Present · marked by driver' : 'Absent · marked by driver'),
          const SizedBox(height: 16), const Text('Tomorrow’s site'),
          Text(nextSite.isEmpty ? 'Awaiting supervisor assignment' : data.jobName(nextSite)),
          if (nextSite.isNotEmpty) ...[
            Text(data.jobs.firstWhere((j) => j.id == nextSite).location),
            Text('Driver: ${operations.driverName(operations.assignedDriver(employee.id,tomorrow))}'),
          ],
          const SizedBox(height: 6), Text(tomorrow, style: const TextStyle(color: _muted)),
        ])),
      ],
    ]);
  }
  Future<void> assignWorker(Worker employee, String day) async {
    String job = operations.assignment(employee.id, day);
    String driver = operations.assignedDriver(employee.id, day);
    final save = await showDialog<bool>(context: context, builder: (dialogContext) =>
      StatefulBuilder(builder: (context, refresh) => AlertDialog(
        title: Text('Assign site · ${employee.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(value: job, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Assigned project'),
            items: [const DropdownMenuItem(value: '', child: Text('Not assigned')),
              ...data.jobs.map((j) => DropdownMenuItem(value: j.id, child: Text(j.name)))],
            onChanged: (v) => refresh(() => job = v!)),
          const SizedBox(height: 12),
          if (job.isNotEmpty) DropdownButtonFormField<String>(value: driver, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Attendance driver'),
            items: [const DropdownMenuItem(value: '', child: Text('Select driver')),
              ...operations.drivers.map((d) => DropdownMenuItem(value: d.id, child: Text(d.name)))],
            onChanged: (v) => refresh(() => driver = v!)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: job.isNotEmpty && driver.isEmpty ? null : () => Navigator.pop(dialogContext, true),
            child: const Text('Save assignment'))],
      )));
    if (save == true && mounted) {
      setState(() { operations.assign(employee.id, day, job, driver); });
    }
  }
  Widget documents() => section([
    heading('Documents', 'Find any quotation, variation or invoice across projects.'),
    searchBox('Search number, description or project'),
    choices(['All', ...DocKind.values.map((d) => d.label)], docFilter, (v) => setState(() => docFilter = v)),
    rows(data.docs.where((d) => (docFilter == 'All' || d.kind.label == docFilter) &&
      '${d.id} ${d.title} ${data.jobName(d.jobId)}'.toLowerCase().contains(search)).map(docRow)),
  ]);
  Widget reports() => section([
    heading('Reports', 'Project financial summaries — sample operational figures.'),
    rows(data.jobs.map((j) => record(j.name,
      'Contract ${aed(data.contract(j.id))} · Costs ${aed(costTotal(j.id))}',
      aed(data.outstanding(j.id)), tap: () => openJob(j)))),
    panel(const Text('Amounts are illustrative. This is not a VAT return, profit and loss statement, or complete accounting ledger.')),
  ]);
  Widget settings() => section([
    heading('Settings', 'Company identity and workspace configuration.'),
    panel(const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('AL MASKAN PLASTER & TILES CONT L.L.C.SP', style: TextStyle(fontWeight: FontWeight.w700)),
      SizedBox(height: 8), Text('Sharjah, United Arab Emirates'), Text('Currency: AED'),
      SizedBox(height: 12), Text('Design preview. Authentication, company logo, document templates and backups are not connected yet.'),
    ])),
  ]);
}
