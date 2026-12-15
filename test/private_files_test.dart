import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/private_files.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('private file content rejects truncated PDF, oversized and corrupt images',() async{
    final pdf=Uint8List.fromList('%PDF-1.7\n%%EOF'.codeUnits);
    expect(await validPrivateFileContent(pdf,'pdf',maxBytes:100),isTrue);
    expect(await validPrivateFileContent(pdf,'pdf',maxBytes:5),isFalse);
    expect(await validPrivateFileContent(Uint8List.fromList('%PDF-1.7'.codeUnits),'pdf',maxBytes:100),isFalse);
    expect(await validPrivateFileContent(Uint8List.fromList([137,80,78,71,13,10,26,10]),'png',maxBytes:100),isFalse);
    final png=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAlgAAABkAQAAAAByOnOOAAAAHklEQVR42u3BMQEAAADCoPVPbQwfoAAAAAAAAAB4GB2wAAHeyYHiAAAAAElFTkSuQmCC');
    expect(await validPrivateFileContent(png,'png',maxBytes:10000),isTrue);
    expect(boundedImageDimensions(8192,8192),isFalse);
    expect(boundedImageDimensions(0,100),isFalse);
    expect(boundedImageDimensions(4000,4000),isTrue);
  });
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
