import 'dart:ui';
import 'package:flutter/material.dart';

/// Local-only, bounded diagnostics. Never stores exception messages, stack
/// traces, URLs, identity, document content, timestamps or device identifiers.
enum RuntimeFault { framework, platform, startup }

class RuntimeDiagnostics {
  RuntimeDiagnostics({this.limit = 32}) : assert(limit > 0);
  final int limit;
  final List<RuntimeFault> _faults = [];
  int _dropped = 0;
  void record(RuntimeFault fault) {
    if (_faults.length >= limit) {
      if (_dropped < 1000000) _dropped++;
      return;
    }
    _faults.add(fault);
  }
  Map<String, int> snapshot() => {
    for (final fault in RuntimeFault.values)
      fault.name: _faults.where((f) => f == fault).length,
    'dropped': _dropped,
  };
  void clear() {
    _faults.clear();
    _dropped = 0;
  }
}

final runtimeDiagnostics = RuntimeDiagnostics();

/// Explicit build opt-in. No network, persistent storage or global logging
/// of the original exception. This is not a crash collection service.
void installRuntimeDiagnostics() {
  FlutterError.onError = (_) {
    runtimeDiagnostics.record(RuntimeFault.framework);
  };
  PlatformDispatcher.instance.onError = (_, __) {
    runtimeDiagnostics.record(RuntimeFault.platform);
    return false; // Never pretend an unhandled platform error was recovered.
  };
  ErrorWidget.builder = (_) => const Material(
    child: Center(child: Text('This section could not load. Reopen it or contact support.')),
  );
}

Future<void> runWithStartupDiagnostics(Future<void> Function() start) async {
  try {
    await start();
  } catch (_) {
    runtimeDiagnostics.record(RuntimeFault.startup);
    runApp(const MaterialApp(home: Scaffold(body: Center(
      child: Text('Unable to start ERP. Reopen the application or contact support.'),
    ))));
  }
}
