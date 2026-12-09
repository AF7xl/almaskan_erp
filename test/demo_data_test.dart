import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/demo_data.dart';

void main() {
  test('linked commercial claim is not double counted', () {
    final data = DemoData();
    expect(data.contract('PRJ-001'), 12075000);
    expect(data.billed('PRJ-001'), 8400000);
    expect(data.received('PRJ-001'), 6500000);
    expect(data.outstanding('PRJ-001'), 1900000);
    expect(data.unbilled('PRJ-001'), 3675000);
  });
  test('pending quote excluded; overhead stays outside project costs', () {
    final data = DemoData();
    expect(data.contract('PRJ-003'), 0);
    expect(data.spent('PRJ-001'), 2800000);
    expect(data.spent(), 5545000);
    expect(aed(123456789), 'AED 1,234,567.89');
  });
}
