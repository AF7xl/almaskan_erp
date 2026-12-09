import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/operations.dart';
import 'package:almaskan_erp/demo_data.dart';
import 'package:almaskan_erp/exports.dart';

void main() {
  test('only assigned driver can mark attendance; no duplicate daily cost', () {
    final o = Operations();
    final worker = o.workers.first;
    const day = '2026-12-09';
    const driver = 'DRV-001';
    expect(o.markByDriver(driver,worker.id,day,true),isFalse);
    expect(o.assign(worker.id,day,'PRJ-001',driver),isTrue);
    expect(o.markByDriver('DRV-002',worker.id,day,true),isFalse);
    expect(o.markByDriver(driver,worker.id,day,true),isTrue);
    expect(o.markByDriver(driver,worker.id,day,true),isTrue);
    expect(o.labour('PRJ-001'),9000);
    expect(o.shifts.length,1);
    expect(o.shifts.single.driverId,driver);
    expect(o.assign(worker.id,day,'PRJ-002','DRV-002'),isFalse);
    expect(o.markByDriver(driver,worker.id,day,false),isTrue);
    expect(o.labour(),0);
  });
  test('tomorrow assignments do not create attendance costs', () {
    final o = Operations();
    final worker = o.workers.first;
    expect(o.assign(worker.id,'2026-12-10','PRJ-002',''),isFalse);
    expect(o.assign(worker.id,'2026-12-10','PRJ-002','DRV-002'),isTrue);
    expect(o.assignment(worker.id,'2026-12-10'),'PRJ-002');
    expect(o.assignedDriver(worker.id,'2026-12-10'),'DRV-002');
    expect(o.labour(),0);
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
