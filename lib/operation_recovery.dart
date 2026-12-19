import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'incident_monitor.dart';

/// No retries on authorization, validation, conflict, or unknown programming
/// failures. Mutations may still have committed when the response is lost.
bool transientFailure(Object error) =>
    error is TimeoutException ||
    error is http.ClientException ||
    (error is PostgrestException &&
        const {'502', '503', '504'}.contains(error.code)) ||
    (error is FunctionException &&
        const {502, 503, 504}.contains(error.status));

const requestLimit = Duration(seconds: 12);

Future<T> recoverRead<T>(
  Future<T> Function() read, {
  required ErpOperation operation,
  Duration timeout = requestLimit,
  Future<void> Function(Duration) wait = Future<void>.delayed,
  bool Function()? stillActive,
}) async {
  for (var attempt = 0; ; attempt++) {
    if (stillActive?.call() == false) throw StateError('Read no longer active');
    try {
      final result = await read().timeout(timeout);
      if (stillActive?.call() == false) throw StateError('Read no longer active');
      return result;
    } catch (error, stack) {
      reportFailure(operation, error, stack);
      if (!transientFailure(error) || attempt >= 1 || stillActive?.call() == false) {
        rethrow;
      }
      await wait(const Duration(milliseconds: 500));
    }
  }
}

enum IssueOutcome { issued, draftRetained, unconfirmed }

Object? _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final key in keys) key: _canonical(value[key])};
  }
  if (value is List) return value.map(_canonical).toList();
  return value;
}

/// Compare the acknowledged persisted draft, including customer-entered
/// fields and identity, rather than just its total or invoice number.
bool matchesDraft(Map current, Map draft, Iterable<String> contentKeys) =>
    ['id', 'company_id', 'project_id', 'kind', 'net_fils', 'vat_fils', ...contentKeys]
        .every((key) => current.containsKey(key) && draft.containsKey(key) &&
            jsonEncode(_canonical(current[key])) == jsonEncode(_canonical(draft[key])));

/// A timed-out status transition can succeed later. A second transition is
/// permitted only against the same acknowledged draft version, with the
/// database's draft/status/version guard. No insert is repeated here.
Future<IssueOutcome> issueWithRecovery({
  required Map draft,
  required Iterable<String> contentKeys,
  required Future<void> Function() issue,
  required Future<Map<String, dynamic>?> Function() lookup,
  Duration timeout = requestLimit,
  Future<void> Function(Duration) wait = Future<void>.delayed,
  bool Function()? stillActive,
  ErpOperation operation = ErpOperation.documentIssue,
}) async {
  if (draft['version'] is! int || draft['status'] != 'draft') {
    return IssueOutcome.unconfirmed;
  }
  final version = draft['version'] as int;
  for (var attempt = 0; attempt < 2; attempt++) {
    if (stillActive?.call() == false) return IssueOutcome.unconfirmed;
    try {
      await issue().timeout(timeout);
      return stillActive?.call() == false ? IssueOutcome.unconfirmed : IssueOutcome.issued;
    } catch (error, stack) {
      reportFailure(operation, error, stack);
      final retryable = transientFailure(error);
      Map<String,dynamic>? current;
      try {
        current = await recoverRead(lookup, operation: operation,
          timeout: timeout, wait: wait, stillActive: stillActive);
      } catch (_) {
        return IssueOutcome.unconfirmed;
      }
      if (current == null || stillActive?.call() == false || !matchesDraft(current, draft, contentKeys)) {
        return IssueOutcome.unconfirmed;
      }
      if (current['status'] == 'issued' && current['version'] == version + 1) {
        return IssueOutcome.issued;
      }
      if (current['status'] != 'draft' || current['version'] != version) {
        return IssueOutcome.unconfirmed;
      }
      if (!retryable || attempt == 1) {
        // On an ambiguous timeout the first request may still finish.
        final definiteRejection = attempt == 0 && !retryable &&
            error is PostgrestException &&
            RegExp(r'^[0-9A-Z]{5}$').hasMatch(error.code ?? '');
        return definiteRejection ? IssueOutcome.draftRetained : IssueOutcome.unconfirmed;
      }
    }
  }
  return IssueOutcome.unconfirmed;
}
