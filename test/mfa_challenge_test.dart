import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/mfa_challenge.dart';

void main(){
  test('only six numeric digits are accepted',(){
    expect(validAuthenticatorCode('012345'),isTrue);
    for(final code in ['12345','1234567','12345x',' 123456','']) {
      expect(validAuthenticatorCode(code),isFalse);
    }
  });
  testWidgets('challenge rejects invalid input and permits retry without retaining the code',(tester)async{
    var attempts=0;
    await tester.pumpWidget(MaterialApp(home:MfaChallenge(
      factors:const {'id':'Authenticator'},
      signOut:()async{},
      verify:(factor,code)async{
        expect(factor,'id');expect(code,'012345');
        attempts++;
        if(attempts==1)throw StateError('fixture rejection');
      },
    )));
    await tester.tap(find.text('Verify'));
    expect(attempts,0);
    await tester.enterText(find.byKey(const ValueKey('mfa-code')),'012345');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify'));await tester.pumpAndSettle();
    expect(attempts,1);
    expect(find.textContaining('Verification failed'),findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('mfa-code'))).controller!.text,isEmpty);
    await tester.enterText(find.byKey(const ValueKey('mfa-code')),'012345');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify'));await tester.pumpAndSettle();
    expect(attempts,2);
    expect(find.textContaining('Verification failed'),findsNothing);
  });
}
