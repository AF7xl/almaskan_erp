import 'package:flutter/material.dart';
import 'demo_data.dart';

const _ink = Color(0xFF183A36);
const _accent = Color(0xFFB98A52);
const _muted = Color(0xFF65746F);
const _nav = ['Dashboard', 'Projects', 'Customers', 'Finance', 'Documents', 'Reports', 'Settings'];
const _icons = [Icons.space_dashboard_outlined, Icons.folder_open_outlined,
  Icons.groups_outlined, Icons.account_balance_wallet_outlined,
  Icons.description_outlined, Icons.bar_chart_outlined, Icons.settings_outlined];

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
            Text('PROJECT WORKSPACE', style: TextStyle(color: Color(0xFFB9CBC3), fontSize: 9, letterSpacing: 1.1)),
          ])),
        ])),
      Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
        for (var i = 0; i < _nav.length; i++)
          Padding(padding: const EdgeInsets.only(bottom: 5), child: Material(
            color: i == page ? const Color(0xFF31544E) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              leading: Icon(_icons[i], color: i == page ? const Color(0xFFF0C88C) : const Color(0xFFB9CBC3)),
              title: Text(_nav[i], style: const TextStyle(color: Colors.white, fontSize: 14)),
              selected: i == page,
              onTap: () { if (close) Navigator.pop(context); navigate(i); },
            ),
          )),
      ])),
      const Padding(padding: EdgeInsets.all(22), child: Text('Internal company software\nDesign preview · 0.1', style: TextStyle(color: Color(0xFFB9CBC3), fontSize: 11, height: 1.6))),
    ])),
  );

  Widget content() => switch (page) {
    0 => dashboard(),
    1 => selectedJob == null ? projects() : jobDetail(selectedJob!),
    2 => selectedClient == null ? customers() : clientDetail(selectedClient!),
    3 => finance(),
    4 => documents(),
    5 => reports(),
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
      border: Border.all(color: const Color(0xFFE2E7E1))),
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
      ('Recorded expenses', aed(data.spent()), Icons.account_balance_wallet_outlined),
    ]),
    caption('Ongoing projects'),
    rows(data.jobs.where((j) => j.status == ProjectStatus.ongoing).map(jobRow)),
    caption('Needs attention'),
    rows(data.docs.where((d) => d.status == 'Sent').map((d) =>
      record(d.title, '${data.jobName(d.jobId)} · Awaiting approval', aed(d.total),
        tap: () => openJob(data.jobs.firstWhere((j) => j.id == d.jobId))))),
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

  Widget projects() => section([
    heading('Projects', 'Every project is its own commercial and financial workspace.',
      action: action('New project', Icons.add, () => coming('New project'))),
    searchBox('Search project, client or location'),
    choices(['All', ...ProjectStatus.values.map((s) => s.label)], status, (v) => setState(() => status = v)),
    rows(data.jobs.where((j) =>
      (status == 'All' || j.status.label == status) &&
      '${j.name} ${j.id} ${j.location} ${data.clientName(j.clientId)}'.toLowerCase().contains(search)).map(jobRow)),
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
    choices(['Overview', 'Quotations', 'Variations', 'Invoices', 'Tax invoices', 'Payments', 'Expenses', 'Files'],
      tab, (v) => setState(() => tab = v)),
    if (tab == 'Overview') ...[
      metrics([
        ('Approved contract · incl. VAT', aed(data.contract(job.id)), Icons.handshake_outlined),
        ('Invoiced · incl. VAT', aed(data.billed(job.id)), Icons.receipt_long_outlined),
        ('Received', aed(data.received(job.id)), Icons.payments_outlined),
        ('Outstanding', aed(data.outstanding(job.id)), Icons.schedule),
        ('Remaining to bill', aed(data.unbilled(job.id)), Icons.pending_actions),
        ('Recorded costs', aed(data.spent(job.id)), Icons.wallet_outlined),
      ]),
      caption('Document history'), rows(data.documents(job.id).map(docRow)),
    ] else if (tab == 'Payments') ...[
      action('Record payment', Icons.add, () => coming('Record payment')),
      rows(data.payments(job.id).map(paymentRow)),
    ] else if (tab == 'Expenses') ...[
      action('Add expense', Icons.add, () => coming('Add expense')),
      rows(data.expenses(job.id).map(costRow)),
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
  Widget costRow(Cost c) => record(c.title, data.jobName(c.jobId), aed(c.amount));

  Widget customers() => section([
    heading('Customers', 'Contact information and the complete project relationship.',
      action: action('New customer', Icons.person_add_alt, () => coming('New customer'))),
    searchBox('Search customer'),
    rows(data.clients.where((c) => '${c.name} ${c.id}'.toLowerCase().contains(search)).map((c) =>
      record(c.name, '${c.id} · ${data.jobs.where((j) => j.clientId == c.id).length} projects', '',
        tap: () => setState(() => selectedClient = c)))),
  ]);
  Widget clientDetail(Client c) => section([
    Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => navigate(2),
      icon: const Icon(Icons.arrow_back), label: const Text('All customers'))),
    heading(c.name, '${c.id} · ${c.contact}'),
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
      ('Expenses', aed(data.spent()), Icons.wallet_outlined),
    ]),
    choices(['Payments', 'Outstanding', 'Expenses'], financeTab, (v) => setState(() => financeTab = v)),
    if (financeTab == 'Payments') rows(data.payments().map(paymentRow))
    else if (financeTab == 'Expenses') rows(data.expenses().map(costRow))
    else rows(data.jobs.where((j) => data.outstanding(j.id) > 0).map((j) =>
      record(j.name, data.clientName(j.clientId), aed(data.outstanding(j.id)), tap: () => openJob(j)))),
  ]);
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
      'Contract ${aed(data.contract(j.id))} · Costs ${aed(data.spent(j.id))}',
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
