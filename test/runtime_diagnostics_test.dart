import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/runtime_diagnostics.dart';
void main() {
  test('Runtime counters are bounded and contain only fixed categories', () {
    final report=RuntimeDiagnostics(limit:2);
    report.record(RuntimeFault.framework);
    report.record(RuntimeFault.startup);
    report.record(RuntimeFault.platform);
    expect(report.snapshot(),{'framework':1,'platform':0,'startup':1,'dropped':1});
    report.clear();
    expect(report.snapshot(),{'framework':0,'platform':0,'startup':0,'dropped':0});
  });
}
