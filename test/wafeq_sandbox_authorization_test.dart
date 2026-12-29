import 'package:almaskan_erp/wafeq_sandbox_connection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const url = 'https://einvoicing.wafeq.com/sandbox/oauth/authorize?state=fixture';
const window = {
  'own_attempt': true,
  'server_time': '2030-01-01T12:00:00Z',
  'authorization_expires_at': '2030-01-01T12:10:00Z',
};
const ready = {'configured': true, 'environment': 'sandbox', 'state': 'not_connected'};

Future<void> showPanel(WidgetTester tester, WafeqSandboxController c) async {
  addTearDown(c.dispose);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
    child: ListenableBuilder(listenable: c, builder: (_, __) => WafeqSandboxConnection(controller: c)),
  ))));
}

void main() {
  test('recorded grant is not connected until verified; rejected grant can reconnect', () async {
    var reply=<String,dynamic>{...ready,'state':'authorized','api_status':'verified'};
    final c=WafeqSandboxController(companyId:1,call:(_,__) async=>reply);
    addTearDown(c.dispose);
    await c.refresh(); expect(c.connected,isTrue);
    reply={...ready,'state':'authorized','api_status':'unavailable'};
    await c.refresh(automatic:true); expect(c.connected,isFalse);expect(c.canConnect,isFalse);
    reply={...ready,'state':'retry','api_status':'rejected'};
    await c.refresh(); expect(c.connected,isFalse);expect(c.canConnect,isTrue);
  });
  testWidgets('blocked popup reopens the same request and automatically detects approval', (tester) async {
    final actions = <String>[];
    final opened = <Uri>[];
    final c = WafeqSandboxController(
      companyId: 1,
      clock: tester.binding.clock.now,
      openBrowser: (uri) async { opened.add(uri); return opened.length > 1; },
      call: (_, action) async {
        actions.add(action);
        if (action == 'start_customer') return {...window, 'authorization_url': url};
        return {...ready, 'state': 'authorized', 'invoice_permission': true, 'api_status':'verified'};
      },
    )..status = {...ready};
    await showPanel(tester, c);
    await tester.tap(find.text('Connect Wafeq'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Allow pop-ups'), findsOneWidget);
    expect(find.text('10:00 left to approve'), findsOneWidget);
    expect(find.text('Connect Wafeq'), findsNothing);
    await tester.tap(find.text('Reopen Wafeq'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse(url), Uri.parse(url)]);
    expect(actions, ['start_customer']);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Connected (Sandbox)'), findsOneWidget);
    expect(find.text('Reopen Wafeq'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    expect(actions, ['start_customer', 'status']);
    expect(c.canReopen, isFalse);
  });

  testWidgets('restored session uses remaining server time and waits for retry confirmation', (tester) async {
    final actions = <String>[];
    final c = WafeqSandboxController(
      companyId: 1,
      clock: tester.binding.clock.now,
      call: (_, action) async {
        actions.add(action);
        if (actions.length == 1) {
          return {...ready, ...window, 'state': 'pending', 'server_time': '2030-01-01T12:09:58Z'};
        }
        if (actions.length == 2) throw StateError('offline');
        return {...ready, 'state': 'retry'};
      },
    );
    await c.refresh();
    await showPanel(tester, c);
    expect(find.textContaining('Ctrl+Shift+T'), findsOneWidget);
    expect(find.text('Reopen Wafeq'), findsNothing);
    expect(find.text('00:02 left to approve'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('00:01 left to approve'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(c.canConnect, isFalse);
    expect(find.textContaining('Approval status unavailable'), findsOneWidget);
    await tester.tap(find.text('Refresh connection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Approval expired'), findsOneWidget);
    expect(find.text('Connect Wafeq'), findsOneWidget);
    expect(c.canConnect, isTrue);
    expect(actions, ['status', 'status', 'status']);
  });

  testWidgets('no polling off screen and no reopening for a different admin', (tester) async {
    var reads = 0;
    final c = WafeqSandboxController(companyId: 1, call: (_, action) async {
      reads++;
      return {...ready, ...window, 'state': 'pending', 'own_attempt': false};
    });
    await c.refresh();
    await showPanel(tester, c);
    expect(find.textContaining('Another administrator'), findsOneWidget);
    expect(find.text('Reopen Wafeq'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 15));
    expect(reads, 1);
  });

  test('upgrade reopening stops during exchange and does not revoke read access', () async {
    var stage = 'pending';
    final opened = <Uri>[];
    final c = WafeqSandboxController(companyId: 1,
      openBrowser: (uri) async { opened.add(uri); return true; },
      call: (_, action) async {
        if (action == 'upgrade') return {...window, 'authorization_url': url};
        return {...ready, ...window, 'state': 'authorized', 'upgrade_state': stage, 'api_status':'verified'};
      },
    )..status = {...ready, 'state': 'authorized'}..apiStatus='verified';
    addTearDown(c.dispose);
    await c.approveInvoicePermission();
    await c.refresh();
    expect(c.canReopen, isTrue);
    stage = 'exchanging';
    await c.refresh();
    await c.reopen();
    expect(opened.length, 1);
    expect(c.canReopen, isFalse);
    stage = 'retry';
    await c.refresh();
    expect(c.connected, isTrue);
    expect(c.canUpgrade, isTrue);
  });

  test('rejects non-sandbox links and discards stale approval links', () async {
    final opened = <Uri>[];
    var target = 'https://einvoicing.wafeq.com/oauth/authorize?state=fixture';
    final c = WafeqSandboxController(companyId: 1,
      openBrowser: (uri) async { opened.add(uri); return true; },
      call: (_, action) async => action == 'start_customer'
          ? {...window, 'authorization_url': target}
          : {...ready, ...window, 'state': 'pending', 'authorization_expires_at': '2030-01-01T12:11:00Z'},
    )..status = {...ready};
    addTearDown(c.dispose);
    await c.connect();
    expect(opened, isEmpty);
    c.status = {...ready};
    target = url;
    await c.connect();
    expect(c.canReopen, isTrue);
    await c.refresh();
    expect(c.canReopen, isFalse);
    await c.reopen();
    expect(opened, [Uri.parse(url)]);
  });
}
