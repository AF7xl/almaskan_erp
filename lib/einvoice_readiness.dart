/// Local, read-only preflight. These are ERP data checks, not PINT-AE
/// validation, tax classification or permission to transmit a document.
class EInvoiceReadiness {
  EInvoiceReadiness(this.invoice);
  final Map<String,dynamic> invoice;
  static String field(Map row,String key)=>row[key]?.toString().trim()??'';
  static Map snapshot(Object? value)=>value is Map?value:{};
  static bool validTrn(Object? value)=>RegExp(r'^\d{15}$').hasMatch(value?.toString().trim()??'');
  static int? fils(Object? value)=>value is num&&value.isFinite&&value==value.truncateToDouble()&&value>=0?value.toInt():null;
  String get number=>field(invoice,'invoice_number');
  Map get seller=>snapshot(invoice['company_snapshot']);
  Map get buyer=>snapshot(invoice['customer_snapshot']);
  String get buyerName=>field(buyer,'name');
  bool get taxInvoice=>invoice['kind']=='tax_invoice';
  bool get requiresBillingReview=>const ['installment','items','tax_percent'].contains(invoice['billing_mode']);
  List<String> get gaps {
    final result=<String>[];
    if(invoice['status']!='issued')result.add('Document is not issued.');
    if(number.isEmpty)result.add('Invoice number is missing.');
    if(DateTime.tryParse(field(invoice,'issued_at'))==null)result.add('Issue date is missing or invalid.');
    if(field(seller,'legal_name').isEmpty)result.add('Saved seller legal name is missing.');
    if(field(seller,'address').isEmpty)result.add('Saved seller address is missing.');
    if(taxInvoice&&!validTrn(seller['trn']))result.add('Saved seller tax registration number needs review.');
    if(field(buyer,'name').isEmpty)result.add('Saved buyer name is missing.');
    if(field(buyer,'address').isEmpty)result.add('Saved buyer address is missing.');
    if(field(buyer,'trn').isNotEmpty&&!validTrn(buyer['trn']))result.add('Saved buyer TRN format needs review.');
    if(taxInvoice&&DateTime.tryParse(field(invoice,'supply_date'))==null)result.add('Tax invoice supply date is missing.');
    final net=fils(invoice['net_fils']),vat=fils(invoice['vat_fils']),total=fils(invoice['total_fils']);
    if(net==null||vat==null||total==null||net+vat!=total||total<=0)result.add('Saved invoice totals do not reconcile.');
    final lines=invoice['lines'];
    if(lines is! List||lines.isEmpty){result.add('Saved invoice lines are missing.');}
    else {
      var lineNet=0,lineVat=0;
      var invalid=false;
      for(final line in lines){
        if(line is! Map){invalid=true;continue;}
        final charge=fils(line['charge_fils']),tax=fils(line['line_vat_fils']);
        if(charge==null||tax==null||field(line,'description').isEmpty){invalid=true;continue;}
        lineNet+=charge;lineVat+=tax;
      }
      if(invalid||lineNet!=net||lineVat!=vat)result.add('Saved line amounts or VAT need reconciliation.');
    }
    return result;
  }
  List<String> get reviews=>[
    'Confirm whether this document represents an in-scope supply, rather than a payment claim or duplicate billing.',
    'Verify seller and buyer electronic addresses, address components, tax identifiers and applicable tax category.',
    if(field(buyer,'trn').isEmpty)'Confirm buyer tax registration status; do not invent a TRN.',
    if(requiresBillingReview)'Review advance/progress billing, prior invoices and actual billed quantities before mapping.',
    'Check any credit notes and prior submissions before preparing a payload.',
  ];
}
