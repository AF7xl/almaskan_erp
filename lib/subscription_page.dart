import 'package:flutter/material.dart';
import 'proposed_pricing.dart';
import 'erp_theme.dart';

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
    final free=state=='trial'||state=='complimentary';
    final price=free?'No subscription charge':complete?'AED 449 / month':'${ProposedPricing.standardLabel} / month';
    final guidance=switch (state) {
      'active' => 'Your workspace is available.',
      'complimentary' => 'Your company has complimentary access. Contact support if you need help.',
      'trial' => 'Explore your workspace during the trial. No automatic charge is initiated here.',
      'grace' => 'Contact support to renew before the grace period ends.',
      'billing_review' => 'Contact support to resolve your billing review. Your business records are retained.',
      _ => 'Contact support to activate or renew your subscription. Existing business records are not deleted when access expires.',
    };
    final statusIcon=state=='active'||free?Icons.check_circle_outline:
      state=='billing_review'||state=='grace'?Icons.info_outline:Icons.lock_outline;
    return Scaffold(
      backgroundColor:ErpStyle.canvas,
      appBar:AppBar(title:const Text('Subscription')),
      body:Center(child:SingleChildScrollView(
        padding:const EdgeInsets.all(20),
        child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            ErpPageBanner(title:title,description:guidance,icon:statusIcon),
            const SizedBox(height:16),
            Card(child:Padding(padding:const EdgeInsets.all(22),
              child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
                Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Container(width:44,height:44,decoration:BoxDecoration(color:ErpStyle.mint,borderRadius:BorderRadius.circular(12)),
                    child:const Icon(Icons.workspace_premium_outlined,color:ErpStyle.brand,size:24)),
                  const SizedBox(width:13),
                  Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(free?'Your access':complete?'Complete plan':'Standard plan price',style:Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height:5),
                    Text(price,style:const TextStyle(fontSize:26,fontWeight:FontWeight.w800,color:ErpStyle.ink)),
                  ])),
                ]),
                const SizedBox(height:12),
                Text(complete?'Complete plan. Live e-invoicing requires separate provider activation.':
                  free?'Your current free access does not require payment.':'Per company. ASP services are separate.'),
                if(label!=null)...[
                  const SizedBox(height:16),
                  Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:ErpStyle.cool,borderRadius:BorderRadius.circular(12)),
                    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      const Icon(Icons.event_available_outlined,color:ErpStyle.brand,size:21),const SizedBox(width:10),
                      Expanded(child:Text('Access through $label (UAE time)',style:const TextStyle(fontWeight:FontWeight.w700))),
                    ])),
                ],
                const SizedBox(height:20),FilledButton.icon(onPressed:onRefresh,icon:const Icon(Icons.refresh),label:const Text('Check subscription')),
                if(onSignOut!=null)TextButton(onPressed:onSignOut,child:const Text('Sign out')),
              ]),
            )),
            const SizedBox(height:12),
            const Card(child:Padding(padding:EdgeInsets.all(16),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Icon(Icons.lock_outline,color:ErpStyle.brand,size:22),SizedBox(width:12),
              Expanded(child:Text('Payment information: this page displays verified ERP subscription status and does not collect card details or initiate payments.')),
            ]))),
          ]),
        ),
      )),
    );
  }
}
