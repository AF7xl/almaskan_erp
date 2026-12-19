import 'package:flutter/material.dart';

import 'incident_monitor.dart';

/// SPECIFICATION: a list can be empty; the user should see 'No practice items'.
/// This standalone exercise intentionally contains a real empty-list defect.
/// Do not import this file from the ERP or deploy this lab.
String firstPracticeItem(List<String> items) =>
    items.isEmpty ? 'No practice items' : items.first;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('ERP_REPAIR_LAB');
  final connected = enabled && configureMonitoring(
    dsn: const String.fromEnvironment('SENTRY_DSN'),
    environment: 'local',
    demo: false,
  );
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: enabled
        ? RepairLab(monitoringConfigured: connected)
        : const Scaffold(body: Center(child: Text('Repair exercise disabled'))),
  ));
}

class RepairLab extends StatefulWidget {
  const RepairLab({super.key, this.monitoringConfigured = false});
  final bool monitoringConfigured;

  @override
  State<RepairLab> createState() => _RepairLabState();
}

class _RepairLabState extends State<RepairLab> {
  String result = 'Ready to test';

  void loadItems(List<String> items) {
    try {
      final label = firstPracticeItem(items);
      setState(() => result = label);
    } catch (error, stack) {
      reportFailure(ErpOperation.repairExercise, error, stack);
      setState(() => result = 'Practice failed — incident sent if monitoring is configured.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('InfitBooks isolated repair exercise')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Fictional checklist only. No accounts, database, payments or e-invoicing.'),
              const SizedBox(height: 12),
              Text(widget.monitoringConfigured
                  ? 'Sentry configured. Look for repairExercise.'
                  : 'Sentry not configured. The local exercise can still run.'),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => loadItems(const ['Practice item A']),
                child: const Text('Load practice items'),
              ),
              OutlinedButton(
                onPressed: () => loadItems(const []),
                child: const Text('Load empty checklist'),
              ),
              const SizedBox(height: 20),
              Text(result, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    ),
  );
}
