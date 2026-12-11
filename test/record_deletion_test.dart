import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:almaskan_erp/erp_theme.dart';
import 'package:almaskan_erp/records_workspace.dart';

void main(){
  test('deletion conflicts are explained separately from permissions',(){
    for(final error in [
      const PostgrestException(message:'Cannot delete project: linked documents exist.',code:'23503'),
      const PostgrestException(message:'Conflict',code:'409'),
      const PostgrestException(message:'Cannot delete project: linked documents exist.'),
    ]){
      expect(recordDeletionError(true,error),contains('including drafts'));
    }
    expect(recordDeletionError(false,const PostgrestException(message:'Conflict',code:'23503')),contains('linked projects or payments'));
    expect(recordDeletionError(true,const PostgrestException(message:'Company access denied',code:'42501')),contains('permission'));
    expect(recordDeletionError(true,const PostgrestException(message:'Unknown',code:'500')),contains('Deletion was not confirmed'));
  });
  for(final projects in [true,false]){
    testWidgets('${projects?'project':'customer'} cards default and require deletion confirmation',(tester) async{
      tester.view.physicalSize=const Size(1440,900);tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
      final records=<String,List<Record>>{
        'erp_customers':[{'id':'c','name':'Customer A','customer_type':'company'}],
        'erp_projects':[{'id':'p','name':'Project A','project_number':'PRJ-26-001','customer_id':'c','status':'enquiry'}],
        'erp_customer_contacts':[],
      };
      final table=projects?'erp_projects':'erp_customers';
      final name=projects?'Project A':'Customer A';
      final label=projects?'project':'customer';
      var deletes=0;
      await tester.pumpWidget(MaterialApp(theme:buildErpTheme(),home:Scaffold(body:SingleChildScrollView(child:RecordsWorkspace(
        companyId:1,projectsMode:projects,loader:(t,c) async=>records[t]!,
        reportLoader:(c,s,e) async=>{},
        deleter:(t,c,id) async{expect(t,table);expect(c,1);deletes++;records[t]!.removeWhere((r)=>r['id']==id);},
      )))));
      await tester.pumpAndSettle();
      expect(find.byType(DataTable),findsNothing);
      expect(find.text('Open $label'),findsOneWidget);
      await tester.tap(find.byTooltip('Actions for $name'));await tester.pumpAndSettle();
      await tester.tap(find.text('Delete $label'));await tester.pumpAndSettle();
      expect(find.text('Delete $label?'),findsOneWidget);
      await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
      expect(deletes,0);
      await tester.tap(find.byTooltip('Actions for $name'));await tester.pumpAndSettle();
      await tester.tap(find.text('Delete $label'));await tester.pumpAndSettle();
      await tester.tap(find.text('Delete permanently'));await tester.pumpAndSettle();
      expect(deletes,1);expect(find.text(name),findsNothing);
      expect(find.text('${projects?'Project':'Customer'} deleted successfully.'),findsOneWidget);
      expect(tester.takeException(),isNull);
    });
  }
}
