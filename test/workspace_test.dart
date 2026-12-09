import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/main.dart';

void main() {
  testWidgets('dashboard, project navigation and financial tabs', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const AlMaskanApp(demo: true));
    expect(find.text('Company overview'), findsOneWidget);
    await tester.tap(find.text('Projects'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Villa ceiling works'));
    await tester.pumpAndSettle();
    expect(find.text('AED 120,750.00'), findsOneWidget);
    await tester.tap(find.text('Tax invoices'));
    await tester.pumpAndSettle();
    expect(find.text('TI-001 · Advance billing'), findsOneWidget);
    expect(find.text('INV-001 · Advance payment claim'), findsNothing);
  });
}
