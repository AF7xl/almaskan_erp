import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:almaskan_erp/main.dart' as app;

const email=String.fromEnvironment('QA_EMAIL');
const password=String.fromEnvironment('QA_PASSWORD');
const customerName='QA Browser Customer';
const projectName='QA Browser Project';
const quoteSubject='QA Browser ceiling quotation';

Finder field(String label)=>find.byWidgetPredicate((w)=>w is TextField&&w.decoration?.labelText==label);
Finder chip(String label)=>find.widgetWithText(ChoiceChip,label);

Future<void> waitFor(WidgetTester t,Finder f,{String? description,int seconds=35}) async {
  final watch=Stopwatch()..start();
  while(f.evaluate().isEmpty&&watch.elapsed<Duration(seconds:seconds)){
    await t.pump(const Duration(milliseconds:200));
    await Future<void>.delayed(const Duration(milliseconds:100));
  }
  expect(f,findsWidgets,reason:description??'Expected interactive screen element');
}
Future<void> frames(WidgetTester t) async {
  for(var i=0;i<6;i++){await t.pump(const Duration(milliseconds:100));}
}
Future<void> tap(WidgetTester t,Finder f,{String? description}) async {
  await waitFor(t,f,description:description);
  final item=f.first;
  await t.ensureVisible(item);
  await frames(t);
  await t.tap(item);
  await frames(t);
}
Future<void> enter(WidgetTester t,Finder f,String value) async {
  await waitFor(t,f);
  await t.ensureVisible(f.first);
  await frames(t);
  await t.enterText(f.first,value);
  await frames(t);
}
Future<void> gone(WidgetTester t,Finder f,String label) async {
  final watch=Stopwatch()..start();
  while(f.evaluate().isNotEmpty&&watch.elapsed< const Duration(seconds:35)){
    await t.pump(const Duration(milliseconds:200));
    await Future<void>.delayed(const Duration(milliseconds:100));
  }
  expect(f,findsNothing,reason:label);
}
final passedStages=<String>[];
void mark(String stage) {
  passedStages.add(stage);
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().reportData={'m49_passes':List<String>.of(passedStages)};
}
Future<void> module(WidgetTester t,String name,String expected) async{
  // Desktop sidebar navigation uses a tooltip and text label.
  await tap(t,find.byTooltip(name),description:'Navigate to $name');
  await waitFor(t,find.text(expected),description:'$name contents load');
}

void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('M49 local Chrome customer journey', (t) async {
    var phase='initial_environment';
    try {
    expect(const String.fromEnvironment('ERP_ENV'),'local');
    phase='loopback_backend';
    expect(Uri.parse(const String.fromEnvironment('ERP_BACKEND_URL')).host,
        anyOf('127.0.0.1','localhost'));
    phase='synthetic_account';
    expect(email.endsWith('@example.com'),isTrue);
    expect(password.isNotEmpty,isTrue);
    phase='viewport_setup';
    t.view.devicePixelRatio=1;
    t.view.physicalSize=const Size(1500,1000);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    debugPrint('M49_CHECKPOINT: app startup');
    phase='app_startup';
    await app.main();
    phase='login_screen';
    await waitFor(t,find.text('Welcome back'));
    debugPrint('M49_CHECKPOINT: login visible');
    phase='signup_navigation';
    await tap(t,find.text('Create an account'));
    await waitFor(t,field('Confirm password'));
    debugPrint('M49_CHECKPOINT: signup visible');
    phase='signup_validation';
    await tap(t,find.widgetWithText(FilledButton,'Create account'));
    await waitFor(t,find.textContaining('matching passwords'));
    debugPrint('M49_CHECKPOINT: signup validation visible');
    phase='return_to_login';
    await tap(t,find.text('Already have an account? Sign in'));
    await waitFor(t,find.text('Welcome back'));
    mark('Signup form navigation and invalid-input validation');
    phase='after_checkpoint_1';
    await enter(t,field('Company email'),email);
    await enter(t,field('Password'),password);
    await tap(t,find.widgetWithText(FilledButton,'Sign in'));
    await waitFor(t,field('Legal company name'),description:'Confirmed applicant registration form');
    await enter(t,field('Legal company name'),'QA Browser Company');
    await enter(t,field('Short company name'),'QA Browser');
    await enter(t,field('Owner name'),'Synthetic QA owner');
    await tap(t,find.text('Submit access request'));
    await waitFor(t,find.text('Awaiting approval'));
    mark('Sign in and submit company registration through UI');
    phase='after_checkpoint_2';
    // Approval is performed by isolated MFA operator fixture, not a UI bypass.
    for(var i=0;i<20;i++){
      // Current first-login subscription welcome is explicit and must not be bypassed.
      if(find.text('Continue with free access').evaluate().isNotEmpty){
        await tap(t,find.text('Continue with free access'));
      }
      if(find.text('Welcome to InfitBooks').evaluate().isNotEmpty||find.byTooltip('Customers').evaluate().isNotEmpty)break;
      if(find.text('Refresh status').evaluate().isNotEmpty)await tap(t,find.text('Refresh status'));
      await Future<void>.delayed(const Duration(seconds:1));
      await frames(t);
    }
    await waitFor(t,find.text('Welcome to InfitBooks'));
    await tap(t,find.text('Start tour'));
    await waitFor(t,find.text('Next'));
    await tap(t,find.text('Skip tour'));
    await waitFor(t,find.text('Your business at a glance.'));
    mark('Free pilot approval, welcome tour and dashboard');
    phase='after_checkpoint_3';
    final client=Supabase.instance.client;
    final company=await client.from('erp_company').select('id').single();
    final cid=company['id'];
    // All business objects below are written by taps and forms. API reads verify persistence.
    await module(t,'Customers','Customer register');
    await tap(t,find.text('New customer'));
    await enter(t,field('Legal / customer name'),customerName);
    await tap(t,find.text('Save customer profile'));
    await gone(t,find.text('Save customer profile'),'Customer editor must close after successful save');
    await waitFor(t,find.text(customerName));
    final c=await client.from('erp_customers').select('id').eq('company_id',cid).eq('name',customerName).single();
    mark('Create customer and verify persisted database record');
    phase='after_checkpoint_4';
    await module(t,'Projects','Project register');
    await tap(t,find.text('New project'));
    await waitFor(t,field('Project name'));
    await tap(t,find.descendant(of:find.byType(AlertDialog),matching:find.byType(DropdownButton<String>)));
    await tap(t,find.text(customerName).last);
    await enter(t,field('Project name'),projectName);
    await tap(t,find.text('Save'));
    await gone(t,field('Project name'),'Project save must close editor');
    await waitFor(t,find.text(projectName));
    final p=await client.from('erp_projects').select('id,customer_id').eq('name',projectName).eq('company_id',cid).single();
    expect(p['customer_id'],c['id']);
    mark('Project creation, customer dropdown and relationship');
    phase='after_checkpoint_5';
    await tap(t,find.text(projectName));
    await waitFor(t,chip('Estimation & BOQ'));
    await tap(t,chip('Estimation & BOQ'));
    await tap(t,find.text('New estimate'));
    await enter(t,field('Subject'),'QA Browser BOQ');
    await enter(t,field('Work description'),'Ceiling installation');
    await enter(t,field('Quantity'),'10');
    await enter(t,field('Unit (e.g. SQM)'),'SQM');
    await enter(t,field('Material'),'40');
    await enter(t,field('Labour'),'20');
    await enter(t,field('Profit markup on cost (%)'),'25');
    await tap(t,find.text('Save estimate'));
    await gone(t,field('Work description'),'Estimate editor must close');
    await waitFor(t,find.text('QA Browser BOQ'));
    final estimate=await client.from('erp_project_estimates').select('cost_fils,selling_fils').eq('project_id',p['id']).single();
    expect(estimate['cost_fils'],60000);
    expect(estimate['selling_fils'],75000);
    mark('BOQ estimate, material/labour and markup calculation');
    phase='after_checkpoint_6';
    await tap(t,chip('Quotations'));
    await tap(t,find.text('New Quotation'));
    await enter(t,field('Subject *'),quoteSubject);
    await enter(t,field('Description *'),'Ceiling installation');
    await enter(t,field('Qty'),'10');
    await enter(t,field('Rate AED'),'100');
    await tap(t,find.text('Save'));
    await gone(t,field('Qty'),'Quotation editor must close after save');
    await waitFor(t,find.byType(ExpansionTile));
    final q=await client.from('erp_quotes').select('id,quote_number,net_fils,vat_fils,status').eq('project_id',p['id']).eq('subject',quoteSubject).single();
    expect(q['net_fils'],100000);
    expect(q['vat_fils'],5000);
    expect(q['status'],'issued');
    await tap(t,find.byType(ExpansionTile));
    await tap(t,find.text('Approve'));
    await tap(t,find.widgetWithText(FilledButton,'Confirm'));
    await waitFor(t,find.text('Create tax invoice'));
    final approved=await client.from('erp_quotes').select('status').eq('id',q['id']).single();
    expect(approved['status'],'approved');
    mark('Quotation UI, exact 5% VAT, save and approval');
    phase='after_checkpoint_7';
    await tap(t,find.text('Create tax invoice'));
    await enter(t,find.byKey(const ValueKey('tax-percentage')),'30');
    await tap(t,find.text('Save'));
    await gone(t,find.byKey(const ValueKey('tax-percentage')),'Tax invoice editor must close');
    final inv=await client.from('erp_invoices').select('id,net_fils,vat_fils,total_fils,status').eq('project_id',p['id']).single();
    expect(inv['net_fils'],30000);
    expect(inv['vat_fils'],1500);
    expect(inv['total_fils'],31500);
    expect(inv['status'],'issued');
    mark('30% tax invoice conversion and exact totals');
    phase='after_checkpoint_8';
    await tap(t,chip('LPOs'));
    await tap(t,find.text('Register customer LPO'));
    await tap(t,find.text('Choose approved quotation'));
    await tap(t,find.text(q['quote_number'] as String).last);
    await enter(t,field('Customer LPO reference'),'QA-BROWSER-LPO-001');
    await enter(t,field('Order value excluding VAT (AED)'),'1000');
    await enter(t,field('VAT amount as shown on order (AED)'),'50');
    await tap(t,find.text('Record LPO'));
    await gone(t,field('Customer LPO reference'),'LPO editor must close');
    await waitFor(t,find.text('LPO reference: QA-BROWSER-LPO-001'));
    final lpo=await client.from('erp_project_lpos').select('net_fils,vat_fils').eq('project_id',p['id']).single();
    expect(lpo['net_fils'],100000);
    expect(lpo['vat_fils'],5000);
    mark('Customer LPO registration and linked quotation values');
    phase='after_checkpoint_9';
    await tap(t,chip('Payments'));
    await tap(t,find.text('New receipt'));
    await enter(t,find.byKey(const ValueKey('receipt-amount')),'100');
    await enter(t,find.byKey(ValueKey('allocation-${inv['id']}')),'100');
    await tap(t,find.text('Record receipt'));
    await tap(t,find.widgetWithText(FilledButton,'Confirm'));
    await gone(t,find.byKey(const ValueKey('receipt-amount')),'Receipt editor must close');
    final bal=await client.from('erp_invoice_balances').select('outstanding_fils').eq('id',inv['id']).single();
    expect(bal['outstanding_fils'],21500);
    mark('Receipt confirmation, allocation and outstanding balance');
    phase='after_checkpoint_10';
    await tap(t,chip('Material expenses'));
    await tap(t,find.text('Detailed entry'));
    await enter(t,find.byKey(const ValueKey('expense-invoice')),'QA-BROWSER-001');
    await enter(t,find.byKey(const ValueKey('expense-supplier')),'QA Browser Supplier');
    await enter(t,find.byKey(const ValueKey('expense-net')),'50');
    await tap(t,find.text('Calculate 5% VAT (if applicable)'));
    await tap(t,find.text('Fill remaining'));
    await tap(t,find.text('Save expense'));
    await gone(t,find.byKey(const ValueKey('expense-invoice')),'Expense editor must close');
    final expense=await client.from('erp_expenses').select('net_fils,vat_fils,gross_fils').eq('invoice_reference','QA-BROWSER-001').single();
    expect(expense['net_fils'],5000);
    expect(expense['vat_fils'],250);
    expect(expense['gross_fils'],5250);
    mark('Material expense, calculated VAT and project allocation');
    phase='after_checkpoint_11';
    await module(t,'Customers','Customer register');
    await tap(t,find.text(customerName));
    await tap(t,chip('Statement'));
    await tap(t,find.widgetWithText(FilledButton,'Generate statement'));
    await waitFor(t,find.text('Outstanding invoice statement'));
    await waitFor(t,find.textContaining('215.00'));
    mark('Customer statement generation and outstanding amount');
    phase='after_checkpoint_12';
    await module(t,'Reports','Summary');
    await tap(t,chip('Unpaid Invoices'));
    await waitFor(t,find.textContaining('215.00'));
    mark('Reports and unpaid invoice balance');
    phase='after_checkpoint_13';
    await module(t,'Finance','New receipt');
    await module(t,'Expenses','Expense register');
    await module(t,'Settings','Company settings');
    await module(t,'E-Invoicing','Sandbox');
    await tap(t,chip('Live'));
    await tap(t,chip('Sandbox'));
    mark('Finance, expenses, company settings and e-invoice mode navigation (no sends)');
    phase='after_checkpoint_14';
    await tap(t,find.byTooltip('Dashboard'));
    t.view.physicalSize=const Size(390,844);
    await frames(t);
    await waitFor(t,find.byIcon(Icons.menu));
    await tap(t,find.byIcon(Icons.menu));
    await tap(t,find.byTooltip('Customers'));
    await waitFor(t,find.text('Customer register'));
    expect(t.takeException(),isNull);
    mark('Narrow mobile layout and drawer navigation');
    phase='after_checkpoint_15';
    t.view.physicalSize=const Size(1500,1000);
    await frames(t);
    await tap(t,find.byTooltip('Sign out'));
    await waitFor(t,find.text('Welcome back'));
    mark('Sign out returns to login');
    phase='after_checkpoint_16';
    } catch (error,stack) {
      // Report only a fixed phase identifier, never account inputs or payloads.
      Error.throwWithStackTrace(TestFailure('M49_FAILED_STAGE:$phase'),stack);
    }
  },timeout:const Timeout(Duration(minutes:20)));
}
