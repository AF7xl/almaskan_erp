import 'package:flutter/material.dart';

class MarketingPolicies {
  static const legalName=String.fromEnvironment('INFIT_MARKETING_LEGAL_NAME');
  static const support=String.fromEnvironment('INFIT_MARKETING_SUPPORT_EMAIL');
  static const approved=bool.fromEnvironment('INFIT_MARKETING_POLICY_APPROVED');
  static bool get ready=>approved && legalName.trim().isNotEmpty &&
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(support) &&
    !support.toLowerCase().endsWith('.example');

  static String get contact=>ready?'Contact: $legalName — $support':
    'Public support contact will be added before registration opens. Draft for review.';
  static String get privacy=>'''$contact

The account and workspace process sign-in information, company details, business records and documents supplied by authorized users. These support account access, ERP functions, requested integrations, security and troubleshooting.

Hosting, email, monitoring, payment and e-invoicing providers may process information necessary for their enabled services. The e-invoicing sandbox is for synthetic data only. Live exchange requires a separately approved provider connection.

Access is restricted by company membership and authorized administration. Do not include personal or confidential records in a support request unnecessarily. Contact support for access, correction, deletion and retention questions. Retention and provider disclosures must be finalized before public launch.''';
  static String get terms=>'''$contact

Create an account, verify your email and submit your company for approval. Approved launch participants receive free access through 10 January 2027 (UAE time). New approvals from 11 January receive 14 days of trial access. The trial does not collect payment details or automatically charge.

After expiry, access is restricted unless separately extended or subscribed. Customers remain responsible for checking their business records and invoices. Live e-invoicing requires an approved provider, onboarding and confirmed commercial terms. Sandbox activity is not real tax reporting.

Paid plan terms, invoicing, cancellation, refunds, liability, legal entity and governing-law details require final commercial approval before publication.''';
  static void show(BuildContext context,String title,String body){
    showDialog<void>(context:context,builder:(context)=>AlertDialog(
      title:Text(title),content:SingleChildScrollView(child:SelectableText(body)),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))]));
  }
}
