import 'incident_monitor.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum InvoiceMode { sandbox, live }

typedef InvoiceTransport = Future<FunctionResponse> Function(
    String endpoint, Map<String, dynamic> body);

/// Deployment configuration. Never build these values from a form, URL or invoice.
/// Credentials and authorization grants are held only by the selected server.
const invoiceProviderName = 'Wafeq';
const EInvoiceProvider invoiceProvider = EdgeInvoiceProvider(
  id: 'wafeq',
  sandboxFunction: 'wafeq-sandbox-connect',
  liveFunction: 'wafeq-live-connect',
  sandboxApproval: 'https://einvoicing.wafeq.com/sandbox/oauth/authorize',
  liveApproval: 'https://einvoicing.wafeq.com/oauth/authorize',
);

abstract interface class EInvoiceProvider {
  String get id;
  bool permitsApproval(InvoiceMode mode, Uri url);
  Future<FunctionResponse> request(InvoiceMode mode, int company, String action,
      [Map<String, dynamic> fields = const {}]);
}

class EdgeInvoiceProvider implements EInvoiceProvider {
  const EdgeInvoiceProvider({
    required this.id,
    required this.sandboxFunction,
    required this.liveFunction,
    required this.sandboxApproval,
    required this.liveApproval,
    this.transport,
  });

  @override
  final String id;
  final String sandboxFunction, liveFunction, sandboxApproval, liveApproval;
  final InvoiceTransport? transport;

  @override
  bool permitsApproval(InvoiceMode mode, Uri url) {
    final expected = Uri.parse(mode == InvoiceMode.live ? liveApproval : sandboxApproval);
    return liveApproval != sandboxApproval && url.scheme == 'https' &&
        url.host == expected.host && url.port == 443 && url.userInfo.isEmpty &&
        url.path == expected.path && !url.hasFragment;
  }

  @override
  Future<FunctionResponse> request(InvoiceMode mode, int company, String action,
      [Map<String, dynamic> fields = const {}]) async {
    if (company <= 0 || action.isEmpty || sandboxFunction == liveFunction ||
        fields.keys.any(const {'company_id','action','provider','provider_id','environment','endpoint','table'}.contains)) {
      throw ArgumentError('Invalid e-invoice request');
    }
    final target = mode == InvoiceMode.live ? liveFunction : sandboxFunction;
    final body = {...fields, 'company_id':company, 'action':action};
    final operation=mode==InvoiceMode.live?ErpOperation.liveRequest:ErpOperation.sandboxRequest;
    try {
      final response = await (transport?.call(target, body) ??
          Supabase.instance.client.functions.invoke(target, body:body));
      final data = response.data;
      if (data is Map && ((data['environment'] != null && data['environment'] != mode.name) ||
          (data['company_id'] != null && data['company_id'] != company) ||
          (data['provider_id'] != null && data['provider_id'] != id) ||
          (mode == InvoiceMode.sandbox && data['send_enabled'] == true))) {
        throw StateError('Unexpected e-invoice response');
      }
      if(response.status>=500){
        reportFailure(operation,StateError('Service unavailable'),StackTrace.current);
      }
      return response;
    } catch (failure,stack) {
      reportFailure(operation,failure,stack);
      rethrow;
    }
  }
}
