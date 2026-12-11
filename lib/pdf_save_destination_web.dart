import 'dart:js_interop';
import 'dart:typed_data';

@JS('erpCanChoosePdfDestination')
external JSBoolean _canChoose();
@JS('erpSavePdf')
external JSPromise<JSString?> _save(JSString name,JSUint8Array bytes,JSString extension,JSString mimeType);
bool get canChoosePdfDestination=>_canChoose().toDart;
Future<String?> savePdfDestination(String filename,Uint8List bytes,{String extension='pdf',String mimeType='application/pdf'}) async{
  final result=await _save(filename.toJS,bytes.toJS,extension.toJS,mimeType.toJS).toDart;
  return result?.toDart;
}
