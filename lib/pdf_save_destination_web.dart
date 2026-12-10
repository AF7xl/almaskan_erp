import 'dart:js_interop';
import 'dart:typed_data';

@JS('erpCanChoosePdfDestination')
external JSBoolean _canChoose();
@JS('erpSavePdf')
external JSPromise<JSString?> _save(JSString name,JSUint8Array bytes);
bool get canChoosePdfDestination=>_canChoose().toDart;
Future<String?> savePdfDestination(String filename,Uint8List bytes) async{
  final result=await _save(filename.toJS,bytes.toJS).toDart;
  return result?.toDart;
}
