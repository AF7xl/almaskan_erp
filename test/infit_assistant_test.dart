import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/infit_assistant.dart';
import 'package:almaskan_erp/live_workspace.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main(){
  test('product guidance routes to relevant topics and never invents unknown answers',(){
    expect(findInfitHelp('How do I create a quotation?')?.module,'projects');
    expect(findInfitHelp('How do I prepare an e-invoice?')?.module,'einvoicing');
    expect(findInfitHelp('How to add company logo?')?.module,'settings');
    expect(findInfitHelp('Where is my outstanding balance?')?.module,'finance');
    expect(findInfitHelp('BOQ markup')?.title,'Estimation and BOQ');
    expect(findInfitHelp('What is the weather?'),isNull);
    expect(findInfitHelp(''),isNull);
    expect(infitTour.length,infitHelpTopics.length);
  });
  testWidgets('tour can show a section, skip and answer questions',(tester)async{
    final navigation=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:InfitAssistantPanel(welcome:true,onNavigate:navigation.add))));
    expect(find.text('Welcome to InfitBooks!'),findsOneWidget);
    await tester.tap(find.text('Show this section'));
    expect(navigation,['settings']);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Add a customer'),findsOneWidget);
    await tester.tap(find.text('Skip tour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a quotation'));
    await tester.pumpAndSettle();
    expect(find.text(infitHelpTopics[4].answer),findsOneWidget);
    await tester.enterText(find.byType(TextField),'What is the weather?');
    await tester.tap(find.byTooltip('Send question'));
    await tester.pumpAndSettle();
    expect(find.text(infitUnknownAnswer),findsOneWidget);
  });
  testWidgets('welcome appears once per account on this device and manual help remains available',(tester)async{
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize=const Size(1200,900);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget app()=>MaterialApp(home:LiveWorkspace(
      assistantUserId:'synthetic-user',displayName:'Synthetic administrator',
      companies:const [{'id':1,'short_name':'Test','legal_name':'Synthetic company'}],
      onSignOut:() async{},onRefreshAccess:() async{},
      dashboardLoader:(id,start,end)async=>{'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'attention':<String,dynamic>{},'activity':[]},
      reportLoader:(id,start,end)async=>{'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'projects':[],'customers':[],'months':[]},
    ));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Welcome to InfitBooks!'),findsOneWidget);
    await tester.tap(find.byTooltip('Close assistant'));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getBool('infit.assistant.welcome.v1.synthetic-user'),isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Welcome to InfitBooks!'),findsNothing);
    await tester.tap(find.text('Ask Infit'));
    await tester.pumpAndSettle();
    expect(find.text('Start tour'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
