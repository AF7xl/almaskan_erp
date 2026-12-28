import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

// Only fixed synthetic stages may be printed; the browser console is not
// forwarded by flutter drive. Preserve completed evidence even on failure.
const stages=<String>[
  'Signup form navigation and invalid-input validation',
  'Sign in and submit company registration through UI',
  'Free pilot approval, welcome tour and dashboard',
  'Create customer and verify persisted database record',
  'Project creation, customer dropdown and relationship',
  'BOQ estimate, material/labour and markup calculation',
  'Quotation UI, exact 5% VAT, save and approval',
  '30% tax invoice conversion and exact totals',
  'Customer LPO registration and linked quotation values',
  'Receipt confirmation, allocation and outstanding balance',
  'Material expense, calculated VAT and project allocation',
  'Customer statement generation and outstanding amount',
  'Reports and unpaid invoice balance',
  'Finance, expenses, company settings and e-invoice mode navigation (no sends)',
  'Narrow mobile layout and drawer navigation',
  'Sign out returns to login',
];
Future<void> main() => integrationDriver(
  writeResponseOnFailure:true,
  responseDataCallback:(data) {
    final checks=data?['m49_passes'];
    if(checks==null)return; // The separate PDF driver has no journey stages.
    if(checks is! List || checks.length>stages.length)throw StateError('Invalid journey evidence');
    for(var i=0;i<checks.length;i++){
      if(checks[i]!=stages[i])throw StateError('Unexpected journey evidence');
      stdout.writeln('M49_PASS: ${stages[i]}');
    }
  },
);
