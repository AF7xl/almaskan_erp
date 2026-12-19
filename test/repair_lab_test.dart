import 'package:almaskan_erp/repair_lab.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('first practice item is displayed unchanged', () {
    expect(firstPracticeItem(['Practice item A', 'Practice item B']),
        'Practice item A');
  });

  test('empty checklist displays a friendly message without throwing', () {
    expect(firstPracticeItem([]), 'No practice items');
  });
}
