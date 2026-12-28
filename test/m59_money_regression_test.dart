import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/estimate_math.dart';
import 'package:almaskan_erp/quote_math.dart';

String decimal(int value, int scale) {
  final factor = scale == 3 ? 1000 : 100;
  return '${value ~/ factor}.${(value % factor).toString().padLeft(scale, '0')}';
}

// Independent integer oracle: round via quotient and remainder, no app helpers.
int halfUp(int n, int d) => n ~/ d + ((n % d) * 2 >= d ? 1 : 0);

void main() {
  test('500 seeded estimates, quotes, discounts and VAT reconcile to the fils', () {
    final rng = Random(590060);
    for (var i = 0; i < 500; i++) {
      final quantity = 1 + rng.nextInt(99999);
      final rates = List.generate(5, (_) => rng.nextInt(100000));
      final markup = rng.nextInt(10001);
      final discount = rng.nextInt(10001);
      final categories = rates.map((r) => halfUp(quantity * r, 1000)).toList();
      final rate = halfUp(rates.reduce((a, b) => a + b) * (10000 + markup), 10000);
      final selling = halfUp(quantity * rate, 1000);
      final estimate = calculateEstimate([
        EstimateLine(description: 'QA work', quantity: decimal(quantity, 3),
          unit: 'SQM', material: decimal(rates[0], 2), labour: decimal(rates[1], 2),
          transport: decimal(rates[2], 2), subcontract: decimal(rates[3], 2),
          other: decimal(rates[4], 2)),
      ], decimal(markup, 2))!;
      expect(estimate.categoryFils, categories, reason: 'case $i');
      expect(estimate.costFils, categories.reduce((a,b) => a+b), reason: 'case $i');
      expect(estimate.sellingFils, selling, reason: 'case $i');
      expect(estimate.profitFils, selling-estimate.costFils, reason: 'case $i');
      final row = estimate.lines.single.toQuoteLine();
      expect(quoteLineFils(row['quantity']!, row['rate']!, row['unit']!), selling);
      final totals = calculateQuote([selling], 'percent', decimal(discount, 2))!;
      final discountFils = halfUp(selling*discount, 10000);
      final net = selling-discountFils;
      final vat = halfUp(net*5, 100);
      expect(totals.discount, discountFils, reason: 'case $i');
      expect(totals.net, net, reason: 'case $i');
      expect(totals.vat, vat, reason: 'case $i');
      expect(totals.total, net+vat, reason: 'case $i');
    }
  });

  test('boundary values never produce a negative or over-discounted invoice', () {
    expect(quoteLineFils('0.001', '5.00', 'SQM'), 1);
    expect(quoteLineFils('0.001', '4.99', 'SQM'), 0);
    expect(quoteLineFils('1.001', '1.00', 'NOS'), isNull);
    expect(calculateQuote([100], 'percent', '100')!.total, 0);
    expect(calculateQuote([100], 'percent', '100.01'), isNull);
    expect(calculateQuote([100], 'amount', '1.01'), isNull);
    expect(calculateQuote([10], 'none', '')!.vat, 1);
  });
}
