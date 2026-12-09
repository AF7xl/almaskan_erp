import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/private_files.dart';

void main() {
  test('project filenames are sanitized and use allowed extensions',(){
    const id='12345678-1234-4321-a123-123456789abc';
    expect(projectFileName('ceiling plan.PDF',id),'${id}_ceiling_plan.pdf');
    expect(()=>projectFileName('script.exe',id),throwsFormatException);
    expect(projectFileName('a/b.pdf',id),'${id}_a_b.pdf');
  });
  test('file header must match the selected type',(){
    expect(validFileHeader(Uint8List.fromList([37,80,68,70,45]),'pdf'),isTrue);
    expect(validFileHeader(Uint8List.fromList([37,80,68,70,45]),'png'),isFalse);
    expect(validFileHeader(Uint8List(0),'jpg'),isFalse);
  });
}
