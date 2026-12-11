import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/document_defaults.dart';

void main(){
  test('custom units normalize and deduplicate',(){
    expect(parseDocumentUnits(' kg, KG, set, PCS, ???'),['KG','SET','PCS']);
    expect(normalizeDocumentUnit(' l/s '),'L/S');
    expect(normalizeDocumentUnit(''),isNull);
    expect(normalizeDocumentUnit('a unit with over twenty characters'),isNull);
  });
}
