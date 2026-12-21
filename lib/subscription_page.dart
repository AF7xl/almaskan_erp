import 'package:flutter/material.dart';
import 'proposed_pricing.dart';

/// Presentation only. Access decisions come from server-side entitlement.
class SubscriptionPage extends StatelessWidget {
  const SubscriptionPage({super.key, required this.status, required this.onRefresh,
    this.onSignOut});
  final Map<String, dynamic> status;
  final Future<void> Function() onRefresh;
  final Future<void> Function()? onSignOut;

  @override
  Widget build(BuildContext context) {
    final state = status['state'];
    final complete = state=='active' && status['plan_code']=='complete' && status['amount_fils']==44900;
    final title = switch (state) {
      'trial' => 'Trial active',
      'complimentary' => 'Free access active',
      'active' => 'Subscription active',
      'grace' => 'Payment grace period',
      'expired' => 'Subscription expired',
      'scheduled' => 'Subscription scheduled',
      'unsubscribed' => 'Subscription required',
      'billing_review' => 'Subscription under review',
      _ => 'Subscription unavailable',
    };
    final date = DateTime.tryParse(status['access_ends_before']?.toString() ?? '');
    final lastDay = date?.subtract(const Duration(days: 1));
    final label = lastDay == null ? null :
      '${lastDay.day.toString().padLeft(2, '0')}/${lastDay.month.toString().padLeft(2, '0')}/${lastDay.year}';
    return Scaffold(
      appBar: AppBar(title: const Text('Subscription')),
      body: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480),
          child: Card(child: Padding(padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.workspace_premium_outlined, size: 42),
                const SizedBox(height: 16),
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 12),
                Text(state=='complimentary'?'No subscription charge':complete?'AED 449 / month':'${ProposedPricing.standardLabel} / month', style: const TextStyle(fontSize: 24,
                  fontWeight: FontWeight.bold)),
                Text(complete?'Complete plan. Live e-invoicing requires separate provider activation.':'Per company. ASP services are separate.'),
                if (label != null) ...[
                  const SizedBox(height: 16),
                  Text('Access through $label (UAE time)'),
                ],
                const SizedBox(height: 16),
                Text(switch (state) {
                  'active' => 'Your workspace is available.',
                  'complimentary' => 'Your company has complimentary access. Contact support if you need help.',
                  'trial' => 'Explore your workspace during the trial.',
                  'grace' => 'Contact support to renew before the grace period ends.',
                  'billing_review' => 'Contact support to resolve your billing review. Your business records are retained.',
                  _ => 'Contact support to activate or renew your subscription. Existing business records are not deleted when access expires.',
                }),
                const SizedBox(height: 20),
                FilledButton(onPressed: onRefresh, child: const Text('Check subscription')),
                if (onSignOut != null)
                  TextButton(onPressed: onSignOut, child: const Text('Sign out')),
              ]),
          )),
        ),
      )),
    );
  }
}

