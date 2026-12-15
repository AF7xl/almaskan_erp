import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/company_settings.dart';

void main(){
  test('document defaults save does not persist unsaved company identity',(){
    final saved=<String,dynamic>{for(final k in profileFields.keys)k:'saved-$k'};
    final draft=<String,String>{for(final k in profileFields.keys)k:' edited-$k '};
    final payload=settingsSectionPayload(saved,draft,defaultsOnly:true);
    expect(payload.keys.toSet(),profileFields.keys.toSet());
    for(final k in profileFields.keys){
      expect(payload[k],serviceDefaultKeys.contains(k)?'edited-$k':'saved-$k');
    }
  });
  test('company profile save preserves existing document defaults',(){
    final saved=<String,dynamic>{for(final k in profileFields.keys)k:'saved-$k'};
    final draft=<String,String>{for(final k in profileFields.keys)k:' edited-$k '};
    final payload=settingsSectionPayload(saved,draft,defaultsOnly:false);
    for(final k in profileFields.keys){
      expect(payload[k],serviceDefaultKeys.contains(k)?'saved-$k':'edited-$k');
    }
    expect(serviceDefaultKeys,{'quotation_terms','quotation_subject','quotation_notes','invoice_subject','invoice_notes','additional_units'});
  });
}
