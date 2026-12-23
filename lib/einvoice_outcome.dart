/// Customer wording only. A label never authorizes a financial action.
String deliveryLabel(Object? value) => switch (value) {
  'forwarded' => 'Forwarded to buyer',
  'delivered_confirmed' => 'Delivery confirmed',
  'not_applicable' => 'No delivery required',
  'sent' || 'received_by_ap' => 'Awaiting delivery confirmation',
  'queued' || 'retrying' || 'sending' => 'Sending',
  'rejected' => 'Delivery rejected',
  'attention_required' || 'failed' => 'Delivery needs attention',
  _ => 'Delivery unconfirmed',
};

String reportingLabel(Object? value) => switch (value) {
  'reported' || 'simulated_reported' => 'Reported',
  'reporting' || 'simulated_reporting' => 'Processing',
  'not_reported' => 'Not reported',
  'rejected' || 'simulated_rejected' => 'Rejected',
  'withdrawn' || 'simulated_withdrawn' => 'Withdrawn',
  'unresolved' || 'simulated_unresolved' || 'unexpected' => 'Needs review',
  _ => 'Unconfirmed',
};

enum InvoiceTone { neutral, waiting, positive, attention }

typedef InvoiceSummary = ({String title, String hint, InvoiceTone tone});

InvoiceSummary practiceSummary(Map row, {required bool currentValidation}) {
  const attention = InvoiceTone.attention;
  const waiting = InvoiceTone.waiting;
  const positive = InvoiceTone.positive;
  final status = row['status'];
  if (status == 'uncertain' || status == 'submitting') {
    return (title:'Checking submission', hint:'Look up the original submission. Do not send it again.', tone:attention);
  }
  if (row['connection_matches'] != true) {
    return (title:'View only', hint:'This copy belongs to a different connection.', tone:InvoiceTone.neutral);
  }
  if (status == 'invalid' && row['scenario'] == 'directory_unavailable' &&
      row['validation_warnings'] is List && (row['validation_warnings'] as List).contains('smp_unavailable')) {
    return (title:'Practice complete', hint:'The buyer could not be found. Sending was safely blocked.', tone:positive);
  }
  if (status == 'draft' || (status == 'validated' && !currentValidation)) {
    return (title:'Draft', hint:'Check the details before sending.', tone:InvoiceTone.neutral);
  }
  if (status == 'invalid') {
    return (title:'Check again', hint:'We could not validate this copy. Check the original details and try again.', tone:attention);
  }
  if (status == 'validated') {
    return (title:'Ready to send', hint:'Review the amount and confirm when ready.', tone:positive);
  }
  if (status != 'accepted') {
    return (title:'Status unavailable', hint:'Refresh this list before continuing.', tone:attention);
  }
  final reason = row['tracking_reason'];
  final delivery = row['delivery_status'];
  if (row['xml_status'] == 'mismatch' || row['amount_status'] == 'mismatch' ||
      const ['amount_mismatch','amount_conflict','currency_conflict'].contains(reason)) {
    return (title:'Check invoice details', hint:'The invoice or amount differs from the saved copy. Do not resend.', tone:attention);
  }
  if (const ['identity_conflict','duplicate_match','missing_identity'].contains(reason)) {
    return (title:'Could not match this invoice', hint:'Contact InfitBooks support before continuing. Do not resend.', tone:attention);
  }
  if (row['tracking_state'] == 'needs_review' || row['submission_status'] == 'failed' ||
      row['provider_document_status'] == 'failed' ||
      const ['failed','rejected','attention_required'].contains(delivery) ||
      const ['unexpected','simulated_rejected','simulated_withdrawn','simulated_unresolved'].contains(row['tax_observation'])) {
    return (title:'Needs review', hint:'Review the delivery and test report below. Do not resend.', tone:attention);
  }
  if (reason == 'report_pending') {
    return (title:'Processing', hint:'Waiting for the simulated tax report.', tone:waiting);
  }
  if (row['tracking_state'] == 'unavailable') {
    final hint = switch (reason) {
      'permission' => 'Check your connection and access to this business.',
      'rate_limit' => 'Wait a minute, then check again.',
      'not_found' => 'The submission is still being processed. Check again shortly.',
      'missing_amount' => 'The amount is still unconfirmed. Check again shortly.',
      _ => 'We could not confirm the latest result. Try Check status again.',
    };
    return (title:'Submitted · awaiting update', hint:'$hint Do not resend.', tone:waiting);
  }
  if (row['tracking_state'] != 'verified' || row['amount_status'] != 'total_matched') {
    return (title:'Submitted', hint:'Waiting for the delivery and amount checks.', tone:waiting);
  }
  if (delivery == 'forwarded') {
    return (title:'Forwarded', hint:'The buyer’s provider forwarded the test invoice. Buyer receipt is unconfirmed.', tone:positive);
  }
  if (delivery == 'delivered_confirmed') {
    return (title:'Delivered', hint:'The test invoice reached the simulated buyer.', tone:positive);
  }
  if (delivery == 'not_applicable' && row['scenario'] == 'reporting_only') {
    return (title:'Report only', hint:'No buyer delivery is expected for this exercise.', tone:InvoiceTone.neutral);
  }
  return (title:'In progress', hint:deliveryLabel(delivery), tone:waiting);
}

String checkedTime(Object? raw) {
  final time = DateTime.tryParse(raw?.toString() ?? '')?.toUtc().add(const Duration(hours:4));
  if (time == null) return 'Not checked yet';
  String two(int i) => i.toString().padLeft(2,'0');
  return '${two(time.day)}/${two(time.month)}/${time.year} · ${two(time.hour)}:${two(time.minute)} UAE';
}

enum PracticeBucket { draft, pending, delivered, failed, review, reportOnly, viewOnly }

/// Mutually exclusive outcome groups. Unconfirmed is not failed.
PracticeBucket practiceBucket(Map row) {
  if(row['connection_matches']!=true)return PracticeBucket.viewOnly;
  final state=row['status'];
  if(state=='accepted' && (row['submission_status']=='failed' ||
    row['provider_document_status']=='failed' ||
    const ['rejected','failed'].contains(row['delivery_status']) ||
    row['tax_observation']=='simulated_rejected')) {
    return PracticeBucket.failed;
  }
  final summary=practiceSummary(row,currentValidation:row['validation_current']==true&&
    row['validation_contract_version']==2&&row['revision'] is int&&row['scenario']!='directory_unavailable');
  if(summary.tone==InvoiceTone.attention)return PracticeBucket.review;
  if(state!='accepted')return PracticeBucket.draft;
  if(summary.title=='Delivered'||summary.title=='Forwarded')return PracticeBucket.delivered;
  if(summary.title=='Report only')return PracticeBucket.reportOnly;
  return PracticeBucket.pending;
}
