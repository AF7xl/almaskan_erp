import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/live_workspace.dart';

void main() {
  test('only approved roles receive a workspace', () {
    expect(ErpRole.parse('unknown'), isNull);
    expect(ErpRole.parse('admin'), ErpRole.admin);
    for (final role in ErpRole.values) {
      final modules = modulesFor(role);
      expect(modules.contains(ErpModule.attendance), role != ErpRole.employee);
      expect(modules.contains(ErpModule.finance), role == ErpRole.admin);
      expect(modules.contains(ErpModule.assignments), role == ErpRole.admin || role == ErpRole.supervisor);
    }
  });
  testWidgets('employee workspace shows only personal navigation', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: LiveWorkspace(
      displayName: 'Sample employee', role: ErpRole.employee, companyName: 'Al Maskan',
      onSignOut: () async {}, onRefreshAccess: () async {},
    )));
    expect(find.text('My schedule'), findsWidgets);
    expect(find.text('Finance'), findsNothing);
    expect(find.text('Attendance'), findsNothing);
    expect(find.text('My attendance'), findsOneWidget);
  });
}
