import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/infit_assistant.dart';
import 'package:almaskan_erp/live_workspace.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main(){
  test('contextual field explanations retain the prior field across follow-up questions',(){
    final first=guideReply('What is TRN?',screen:guideTasks.first);
    expect(first.field,'trn');
    expect(first.text,contains('15-digit'));
    final next=guideReply("What if I don't have one?",previous:first.topic,previousField:first.field);
    expect(next.field,'trn');
    expect(next.text,contains('do not invent it'));
    expect(guideTopic('How do I prepare an e-invoice?')?.id,'einvoice');
    expect(guideTopic('How to add company logo?')?.id,'design');
    expect(guideTopic('BOQ markup')?.id,'estimate');
    expect(guideReply('What is the weather?').topic,isNull);
  });
  test('guide distinguishes real save events from self-confirmation and skipped work',()async{
    SharedPreferences.setMockInitialValues({});
    final guide=InfitGuideController(),owner=Object();
    final navigation=<String>[];
    await guide.bind(owner,'user-a',11,(task){navigation.add(task.id);return true;});
    expect(guide.visible,isTrue);
    expect(guide.current.id,'profile');
    guide.record(12,'profile');
    expect(guide.done,0);
    guide.advance(status:'verified');
    expect(guide.current.id,'profile');
    guide.record(11,'profile');
    guide.advance(status:'verified');
    expect(guide.current.id,'design');
    expect(navigation,['design']);
    guide.advance(status:'skipped');
    expect(guide.completed['design'],'skipped');
    guide.advance(status:'confirmed');
    expect(guide.completed['customer'],'confirmed');
    guide.ask('How do I create a quotation?');
    guide.hide();
    guide.show();
    expect(guide.messages.last.$3?.id,'quote');
    guide.detach(owner);
    await guide.bind(Object(),'user-a',12,(_)=>true);
    expect(guide.completed,isEmpty);
    expect(guide.messages.length,1);
    await guide.bind(Object(),'user-a',11,(_)=>true);
    expect(guide.completed,{'profile':'verified','design':'skipped','customer':'confirmed'});
    expect(guide.current.id,'project');
    guide.dispose();
  });
  testWidgets('assistant survives navigation into a new editor and can answer follow-ups',(tester)async{
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize=const Size(1400,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late InfitGuideController guide;
    await tester.pumpWidget(MaterialApp(
      builder:(context,child)=>InfitGuideHost(child:child!),
      home:Builder(builder:(context){
        guide=InfitGuideScope.of(context)!;
        return Scaffold(body:FilledButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const Scaffold(body:Text('First quotation editor')))),child:const Text('Open editor')));
      }),
    ));
    await guide.bind(Object(),'user-a',11,(_)=>true);
    await tester.pumpAndSettle();
    guide.pause();
    guide.setScreen('company profile');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'What is TRN?');
    await tester.tap(find.byTooltip('Send question'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    expect(find.text('First quotation editor'),findsOneWidget);
    expect(find.text('Infit Assistant'),findsOneWidget);
    await tester.enterText(find.byType(TextField),"What if I don't have one?");
    await tester.tap(find.byTooltip('Send question'));
    await tester.pumpAndSettle();
    expect(find.textContaining('do not invent it'),findsWidgets);
    expect(guide.messages.where((m)=>m.$1).length,2);
    expect(tester.takeException(),isNull);
  });
  testWidgets('assistant has its own working overlay on desktop and narrow layouts',(tester)async{
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize=const Size(1400,900);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late InfitGuideController guide;
    await tester.pumpWidget(MaterialApp(
      builder:(context,child)=>InfitGuideHost(child:child!),
      home:Builder(builder:(context){
        guide=InfitGuideScope.of(context)!;
        return const Scaffold(body:Text('ERP workspace'));
      }),
    ));
    await guide.bind(Object(),'overlay-test',1,(_)=>true);
    await tester.pumpAndSettle();
    guide.pause();
    await tester.pumpAndSettle();

    for(final size in const [Size(1400,900),Size(900,700)]){
      tester.view.physicalSize=size;
      await tester.pumpAndSettle();
      final panel=find.byType(InfitAssistantPanel);
      final input=find.descendant(of:panel,matching:find.byType(TextField));
      final panelOverlay=Overlay.maybeOf(tester.element(input));
      final workspaceOverlay=Overlay.maybeOf(tester.element(find.text('ERP workspace')));
      expect(panelOverlay,isNotNull);
      expect(workspaceOverlay,isNotNull);
      expect(panelOverlay,isNot(same(workspaceOverlay)));
      final bounds=tester.getRect(panel);
      expect(bounds.left,greaterThanOrEqualTo(0));
      expect(bounds.top,greaterThanOrEqualTo(0));
      expect(bounds.right,lessThanOrEqualTo(size.width));
      expect(bounds.bottom,lessThanOrEqualTo(size.height));

      final count=guide.messages.length;
      await tester.enterText(input,'How do I create a quotation?');
      await tester.tap(find.byTooltip('Send question'));
      await tester.pumpAndSettle();
      expect(guide.messages.length,count+2);
      expect(guide.messages.last.$3?.id,'quote');
      expect(tester.takeException(),isNull);

      await tester.tap(find.byTooltip('Minimize assistant'));
      await tester.pumpAndSettle();
      expect(panel,findsNothing);
      expect(find.text('ERP workspace'),findsOneWidget);
      guide.show();
      await tester.pumpAndSettle();
      expect(panel,findsOneWidget);
      expect(tester.takeException(),isNull);
    }
  });
  testWidgets('welcome appears once per account and company and can resume manually',(tester)async{
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize=const Size(1400,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget app()=>MaterialApp(builder:(context,child)=>InfitGuideHost(child:child!),home:LiveWorkspace(
      assistantUserId:'synthetic-user',displayName:'Synthetic administrator',
      companies:const [{'id':1,'short_name':'Test','legal_name':'Synthetic company'}],
      onSignOut:() async{},onRefreshAccess:() async{},
      dashboardLoader:(id,start,end)async=>{'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'attention':<String,dynamic>{},'activity':[]},
      reportLoader:(id,start,end)async=>{'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},'projects':[],'customers':[],'months':[]},
    ));
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Set up your company'),findsOneWidget);
    await tester.tap(find.byTooltip('Minimize assistant'));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getBool('infit.guide.v2.synthetic-user.1.welcomed'),isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Set up your company'),findsNothing);
    await tester.tap(find.text('Ask Infit'));
    await tester.pumpAndSettle();
    expect(find.text('Set up your company'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}
