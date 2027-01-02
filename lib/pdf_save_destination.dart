import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';

bool get canChoosePdfDestination=>true;
Future<String?> savePdfDestination(String filename,Uint8List bytes,{String extension='pdf',String mimeType='application/pdf'}) async{
  final path=await FilePicker.platform.saveFile(
    dialogTitle:'Save file',fileName:filename,type:FileType.custom,allowedExtensions:[extension],bytes:bytes,
  );
  return path;
}

bool get canDownloadFile=>false;
Future<String?> downloadFile(String filename,Uint8List bytes,{required String mimeType}) async=>throw UnsupportedError('Browser download unavailable');
