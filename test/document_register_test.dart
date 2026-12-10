import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/document_register.dart';
import 'package:almaskan_erp/document_editor_shell.dart';
import 'package:almaskan_erp/erp_theme.dart';

void main(){
  test('document search and status filtering do not change source records',(){
    final source=[('QT-26-01','Ceiling','approved'),('QT-26-01-R1','Ceiling revised','draft'),('QT-26-02','Partition','issued')];
    final result=filterDocuments(source,'  ceiling ','draft',searchable:(r)=>'${r.$1} ${r.$2}',state:(r)=>r.$3);
    expect(result,[source[1]]);expect(source.length,3);
    expect(filterDocuments(source,'qt-26-01','all',searchable:(r)=>'${r.$1} ${r.$2}',state:(r)=>r.$3),hasLength(2));
  });
  testWidgets('register filters and clears search on narrow display',(tester) async{
    tester.view.physicalSize=const Size(320,700);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    final search=TextEditingController();
    addTearDown(search.dispose);
    var status='all';var refreshes=0;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:SingleChildScrollView(child:StatefulBuilder(builder:(context,setState)=>DocumentRegisterToolbar(
      title:'Quotation register',description:'Project documents',createLabel:'New quotation',total:2,visible:2,search:search,status:status,statuses:const {'all':'All versions','draft':'Draft','issued':'Issued'},onSearch:(_)=>setState((){}),onStatus:(v)=>setState(()=>status=v),onRefresh:()=>refreshes++,onCreate:(){},
    ))))));
    await tester.enterText(find.byType(TextField),'QT-26');await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear document search'));await tester.pumpAndSettle();expect(search.text,isEmpty);
    await tester.tap(find.text('Draft'));await tester.pumpAndSettle();expect(status,'draft');
    await tester.tap(find.text('Refresh'));expect(refreshes,1);
    expect(tester.takeException(),isNull);
  });
  testWidgets('document editor actions remain reachable across desktop and narrow widths',(tester) async{
    tester.view.physicalSize=const Size(1440,900);tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
    var saves=0;
    await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:DocumentEditorShell(title:'Correct administrative expense',subtitle:'An example company with a very long legal name',dirty:true,onCancel:(){},onSave:()=>saves++,onReview:(){},saveLabel:'Save expense',main:const SizedBox(height:1000,child:Text('Main fields')),summary:const Text('Summary'))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('document-summary-scroll')),findsOneWidget);
    await tester.tap(find.text('Save expense'));expect(saves,1);
    for(final width in [1280.0,1024.0,768.0,390.0,320.0]){
      tester.view.physicalSize=Size(width,700);await tester.pumpAndSettle();
      expect(find.text('Save expense'),findsOneWidget);
      expect(tester.takeException(),isNull);
    }
    await tester.tap(find.text('Save expense'));expect(saves,2);
  });
}
