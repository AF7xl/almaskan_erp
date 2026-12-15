import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/invite_password_setup.dart';

void main() {
  testWidgets('Invitation password validation and separate company approval', (tester) async {
    final saves = <String>[];
    var refreshes = 0;
    var signOuts = 0;
    await tester.pumpWidget(MaterialApp(home: InvitePasswordSetup(
      save: (value) async { saves.add(value); },
      refreshAccess: () async { refreshes++; },
      signOut: () async { signOuts++; },
    )));
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'short');
    await tester.enterText(fields.at(1), 'short');
    await tester.tap(find.text('Save password'));
    await tester.pumpAndSettle();
    expect(saves, isEmpty);
    await tester.enterText(fields.at(0), 'synthetic-password-123');
    await tester.enterText(fields.at(1), 'different-password');
    await tester.tap(find.text('Save password'));
    await tester.pumpAndSettle();
    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(saves, isEmpty);
    await tester.enterText(fields.at(1), 'synthetic-password-123');
    await tester.tap(find.text('Save password'));
    await tester.pumpAndSettle();
    expect(saves, ['synthetic-password-123']);
    expect(find.textContaining('administrator must activate'), findsOneWidget);
    await tester.ensureVisible(find.text('Check company activation'));
    await tester.tap(find.text('Check company activation'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign out'));
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    expect(signOuts, 1);
  });
}
