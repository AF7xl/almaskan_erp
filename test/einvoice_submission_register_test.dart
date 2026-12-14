import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/einvoice_submission_register.dart';
void main(){
  test('submission status distinguishes accepted, reporting and delivery',(){
    expect(submissionLabel({'status':'accepted'}),'Accepted — verification pending');
    expect(submissionLabel({'status':'uncertain'}),'Submission unconfirmed');
    expect(submissionLabel({'status':'accepted','delivery_status':'delivered_confirmed','reporting_status':'reported'}),'Delivered and reported');
    expect(submissionLabel({'status':'accepted','delivery_status':'delivered_confirmed','reporting_status':'withdrawn'}),'Needs attention');
  });
  testWidgets('live register only shows scoped production records', (tester) async {
    Future<Map<String,dynamic>> call(int company,String action) async{
      expect(action,'list_submissions');
      return {'company_id':company,'environment':'live','send_enabled':false,'rows':[
        {'company_id':1,'invoice_number':'CI-ONE','total_fils':10000,'status':'uncertain'},
        {'company_id':2,'invoice_number':'CI-TWO','status':'accepted','delivery_status':'delivered_confirmed','reporting_status':'reported'},
      ]};
    }
    Widget page(int id)=>MaterialApp(home:Scaffold(body:SingleChildScrollView(child:EInvoiceSubmissionRegister(companyId:id,call:call))));
    await tester.pumpWidget(page(1));await tester.pumpAndSettle();
    expect(find.textContaining('CI-ONE'),findsOneWidget);
    expect(find.textContaining('CI-TWO'),findsNothing);
    await tester.pumpWidget(page(2));await tester.pumpAndSettle();
    expect(find.textContaining('CI-ONE'),findsNothing);
    expect(find.textContaining('CI-TWO'),findsOneWidget);
    expect(find.textContaining('Delivered and reported'),findsOneWidget);
  });
}
