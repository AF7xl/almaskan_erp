import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/invoices_workspace.dart';

void main() {
  final quote = <String, dynamic>{
    'id': 'qa-quote', 'quote_number': 'QA-01', 'subject': 'Synthetic work',
    'net_fils': 1000000,
    'lines': [
      {'line_no': 1, 'description': 'Synthetic work', 'quantity': 1,
       'unit': 'SQM', 'rate': 10000, 'gross_fils': 1000000,
       'net_fils': 1000000}
    ],
  };
  final history = <InvoiceRow>[
    {'id': 'qa-prior', 'issued_at': '2026-12-01T00:00:00Z',
     'net_fils': 10000, 'lines': [
       {'line_no': 1, 'charge_fils': 10000, 'work_percent': 1}
     ]}
  ];

  Future<void> open(WidgetTester tester, Widget editor) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: buildErpTheme(),
      home: Builder(builder: (context) => Scaffold(body: TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => editor)),
        child: const Text('Open QA invoice'),
      ))),
    ));
    await tester.tap(find.text('Open QA invoice'));
    await tester.pumpAndSettle();
  }

  testWidgets('QA standalone tax invoice accepts boundary 100 and rejects 101',
      (tester) async {
    InvoiceRow? saved;
    await open(tester, SimpleInvoiceEditor(
      companyId: 1, projectId: 'qa-project', kind: 'tax_invoice',
      history: const [], draftSaver: (_, p) async { saved = p; },
    ));
    await tester.enterText(find.byKey(const ValueKey('tax-base')), '10000');
    final field = find.byKey(const ValueKey('tax-percentage'));
    // Independent fixed expected values in AED, including 5% VAT.
    for (final entry in <String, String>{
      '1': '105.00', '30': '3,150.00', '99': '10,395.00',
      '99.99': '10,498.95', '100': '10,500.00',
    }.entries) {
      await tester.enterText(field, entry.key);
      await tester.pumpAndSettle();
      expect(find.text('AED ${entry.value}'), findsOneWidget);
    }
    await tester.enterText(field, '101');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.text('Check the amounts, required descriptions and remaining quotation value.'), findsOneWidget);
    await tester.enterText(field, '100');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved!['taxable_base_fils'], 1000000);
    expect(saved!['installment_percent'], '100');
    expect(tester.takeException(), isNull);
  });

  testWidgets('QA prior 1 percent permits remaining 99 but rejects another 100',
      (tester) async {
    InvoiceRow? saved;
    await open(tester, SimpleInvoiceEditor(
      companyId: 1, projectId: 'qa-project', kind: 'tax_invoice',
      quote: quote, history: history, draftSaver: (_, p) async { saved = p; },
    ));
    final field = find.byKey(const ValueKey('tax-percentage'));
    await tester.enterText(field, '100');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.text('Check the amounts, required descriptions and remaining quotation value.'), findsOneWidget);
    await tester.enterText(field, '99');
    await tester.pumpAndSettle();
    expect(find.text('AED 10,395.00'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved!['installment_percent'], '99');
    expect(tester.takeException(), isNull);
  });

  testWidgets('QA cumulative 100 percent bills only remaining value',
      (tester) async {
    InvoiceRow? saved;
    await open(tester, SimpleInvoiceEditor(
      companyId: 1, projectId: 'qa-project', kind: 'invoice',
      quote: quote, history: history, draftSaver: (_, p) async { saved = p; },
    ));
    await tester.ensureVisible(find.text('Percentage invoice'));
    await tester.tap(find.text('Percentage invoice'));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('simple-percent-0'));
    await tester.ensureVisible(field);
    await tester.enterText(field, '100');
    await tester.pumpAndSettle();
    expect(find.text('AED 10,395.00'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saved!['billing_mode'], 'items');
    expect((saved!['inputs'] as List).single['work_percent'], '100');
    expect(tester.takeException(), isNull);
  });
}
