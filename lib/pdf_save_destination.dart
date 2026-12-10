import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';

bool get canChoosePdfDestination=>true;
Future<String?> savePdfDestination(String filename,Uint8List bytes) async{
  final path=await FilePicker.platform.saveFile(
    dialogTitle:'Save PDF',fileName:filename,type:FileType.custom,allowedExtensions:['pdf'],bytes:bytes,
  );
  return path;
}
