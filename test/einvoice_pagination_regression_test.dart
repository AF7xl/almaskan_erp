import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_selection.dart';

void main(){
  test('large outgoing register ID batches retain all records',(){
    final ids=List.generate(1005,(i)=>'invoice-$i');
    final chunks=einvoiceChunks(ids);
    expect(chunks.length,11);
    expect(chunks.expand((x)=>x).toList(),ids);
    expect(chunks.every((x)=>x.length<=100),isTrue);
    expect(einvoiceChunks(<String>[]),isEmpty);
    expect(()=>einvoiceChunks(ids,size:0),throwsArgumentError);
  });
}
