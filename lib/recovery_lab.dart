import 'dart:async';

import 'package:flutter/material.dart';

import 'incident_monitor.dart';
import 'operation_recovery.dart';

void main() {
  const enabled = bool.fromEnvironment('ERP_RECOVERY_LAB');
  final connected = enabled && configureMonitoring(
    dsn: const String.fromEnvironment('SENTRY_DSN'),
    environment: 'local',
    demo: false,
  );
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xff14664f), useMaterial3: true),
    home: enabled
        ? RecoveryLab(monitoringConfigured: connected)
        : const Scaffold(body: Center(child: Text('Recovery exercise disabled'))),
  ));
}

enum RecoveryScenario {
  interruptedRead('Connection interrupted while loading'),
  lostResponse('Save response lost after issuance'),
  retryIssue('Temporary interruption before issuance'),
  unavailable('Server unavailable during verification'),
  changed('Document changed before recovery');

  const RecoveryScenario(this.label);
  final String label;
}

Map<String, dynamic> fictionalDraft() => {
  'id': 'fictional-invoice',
  'company_id': 1,
  'project_id': 'fictional-project',
  'kind': 'invoice',
  'net_fils': 84000,
  'vat_fils': 4200,
  'total_fils': 88200,
  'status': 'draft',
  'version': 1,
  'lines': [{'description': 'Fictional service', 'amount': 84000}],
};

class RecoveryExerciseResult {
  const RecoveryExerciseResult(this.outcome, this.reads, this.writes, this.issued);
  final IssueOutcome outcome;
  final int reads, writes, issued;
}

Future<RecoveryExerciseResult> runRecoveryExercise(RecoveryScenario scenario) async {
  final draft = fictionalDraft();
  final stored = fictionalDraft();
  var writes = 0, reads = 0, issued = 0;
  Future<void> wait(Duration _) async {}
  const operation = ErpOperation.recoveryExercise;
  if (scenario == RecoveryScenario.interruptedRead) {
    await recoverRead(() async {
      reads++;
      if (reads == 1) throw TimeoutException('Synthetic read failure');
      return stored;
    }, operation: operation, wait: wait);
  }
  final outcome = await issueWithRecovery(
    draft: draft,
    contentKeys: const ['lines', 'total_fils'],
    operation: operation,
    wait: wait,
    lookup: () async {
      reads++;
      if (scenario == RecoveryScenario.unavailable) {
        throw TimeoutException('Synthetic verification failure');
      }
      return Map<String, dynamic>.from(stored);
    },
    issue: () async {
      writes++;
      if (scenario == RecoveryScenario.unavailable) {
        throw TimeoutException('Synthetic write interruption');
      }
      if (scenario == RecoveryScenario.changed) {
        stored['version'] = 2;
        throw TimeoutException('Synthetic concurrent edit');
      }
      if (scenario == RecoveryScenario.retryIssue && writes == 1) {
        throw TimeoutException('Synthetic interruption before write');
      }
      // The fictional store simulates the database's version/status guard.
      if (stored['version'] != draft['version'] || stored['status'] != 'draft') {
        throw StateError('Version conflict');
      }
      stored['status'] = 'issued';
      stored['version'] = 2;
      issued++;
      if (scenario == RecoveryScenario.lostResponse) {
        throw TimeoutException('Synthetic lost response');
      }
    },
  );
  return RecoveryExerciseResult(outcome, reads, writes, issued);
}

class RecoveryLab extends StatefulWidget {
  const RecoveryLab({super.key, this.monitoringConfigured = false});
  final bool monitoringConfigured;

  @override
  State<RecoveryLab> createState() => _RecoveryLabState();
}

class _RecoveryLabState extends State<RecoveryLab> {
  var scenario = RecoveryScenario.interruptedRead;
  RecoveryExerciseResult? result;
  bool busy = false;

  Future<void> run() async {
    setState(() { busy = true; result = null; });
    try {
      final value = await runRecoveryExercise(scenario);
      if (mounted) setState(() => result = value);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = result;
    return Scaffold(
      appBar: AppBar(title: const Text('InfitBooks recovery exercise')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Practice a technical failure', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 12),
                const Text('Fictional invoice only. No database, customer records or e-invoicing provider is connected.'),
                const SizedBox(height: 12),
                Text(widget.monitoringConfigured
                    ? 'Sentry configured. Check your dashboard for recoveryExercise.'
                    : 'Sentry not configured. Recovery still works locally.'),
                const SizedBox(height: 24),
                const Card(child: Padding(padding: EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('TEST INVOICE'),
                    Text('Net AED 840.00 · VAT AED 42.00'),
                    Text('Total AED 882.00', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22)),
                  ]),
                )),
                const SizedBox(height: 16),
                DropdownButtonFormField<RecoveryScenario>(
                  value: scenario,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Simulated problem', border: OutlineInputBorder()),
                  items: [for (final s in RecoveryScenario.values) DropdownMenuItem(value: s, child: Text(s.label))],
                  onChanged: busy ? null : (s) {
                    if (s != null) setState(() { scenario = s; result = null; });
                  },
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: busy ? null : run,
                  child: Text(busy ? 'Checking…' : 'Save fictional invoice')),
                if (r != null) ...[
                  const SizedBox(height: 24),
                  Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.outcome == IssueOutcome.issued
                          ? 'Recovered — invoice saved'
                          : 'Stopped safely — save not confirmed',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      Text(r.outcome == IssueOutcome.issued
                          ? 'No duplicate invoice was issued.'
                          : 'The entries are retained. Check the original document before retrying.'),
                      const SizedBox(height: 8),
                      Text('Read attempts: ${r.reads}'),
                      Text('Issue attempts: ${r.writes}'),
                      Text('Invoices issued: ${r.issued}'),
                    ],
                  ))),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
