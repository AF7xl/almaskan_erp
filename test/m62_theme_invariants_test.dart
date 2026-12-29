import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/erp_theme.dart';

void main() {
  test('independent presentation safety invariants', () {
    expect(ErpStyle.radius, inInclusiveRange(8.0, 16.0), reason: 'M62 radius invariant');
    expect(ErpStyle.sidebarWidth, inInclusiveRange(220.0, 280.0), reason: 'M62 sidebarWidth invariant');
    expect(ErpStyle.railWidth, inInclusiveRange(64.0, 88.0), reason: 'M62 railWidth invariant');
    expect(ErpStyle.pageWidth, inInclusiveRange(1200.0, 1920.0), reason: 'M62 pageWidth invariant');
    expect(buildErpTheme().useMaterial3, isTrue);
  });
}
