// Illustrative data only. Amounts are integer fils, not floating-point AED.
enum DocKind { quotation, variation, invoice, taxInvoice }
enum ProjectStatus { enquiry, ongoing, onHold, completed }

extension DocKindLabel on DocKind {
  String get label => switch (this) {
    DocKind.quotation => 'Quotation',
    DocKind.variation => 'Variation quotation',
    DocKind.invoice => 'Invoice / claim',
    DocKind.taxInvoice => 'Tax invoice',
  };
}
extension ProjectStatusLabel on ProjectStatus {
  String get label => switch (this) {
    ProjectStatus.enquiry => 'Enquiry',
    ProjectStatus.ongoing => 'Ongoing',
    ProjectStatus.onHold => 'On hold',
    ProjectStatus.completed => 'Completed',
  };
}

class Client {
  final String id, name, contact;
  const Client(this.id, this.name, this.contact);
}

class Job {
  final String id, name, clientId, location, scope;
  final ProjectStatus status;
  final int progress;
  final String? lpo;
  const Job(this.id, this.name, this.clientId, this.location, this.scope,
      this.status, this.progress, {this.lpo});
}

class JobDoc {
  final String id, jobId, title, status;
  final DocKind kind;
  final int net, tax;
  final String? billingId;
  const JobDoc(this.id, this.jobId, this.title, this.kind, this.status,
      this.net, this.tax, {this.billingId});
  int get total => net + tax;
  bool get approved => status == 'Approved';
}

class Receipt {
  final String id, jobId, invoiceId, method;
  final int amount;
  const Receipt(this.id, this.jobId, this.invoiceId, this.method, this.amount);
}

class Cost {
  final String title, jobId, category, date, supplier, reference, trn;
  final int net, vat;
  final bool recoverable;
  const Cost(this.title, this.jobId, this.net, {
    this.category = 'Material', this.date = '2026-12-01',
    this.supplier = '', this.reference = '', this.trn = '',
    this.vat = 0, this.recoverable = false,
  });
  int get amount => net + (recoverable ? 0 : vat);
  int get gross => net + vat;
}

String aed(int fils) {
  final absolute = fils.abs();
  final digits = (absolute ~/ 100).toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return 'AED ${fils < 0 ? '-' : ''}$out.${(absolute % 100).toString().padLeft(2, '0')}';
}

class DemoData {
  final clients = <Client>[
    const Client('C-001', 'Sample Main Contractor', 'Project office'),
    const Client('C-002', 'Sample Private Client', 'Site contact'),
  ];
  final jobs = <Job>[
    const Job('PRJ-001', 'Villa ceiling works', 'C-001', 'Sharjah',
        'Gypsum ceiling and partition works', ProjectStatus.ongoing, 65, lpo: 'LPO-DEMO-001'),
    const Job('PRJ-002', 'Office fit-out', 'C-001', 'Dubai',
        'Ceiling, bulkhead and finishing', ProjectStatus.ongoing, 30),
    const Job('PRJ-003', 'Residential extension', 'C-002', 'Ajman',
        'Gypsum partition and ceiling', ProjectStatus.enquiry, 0),
  ];
  final docs = <JobDoc>[
    const JobDoc('QT-001', 'PRJ-001', 'Original ceiling works', DocKind.quotation, 'Approved', 10000000, 500000),
    const JobDoc('VQ-001', 'PRJ-001', 'Additional partitions', DocKind.variation, 'Approved', 1500000, 75000),
    const JobDoc('VQ-002', 'PRJ-001', 'Additional bulkhead', DocKind.variation, 'Sent', 500000, 25000),
    const JobDoc('INV-001', 'PRJ-001', 'Advance payment claim', DocKind.invoice, 'Linked', 3000000, 150000, billingId: 'TI-001'),
    const JobDoc('TI-001', 'PRJ-001', 'Advance billing', DocKind.taxInvoice, 'Issued', 3000000, 150000),
    const JobDoc('TI-002', 'PRJ-001', 'Progress billing', DocKind.taxInvoice, 'Issued', 5000000, 250000),
    const JobDoc('QT-002', 'PRJ-002', 'Office fit-out works', DocKind.quotation, 'Approved', 8500000, 425000),
    const JobDoc('TI-003', 'PRJ-002', 'Advance billing', DocKind.taxInvoice, 'Issued', 2000000, 100000),
    const JobDoc('QT-003', 'PRJ-003', 'Residential works', DocKind.quotation, 'Sent', 4500000, 225000),
  ];
  final receipts = <Receipt>[
    const Receipt('REC-001', 'PRJ-001', 'TI-001', 'Bank transfer', 3150000),
    const Receipt('REC-002', 'PRJ-001', 'TI-002', 'Bank transfer', 3350000),
    const Receipt('REC-003', 'PRJ-002', 'TI-003', 'Cash', 1000000),
  ];
  final costs = <Cost>[
    const Cost('Gypsum boards and channels', 'PRJ-001', 2800000, vat: 140000, recoverable: true, supplier: 'Sample supplier', reference: 'DEMO-001'),
    const Cost('Earlier recorded labour', 'PRJ-001', 1500000, category: 'Labour'),
    const Cost('Materials', 'PRJ-002', 1200000, vat: 60000, recoverable: true, supplier: 'Sample supplier', reference: 'DEMO-002'),
    const Cost('Office utilities', '', 45000, category: 'Admin', supplier: 'Sample utility', reference: 'DEMO-004'),
  ];

  Iterable<JobDoc> documents([String? jobId]) =>
      docs.where((d) => jobId == null || d.jobId == jobId);
  Iterable<Receipt> payments([String? jobId]) =>
      receipts.where((p) => jobId == null || p.jobId == jobId);
  Iterable<Cost> expenses([String? jobId]) =>
      costs.where((c) => jobId == null || c.jobId == jobId);
  String clientName(String id) => clients.firstWhere((c) => c.id == id).name;
  String jobName(String id) => id.isEmpty ? 'Company overhead' :
      jobs.firstWhere((j) => j.id == id).name;
  int contract([String? jobId]) => documents(jobId)
      .where((d) => d.approved && (d.kind == DocKind.quotation || d.kind == DocKind.variation))
      .fold(0, (s, d) => s + d.total);
  // Only issued tax invoices are billable in this demo dataset; linked claims
  // are never counted twice. Production billing rules need separate validation.
  int billed([String? jobId]) => documents(jobId)
      .where((d) => d.kind == DocKind.taxInvoice && d.status == 'Issued')
      .fold(0, (s, d) => s + d.total);
  int received([String? jobId]) => payments(jobId).fold(0, (s, p) => s + p.amount);
  int spent([String? jobId]) => expenses(jobId).fold(0, (s, c) => s + c.amount);
  int billedNet([String? jobId]) => documents(jobId)
      .where((d) => d.kind == DocKind.taxInvoice && d.status == 'Issued')
      .fold(0, (s, d) => s + d.net);
  int outputVat([String? jobId]) => billed(jobId) - billedNet(jobId);
  int categoryCost(String category) => costs.where((c) => c.category == category)
      .fold(0, (s, c) => s + c.amount);
  int get inputVat => costs.where((c) => c.recoverable).fold(0, (s,c) => s + c.vat);
  int outstanding([String? jobId]) => billed(jobId) - received(jobId);
  int unbilled([String? jobId]) => contract(jobId) - billed(jobId);
}
