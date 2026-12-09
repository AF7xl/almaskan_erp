import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/operations.dart';
import 'package:almaskan_erp/demo_data.dart';
import 'package:almaskan_erp/exports.dart';

void main() {
  test('expense allocation and VAT cost', () {
    final d=DemoData();
    expect(d.spent('PRJ-001'),2800000);
    expect(d.billedNet('PRJ-001'),8000000);
    d.costs.add(const Cost('Sample', 'PRJ-001',10000, vat:500));
    expect(d.spent('PRJ-001'),2810500);
    expect(parseFils('12.34'),1234);
    expect(parseFils('12.345'),isNull);
    expect(expenseWorkbook(d,'2026-12-01','2026-12-31'),isNotEmpty);
  });
}
