import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sentry/sentry.dart';
import 'package:http/http.dart' as http;

/// No arbitrary operation names, exception messages, IDs or form fields.
enum ErpOperation {
  startup,
  configuration,
  framework,
  platform,
  asynchronous,
  invoiceLoad,
  invoiceEditor,
  invoiceSave,
  invoiceExport,
  quoteLoad,
  quoteEditor,
  quoteSave,
  quoteExport,
  expenseLoad,
  expenseSave,
  paymentLoad,
  paymentSave,
  reportLoad,
  reportExport,
  designLoad,
  designPreview,
  designSave,
  fileUpload,
  documentIssue,
  settingsLoad,
  settingsSave,
  recordLoad,
  recordSave,
  sandboxRequest,
  liveRequest,
  connectivityTest,
  recoveryExercise,
  repairExercise,
}

IncidentMonitor? _monitor;

void reportFailure(ErpOperation operation, Object error, StackTrace? stack) {
  final monitor = _monitor;
  if (monitor != null) unawaited(monitor.capture(operation, error, stack));
}

/// Only account-owned Sentry cloud ingestion domains are supported.
/// An absent or invalid build setting leaves the application fully usable.
bool monitoringAllowed(String dsn, String environment, {required bool demo}) {
  if (demo ||
      !const {
        'local',
        'staging',
        'production',
        'internal',
      }.contains(environment)) {
    return false;
  }
  return RegExp(
    r'^https://[a-fA-F0-9]{32}@o[0-9]+\.ingest(?:\.[a-z]{2})?\.sentry\.io/[0-9]+$',
  ).hasMatch(dsn);
}

bool configureMonitoring({
  required String dsn,
  required String environment,
  required bool demo,
}) {
  if (!monitoringAllowed(dsn, environment, demo: demo)) return false;
  try {
    _monitor = IncidentMonitor.connect(dsn, environment);
    return true;
  } catch (_) {
    return false;
  }
}

String _category(Object error) => switch (error) {
  TimeoutException() => 'Timeout',
  FormatException() => 'InvalidFormat',
  StateError() => 'InvalidState',
  ArgumentError() => 'InvalidArgument',
  FlutterError() => 'FlutterError',
  AssertionError() => 'Assertion',
  TypeError() => 'TypeError',
  Error() => 'RuntimeError',
  _ => 'OperationError',
};

/// Extract only app source coordinates. Never pass a raw trace to the SDK.
/// Minified web traces may have no matching frames.
List<SentryStackFrame> _coordinates(StackTrace? stack) {
  if (stack == null) return [];
  final locations = RegExp(
    r'package:almaskan_erp/([a-z_]+\.dart):([0-9]{1,7}):([0-9]{1,6})',
  );
  return locations
      .allMatches(stack.toString())
      .take(8)
      .map(
        (m) => SentryStackFrame(
          fileName: m[1],
          lineNo: int.parse(m[2]!),
          colNo: int.parse(m[3]!),
          inApp: true,
        ),
      )
      .toList()
      .reversed
      .toList();
}

class IncidentMonitor {
  IncidentMonitor(this._send, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final Future<void> Function(SentryEvent event) _send;
  final DateTime Function() _now;
  final _recent = <String, DateTime>{};
  int _pending = 0;

  // A dedicated client avoids automatic scope enrichment, native crash dumps,
  // screenshots, network instrumentation and recording user interactions.
  factory IncidentMonitor.connect(
    String dsn,
    String environment, {
    http.Client? transport,
  }) {
    final options =
        SentryOptions(dsn: dsn)
          ..environment = environment
          ..release = const String.fromEnvironment(
            'ERP_RELEASE',
            defaultValue: 'infitbooks@0.2.0+2',
          )
          ..debug = false
          ..sendClientReports = false
          ..sendDefaultPii = false
          ..attachStacktrace = false
          ..maxBreadcrumbs = 0;
    if (transport != null) options.httpClient = transport;
    final client = SentryClient(options);
    return IncidentMonitor((event) async {
      await client.captureEvent(event);
    });
  }

  Future<void> capture(
    ErpOperation operation,
    Object error,
    StackTrace? stack,
  ) async {
    try {
      if (_pending >= 4) return;
      final now = _now();
      _recent.removeWhere(
        (_, at) =>
            now.difference(at) >= const Duration(minutes: 1) ||
            now.isBefore(at),
      );
      if (_recent.length >= 20) return;
      final category = _category(error);
      final frames = _coordinates(stack);
      final source =
          frames.isEmpty
              ? 'unknown'
              : '${frames.last.fileName}:${frames.last.lineNo}';
      final key = [operation.name, category, source].join('/');
      if (_recent.containsKey(key)) return;
      _recent[key] = now;
      final event = SentryEvent(
        level:
            (operation == ErpOperation.connectivityTest ||
             operation == ErpOperation.recoveryExercise)
                ? SentryLevel.info
                : SentryLevel.error,
        tags: {
          'operation': operation.name,
          'target': kIsWeb ? 'web' : defaultTargetPlatform.name,
        },
        fingerprint: ['infitbooks', key],
        exceptions: [
          SentryException(
            type: category,
            value: operation.name,
            stackTrace:
                frames.isEmpty ? null : SentryStackTrace(frames: frames),
          ),
        ],
      );
      _pending++;
      try {
        await _send(event).timeout(const Duration(seconds: 5));
      } finally {
        _pending--;
      }
    } catch (_) {
      // Telemetry failure must never change a business result or report itself.
    }
  }
}
