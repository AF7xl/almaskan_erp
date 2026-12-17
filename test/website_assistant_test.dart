import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/website_assistant.dart';
import 'package:almaskan_erp/marketing_page.dart';

void main(){
  test('all public quick questions return their matching verified answers',(){
    for(final topic in websiteHelpTopics){
      expect(findWebsiteHelp(topic.question),same(topic));
    }
    expect(findWebsiteHelp('How much is the monthly subscription?')?.answer,publicPlanTerms);
    expect(findWebsiteHelp('How can I sign up?')?.answer,publicTrialTerms);
    expect(findWebsiteHelp('Do you support electronic invoicing?')?.destination,'einvoice');
    expect(findWebsiteHelp('How do I log in?')?.destination,'login');
    expect(findWebsiteHelp('What is the weather?'),isNull);
    expect(findWebsiteHelp(''),isNull);
    expect(publicPlanTerms,contains('billing is not active'));
    expect(publicTrialTerms,contains('not open'));
  });
  testWidgets('public assistant answers, navigates to pricing and preserves trial gate',(tester)async{
    tester.view.physicalSize=const Size(1440,1000);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var trials=0,logins=0;
    await tester.pumpWidget(MaterialApp(home:MarketingPage(onTrial:()=>trials++,onLogin:()=>logins++)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ask Infit about the product'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('How much does it cost?'));
    await tester.pumpAndSettle();
    expect(find.text(publicPlanTerms),findsWidgets);
    final priceAction=find.widgetWithText(TextButton,'View pricing');
    await tester.ensureVisible(priceAction);
    await tester.tap(priceAction);
    await tester.pumpAndSettle();
    expect(find.text('STANDARD PLAN'),findsOneWidget);
    expect(trials,0);
    await tester.tap(find.byTooltip('Ask Infit about the product'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('How do I start a free trial?'));
    await tester.pumpAndSettle();
    expect(find.text(publicTrialTerms),findsOneWidget);
    final start=find.descendant(of:find.byType(WebsiteAssistantPanel),matching:find.widgetWithText(TextButton,'Start free trial'));
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(trials,1);
    expect(logins,0);
    expect(tester.takeException(),isNull);
  });
  testWidgets('narrow public assistant supports unknown questions without changing customer data',(tester)async{
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home:MarketingPage(onTrial:(){},onLogin:(){})));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ask Infit about the product'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField),'What is the weather?');
    await tester.tap(find.byTooltip('Send website question'));
    await tester.pumpAndSettle();
    expect(find.text(websiteUnknownAnswer),findsOneWidget);
    expect(tester.takeException(),isNull);
    await tester.tap(find.byTooltip('Close website assistant'));
    await tester.pumpAndSettle();
    expect(find.byType(WebsiteAssistantPanel),findsNothing);
  });
}
