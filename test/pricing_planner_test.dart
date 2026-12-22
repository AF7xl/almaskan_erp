import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/pricing_planner.dart';

PriceScenario scenario({int asp = 11875, bool vat = true, bool cards = true,
    int standard = 5, int live = 5}) => PriceScenario(standard: standard,
    live: live, fixedFils: 45000, supportFils: 5000, aspFils: asp,
    otherFils: 0, vatIncluded: vat, cardPayments: cards);

void main() {
  test('exact per-company fils and negative incremental upgrade contribution', () {
    final s = scenario();
    expect(s.payments, 424000);
    expect(s.netRevenue, 403810);
    expect(s.fees, 16260);
    expect(s.providerCost, 59375);
    expect(s.expenses, 170635);
    expect(s.surplus, 233175);
    expect(s.upgradeBreakEvenAsp, 4582);
    expect(s.upgradeContribution, -7293);
    expect(scenario(asp: 3000).upgradeContribution, 1582);
  });
  test('no VAT or card fees in separate scenario, zero companies valid', () {
    final s = scenario(vat: false, cards: false);
    expect(s.netRevenue, s.payments);
    expect(s.fees, 0);
    expect(s.upgradeBreakEvenAsp, 5000);
    expect(scenario(standard: 0, live: 0).surplus, -45000);
    expect(() => scenario(live: -1), throwsArgumentError);
    expect(() => scenario(live: 100000), throwsArgumentError);
  });
  test('strict currency input and signed formatting', () {
    expect(parsePlanningAed('118.75'), 11875);
    expect(parsePlanningAed('1.5'), 150);
    expect(parsePlanningAed('0'), 0);
    for (final s in ['-1', '1e3', 'NaN', '1.005', '', '1000000.01']) {
      expect(parsePlanningAed(s), isNull);
    }
    expect(planningMoney(-7293), '-AED 72.93');
  });
  testWidgets('planner updates quote scenario and fails closed for invalid input', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showDialog<void>(context: context,
          builder: (_) => const PricingPlanner()), child: const Text('Planner'))))));
    await tester.tap(find.text('Planner'));
    await tester.pumpAndSettle();
    final asp = find.byKey(const ValueKey('pricing-asp'));
    await tester.ensureVisible(asp);
    await tester.enterText(asp, '30');
    await tester.pumpAndSettle();
    expect(find.text('Upgrade contribution: AED 15.82'), findsOneWidget);
    await tester.enterText(asp, '-1');
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter valid nonnegative'), findsOneWidget);
    expect(find.textContaining('Projected operating surplus:'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
