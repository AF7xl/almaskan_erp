import 'dart:async';
import 'dart:convert';
import 'package:almaskan_erp/incident_monitor.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentry/sentry.dart';

const dsn =
    'https://00000000000000000000000000000000@o123.ingest.us.sentry.io/456';
void main() {
  test('monitoring requires a cloud DSN and excludes demos', () {
    for (final bad in [
      '',
      'https://other.example/456',
      dsn.replaceFirst('https:', 'http:'),
      dsn.replaceFirst('@', ':secret@'),
      '$dsn?secret=123',
      dsn.replaceFirst('.io/', '.io.other.org/'),
    ]) {
      expect(monitoringAllowed(bad, 'local', demo: false), isFalse);
    }
    expect(monitoringAllowed(dsn, 'local', demo: true), isFalse);
    expect(monitoringAllowed(dsn, 'demo', demo: false), isFalse);
    expect(monitoringAllowed(dsn, 'staging', demo: false), isTrue);
    expect(
      monitoringAllowed(
        dsn.replaceFirst('.us.', '.'),
        'production',
        demo: false,
      ),
      isTrue,
    );
  });
  test('SDK sends category and app coordinates without customer data', () async {
    final requests = <http.Request>[];
    final monitor = IncidentMonitor.connect(
      dsn,
      'staging',
      transport: MockClient((request) async {
        requests.add(request);
        return http.Response('{}', 200);
      }),
    );
    await monitor.capture(
      ErpOperation.invoiceSave,
      StateError('private-customer INV-9021 AED 999.00'),
      StackTrace.fromString(
        '#0 save (package:almaskan_erp/invoices_workspace.dart:424:9)\n#1 private-customer (https://example.com/?token=secret)',
      ),
    );
    final request = requests.single;
    expect(request.url.host, 'o123.ingest.us.sentry.io');
    expect(request.url.path, '/api/456/envelope/');
    final bytes = request.bodyBytes;
    final payload = utf8.decode(
      bytes.first == 31 ? GZipDecoder().decodeBytes(bytes) : bytes,
    );
    for (final value in [
      'private-customer',
      'INV-9021',
      '999.00',
      'secret',
      'example.com',
      '"user":',
      '"request":',
      '"breadcrumbs":',
    ]) {
      expect(payload, isNot(contains(value)));
    }
    for (final value in [
      'invoiceSave',
      'invoices_workspace.dart',
      'InvalidState',
      'staging',
    ]) {
      expect(payload, contains(value));
    }
  });
  test('bounded duplicates, separate actions and failed transport', () async {
    var now = DateTime.utc(2026);
    final sent = <SentryEvent>[];
    final monitor = IncidentMonitor((event) async {
      sent.add(event);
      throw TimeoutException('offline');
    }, now: () => now);
    for (var i = 0; i < 50; i++) {
      await monitor.capture(ErpOperation.invoiceSave, StateError('x'), null);
    }
    expect(sent.length, 1);
    await monitor.capture(ErpOperation.designSave, StateError('x'), null);
    expect(sent.length, 2);
    for (final op in ErpOperation.values) {
      await monitor.capture(op, StateError('x'), null);
    }
    expect(sent.length, 20);
    now = now.add(const Duration(minutes: 1));
    await monitor.capture(ErpOperation.invoiceSave, StateError('x'), null);
    expect(sent.length, 21);
  });
}
