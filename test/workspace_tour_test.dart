import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/live_workspace.dart';
import 'package:almaskan_erp/workspace_tour.dart';
import 'package:shared_preferences/shared_preferences.dart';

const cardKey = ValueKey('welcome-tour-card');
const nextKey = ValueKey('welcome-tour-next');
const targetKey = ValueKey('welcome-tour-target');

Widget testApp({String user = 'new-user', int company = 7}) => MaterialApp(
  home: LiveWorkspace(
    tourUserId: user,
    displayName: 'Afsal Test',
    companies: [{'id':company,'short_name':'Test','legal_name':'Synthetic company'}],
    onSignOut: () async {},
    onRefreshAccess: () async {},
    dashboardLoader: (id,start,end) async => {
      'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},
      'attention':<String,dynamic>{},'activity':[],
    },
    reportLoader: (id,start,end) async => {
      'company_id':id,'current':<String,dynamic>{},'period':<String,dynamic>{},
      'projects':[],'customers':[],'months':[],
    },
  ),
);

Finder cardText(String text) => find.descendant(
  of: find.byKey(cardKey), matching: find.text(text),
);

void main() {
  void setSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('tour dismissal keys are scoped to user and company', () {
    final key = workspaceTourStorageKey('a',7);
    expect(key, isNot(workspaceTourStorageKey('b',7)));
    expect(key, isNot(workspaceTourStorageKey('a',8)));
  });

  testWidgets('desktop welcome highlights navigation controls, advances and finishes',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    setSize(tester, const Size(1400,900));
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();
    expect(cardText('Hello, Afsal!'), findsOneWidget);
    expect(cardText('Welcome to InfitBooks'), findsOneWidget);
    expect(find.text('Ask Infit'), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);

    await tester.tap(find.byKey(nextKey));
    await tester.pumpAndSettle();
    expect(cardText('Choose your company'), findsOneWidget);
    await tester.tap(find.byKey(nextKey));
    await tester.pumpAndSettle();
    expect(cardText('Your business at a glance'), findsOneWidget);
    expect(find.byKey(targetKey), findsOneWidget);
    await tester.tap(find.byKey(targetKey));
    await tester.pumpAndSettle();
    expect(cardText('Set up your company'), findsOneWidget);
    await tester.tap(cardText('Back'));
    await tester.pumpAndSettle();
    expect(cardText('Your business at a glance'), findsOneWidget);

    for(var i=2;i<workspaceTourSteps.length;i++) {
      expect(cardText(workspaceTourSteps[i].title), findsOneWidget);
      final rect = tester.getRect(find.byKey(cardKey));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(1400));
      expect(rect.bottom, lessThanOrEqualTo(900));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(nextKey));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(cardKey), findsNothing);
    expect((await SharedPreferences.getInstance()).getBool(
      workspaceTourStorageKey('new-user',7)), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dismissal persists, manual replay works, and other accounts get a welcome',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    setSize(tester, const Size(1400,900));
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();
    await tester.tap(cardText('Maybe later'));
    await tester.pumpAndSettle();
    expect(find.byKey(cardKey), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();
    expect(find.byKey(cardKey), findsNothing);

    await tester.ensureVisible(find.text('Take a tour'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take a tour'));
    await tester.pumpAndSettle();
    expect(cardText('Welcome to InfitBooks'), findsOneWidget);
    await tester.tap(cardText('Maybe later'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(testApp(company:8));
    await tester.pumpAndSettle();
    expect(cardText('Welcome to InfitBooks'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow welcome opens the actual navigation drawer and highlights its item',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    setSize(tester, const Size(600,800));
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(nextKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(nextKey));
    await tester.pumpAndSettle();
    expect(cardText('Click the highlighted menu to find Dashboard.'), findsOneWidget);
    await tester.tap(find.byKey(targetKey));
    await tester.pumpAndSettle();
    expect(cardText('Click the highlighted Dashboard button, or select Next.'), findsOneWidget);
    expect(find.byKey(targetKey), findsOneWidget);
    await tester.tap(find.byKey(targetKey));
    await tester.pumpAndSettle();
    expect(cardText('Set up your company'), findsOneWidget);
    await tester.tap(cardText('Skip tour'));
    await tester.pumpAndSettle();
    expect(find.byKey(cardKey), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
