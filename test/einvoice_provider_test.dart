import 'package:almaskan_erp/einvoice_outcome.dart';
import 'package:almaskan_erp/einvoice_provider.dart';
import 'package:almaskan_erp/einvoice_submission_register.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('a different provider routes independently and rejects crossed responses', () async {
    final sent = <String>[];
    var response = <String,dynamic>{'environment':'sandbox', 'company_id':7};
    final other = EdgeInvoiceProvider(
      id:'demo',
      sandboxFunction:'demo-practice', liveFunction:'demo-live',
      sandboxApproval:'https://demo.invalid/practice',
      liveApproval:'https://demo.invalid/live',
      transport:(endpoint,fields) async {
        sent.add(endpoint);
        expect(fields['company_id'],7);
        expect(fields['action'],'status');
        return FunctionResponse(status:200, data:response);
      },
    );
    await other.request(InvoiceMode.sandbox,7,'status');
    response = {'environment':'live','company_id':7};
    await other.request(InvoiceMode.live,7,'status');
    expect(sent,['demo-practice','demo-live']);
    await expectLater(other.request(InvoiceMode.sandbox,7,'status'),throwsStateError);
    response = {'environment':'sandbox','company_id':8};
    await expectLater(other.request(InvoiceMode.sandbox,7,'status'),throwsStateError);
    response = {'provider_id':'wafeq'};
    await expectLater(other.request(InvoiceMode.sandbox,7,'status'),throwsStateError);
    for (final k in ['provider','endpoint','company_id','environment','action']) {
      await expectLater(other.request(InvoiceMode.sandbox,7,'status',{k:'override'}),throwsArgumentError);
    }
    expect(sent.length,5);
    final uri = Uri.parse('https://demo.invalid/practice?state=test');
    expect(other.permitsApproval(InvoiceMode.sandbox,uri),isTrue);
    expect(other.permitsApproval(InvoiceMode.live,uri),isFalse);
    expect(invoiceProvider.permitsApproval(InvoiceMode.sandbox,uri),isFalse);
  });

  test('a stale answer or conflicting evidence cannot show a successful delivery', () {
    final row = {'status':'accepted','connection_matches':true,'tracking_state':'verified',
      'delivery_status':'forwarded','tax_observation':'simulated_reported','amount_status':'total_matched'};
    InvoiceSummary summary(Map change) => practiceSummary({...row,...change},currentValidation:true);
    expect(summary({}).title,'Forwarded');
    expect(summary({'tracking_state':'unavailable'}).tone,InvoiceTone.waiting);
    expect(summary({'amount_status':'mismatch'}).tone,InvoiceTone.attention);
    expect(summary({'xml_status':'mismatch'}).tone,InvoiceTone.attention);
    expect(summary({'connection_matches':false}).title,'View only');
    expect(summary({'status':'uncertain'}).hint,contains('Do not send'));
    expect(submissionLabel({'status':'accepted','delivery_status':'forwarded','reporting_status':'reported'}),'Forwarded and reported');
  });
}
