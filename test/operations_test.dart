import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/operations.dart';
import 'package:almaskan_erp/demo_data.dart';
import 'package:almaskan_erp/exports.dart';

void main() {
  test('attendance replaces same day rather than double counting', () {
    final o=Operations();
    final worker=o.workers.first;
    o.mark(worker,'2026-12-09','PRJ-001',true);
    expect(o.labour('PRJ-001'),9000);
    o.mark(worker,'2026-12-09','PRJ-002',true);
    expect(o.labour('PRJ-001'),0);
    expect(o.labour('PRJ-002'),9000);
    o.mark(worker,'2026-12-09','PRJ-002',false);
    expect(o.labour(),0);
    o.assign(worker.id,'2026-12-10','PRJ-002');
    expect(o.assignment(worker.id,'2026-12-10'),'PRJ-002');
    expect(o.labour(),0);
  });
  test('employee check-in is pending until supervisor approval', () {
    final o = Operations();
    final worker = o.workers.first;
    expect(o.requestCheckIn(worker,'2026-12-09'),isFalse);
    o.assign(worker.id,'2026-12-09','PRJ-002');
    expect(o.requestCheckIn(worker,'2026-12-09'),isTrue);
    expect(o.requestCheckIn(worker,'2026-12-09'),isFalse);
    expect(o.labour(),0);
    o.approveCheckIn(o.checkIns.single);
    expect(o.labour('PRJ-002'),worker.dailyRate);
    expect(o.checkIns,isEmpty);
  });
  test('expense allocation and VAT cost', () {
    final d=DemoData();
    expect(d.spent('PRJ-001'),4300000);
    expect(d.billedNet('PRJ-001'),8000000);
    d.costs.add(const Cost('Sample', 'PRJ-001',10000, vat:500));
    expect(d.spent('PRJ-001'),4310500);
    expect(parseFils('12.34'),1234);
    expect(parseFils('12.345'),isNull);
    expect(expenseWorkbook(d,'2026-12-01','2026-12-31'),isNotEmpty);
  });
}
