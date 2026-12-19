import 'dart:async';

import 'package:almaskan_erp/incident_monitor.dart';
import 'package:almaskan_erp/operation_recovery.dart';
import 'package:almaskan_erp/recovery_lab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> noWait(Duration _) async {}

void main() {
  for (final scenario in RecoveryScenario.values) {
    test('synthetic recovery: ${scenario.name}', () async {
      final result = await runRecoveryExercise(scenario);
      final success = ![RecoveryScenario.unavailable, RecoveryScenario.changed].contains(scenario);
      expect(result.outcome, success ? IssueOutcome.issued : IssueOutcome.unconfirmed);
      expect(result.issued, success ? 1 : 0);
      expect(result.writes, scenario == RecoveryScenario.retryIssue ? 2 : 1);
    });
  }

  test('an unknown programming failure does not replay a read', () async {
    var count = 0;
    await expectLater(recoverRead(() async {
      count++;
      throw StateError('synthetic');
    }, operation: ErpOperation.invoiceLoad, wait: noWait), throwsStateError);
    expect(count, 1);
  });

  for (final field in ['company_id', 'project_id', 'net_fils', 'total_fils', 'lines', 'version']) {
    test('mismatch in $field never replays issuance', () async {
      final draft = fictionalDraft();
      final current = fictionalDraft()..[field] = null;
      var writes = 0;
      final outcome = await issueWithRecovery(
        draft: draft, contentKeys: ['lines', 'total_fils'], wait: noWait,
        issue: () async { writes++; throw TimeoutException('synthetic'); },
        lookup: () async => current,
      );
      expect(outcome, IssueOutcome.unconfirmed);
      expect(writes, 1);
    });
  }

  test('confirmed database rejection preserves draft without replay', () async {
    var writes = 0;
    final outcome = await issueWithRecovery(
      draft: fictionalDraft(), contentKeys: ['lines'], wait: noWait,
      issue: () async { writes++; throw const PostgrestException(message: 'synthetic', code: '23514'); },
      lookup: () async => fictionalDraft(),
    );
    expect(outcome, IssueOutcome.draftRetained);
    expect(writes, 1);
  });

  test('a later rejection cannot resolve an earlier ambiguous write', () async {
    var writes = 0;
    final outcome = await issueWithRecovery(
      draft: fictionalDraft(), contentKeys: ['lines'], wait: noWait,
      issue: () async {
        writes++;
        if (writes == 1) throw TimeoutException('synthetic');
        throw const PostgrestException(message: 'synthetic', code: '23514');
      },
      lookup: () async => fictionalDraft(),
    );
    expect(outcome, IssueOutcome.unconfirmed);
    expect(writes, 2);
  });

  test('session change prevents even the first write', () async {
    var writes = 0;
    final outcome = await issueWithRecovery(
      draft: fictionalDraft(), contentKeys: ['lines'], wait: noWait,
      issue: () async { writes++; }, lookup: () async => fictionalDraft(),
      stillActive: () => false,
    );
    expect(outcome, IssueOutcome.unconfirmed);
    expect(writes, 0);
  });
}
