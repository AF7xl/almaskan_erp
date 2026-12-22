import 'dart:io';
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    final stages = data?['m49_stages'];
    if (stages is List && stages.every((value) => value is String &&
        value.startsWith('M49_PASS: ') && !value.contains('\n'))) {
      await File('qa-evidence/customer-stages.txt').writeAsString(
        stages.join('\n') + '\n',
      );
    }
  },
);
