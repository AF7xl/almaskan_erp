import 'dart:typed_data';
import 'dart:convert';
import 'dart:ui' as ui;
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
  test('company logos normalize PNG, JPEG and WebP to PNG with dimensions and transparency preserved',() async{
    const fixtures={'png':'iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAHklEQVR4nGNkYGBg+M/A8J8BCpiQOQwMDAxMDGgAAJg0BAKrhiPLAAAAAElFTkSuQmCC','jpg':'/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAADAAQDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDilVUUKqhVUYAAwAKKKK+ZP3BK2iP/2Q==','jpeg':'/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAADAAQDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDilVUUKqhVUYAAwAKKKK+ZP3BK2iP/2Q==','webp':'UklGRh4AAABXRUJQVlA4TBIAAAAvA4AAEA8Q8x/zH4w7PET0Pww='};
    for(final entry in fixtures.entries){
      final original=base64Decode(entry.value);
      expect(stillImageDimensions(original,entry.key),(4,3));
      expect(await validPrivateFileContent(original,entry.key,maxBytes:companyAssetMaxBytes),isTrue);
      final normalized=await normalizeCompanyAsset(original,entry.key).catchError((Object error) {
        throw StateError('Normalization of ${entry.key} failed: $error');
      });
      expect(validFileHeader(normalized,'png'),isTrue,reason:entry.key);
      expect(stillImageDimensions(normalized,'png'),(4,3),reason:entry.key);
      expect(normalized.length,lessThanOrEqualTo(companyAssetMaxBytes));
      expect(await validPrivateFileContent(normalized,'png',maxBytes:companyAssetMaxBytes),isTrue);
      final codec=await ui.instantiateImageCodec(normalized);
      final image=(await codec.getNextFrame()).image;
      try{
        expect(image.width,4);
        expect(image.height,3);
        final pixels=await image.toByteData(format:ui.ImageByteFormat.rawRgba);
        expect(pixels!.getUint8(3),entry.key=='png'||entry.key=='webp'?0:255);
      }finally{image.dispose();codec.dispose();}
    }
  });
  test('company image import rejects unsupported formats, mismatched signatures, corruption, animation and excess size',() async{
    final webp=base64Decode('UklGRh4AAABXRUJQVlA4TBIAAAAvA4AAEA8Q8x/zH4w7PET0Pww=');
    final animated=base64Decode('UklGRoYAAABXRUJQVlA4WAoAAAASAAAAAwAAAgAAQU5JTQYAAAAAAAAAAABBTk1GKgAAAAAAAAAAAAMAAAIAAGQAAAJWUDhMEgAAAC8DgAAQDxDzH/MfjDs8RPQ/DEFOTUYoAAAAAAAAAAAAAwAAAgAAZAAAAFZQOEwPAAAALwOAAAAH0P+I/gciov8BAA==');
    Future<void> rejects(Uint8List bytes,String ext,String message) async{
      await expectLater(normalizeCompanyAsset(bytes,ext),throwsA(isA<FormatException>().having((e)=>e.message,'message',contains(message))));
    }
    await rejects(webp,'pdf','Choose a PNG');
    await rejects(webp,'png','does not match');
    await rejects(Uint8List(0),'png','empty');
    await rejects(Uint8List(companyAssetMaxBytes+1),'png','larger than 2 MB');
    await rejects(Uint8List.fromList([137,80,78,71,13,10,26,10]),'png','damaged');
    await rejects(animated,'webp','Animated');
    final png=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAHklEQVR4nGNkYGBg+M/A8J8BCpiQOQwMDAxMDGgAAJg0BAKrhiPLAAAAAElFTkSuQmCC');
    ByteData.sublistView(png).setUint32(16,100000);
    await rejects(png,'png','very large dimensions');
    final hugeWebp=Uint8List.fromList(webp);
    ByteData.sublistView(hugeWebp).setUint32(21,0x0fffffff,Endian.little);
    await rejects(hugeWebp,'webp','very large dimensions');
    expect(()=>projectFileName('logo.webp','test-id'),throwsFormatException);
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
