import 'package:flutter/material.dart';

import 'proposed_pricing.dart';

int _round(int numerator, int denominator) =>
    (numerator + denominator ~/ 2) ~/ denominator;

class PriceScenario {
  PriceScenario({required this.standard, required this.live,
    required this.fixedFils, required this.supportFils,
    required this.aspFils, required this.otherFils,
    required this.vatIncluded, required this.cardPayments}) {
    if (standard < 0 || live < 0 || standard + live > 100000 ||
        [fixedFils, supportFils, aspFils, otherFils]
            .any((v) => v < 0 || v > 100000000)) {
      throw ArgumentError('Scenario outside supported bounds');
    }
  }
  final int standard, live, fixedFils, supportFils, aspFils, otherFils;
  final bool vatIncluded, cardPayments;
  int net(int price) => vatIncluded ? _round(price * 100, 105) : price;
  int fee(int price) => cardPayments ? _round(price * 36, 1000) + 100 : 0;
  int get payments => standard * ProposedPricing.standardFils +
      live * ProposedPricing.completeFils;
  int get netRevenue => standard * net(ProposedPricing.standardFils) +
      live * net(ProposedPricing.completeFils);
  int get fees => standard * fee(ProposedPricing.standardFils) +
      live * fee(ProposedPricing.completeFils);
  int get providerCost => live * aspFils;
  int get expenses => fixedFils + otherFils + (standard + live) * supportFils +
      fees + providerCost;
  int get surplus => netRevenue - expenses;
  int get upgradeBreakEvenAsp =>
      net(ProposedPricing.completeFils) - net(ProposedPricing.standardFils) -
      fee(ProposedPricing.completeFils) + fee(ProposedPricing.standardFils);
  int get upgradeContribution => upgradeBreakEvenAsp - aspFils;
}

/// Strict, bounded decimal input, using integer fils, not binary floats.
int? parsePlanningAed(String value) {
  if (!RegExp(r'^\d{1,7}(\.\d{1,2})?$').hasMatch(value.trim())) return null;
  final parts = value.trim().split('.');
  final fils = int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
  return fils <= 100000000 ? fils : null;
}

String planningMoney(int fils) {
  final magnitude = fils.abs();
  return '${fils < 0 ? '-' : ''}AED ${magnitude ~/ 100}.${(magnitude % 100).toString().padLeft(2, '0')}';
}

class PricingPlanner extends StatefulWidget {
  const PricingPlanner({super.key});
  @override
  State<PricingPlanner> createState() => _PricingPlannerState();
}

class _PricingPlannerState extends State<PricingPlanner> {
  final values = <String, String>{
    'standard': '5', 'live': '5', 'fixed': '450', 'support': '50',
    'asp': '118.75', 'other': '0',
  };
  bool vat = true, cards = true;
  int? count(String key) {
    final v = values[key]!.trim();
    return RegExp(r'^\d{1,6}$').hasMatch(v) ? int.tryParse(v) : null;
  }
  PriceScenario? get scenario {
    final standard = count('standard'), live = count('live');
    final fixed = parsePlanningAed(values['fixed']!);
    final support = parsePlanningAed(values['support']!);
    final asp = parsePlanningAed(values['asp']!);
    final other = parsePlanningAed(values['other']!);
    if (standard == null || live == null || fixed == null || support == null ||
        asp == null || other == null || standard + live > 100000) {
      return null;
    }
    return PriceScenario(standard: standard, live: live, fixedFils: fixed,
      supportFils: support, aspFils: asp, otherFils: other, vatIncluded: vat,
      cardPayments: cards);
  }
  Widget field(String key, String label, {bool companyCount = false}) =>
      Padding(padding: const EdgeInsets.only(bottom: 8), child: TextFormField(
        key: ValueKey('pricing-$key'), initialValue: values[key],
        keyboardType: TextInputType.numberWithOptions(decimal: !companyCount),
        decoration: InputDecoration(labelText: label),
        onChanged: (v) => setState(() { values[key] = v; }),
      ));
  @override
  Widget build(BuildContext context) {
    final result = scenario;
    return AlertDialog(
      title: const Text('Subscription pricing planner'),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Standard: ${ProposedPricing.standardLabel}/month. Complete candidate: ${ProposedPricing.completeLabel}/month.'),
          const Text('Illustrative only. Complete is not available for purchase. These inputs neither change the subscription ledger nor create a charge.'),
          const SizedBox(height: 16),
          field('standard', 'Standard customers', companyCount: true),
          field('live', 'Complete customers', companyCount: true),
          field('fixed', 'Shared monthly operating costs (AED)'),
          field('support', 'Support cost per company (AED)'),
          field('asp', 'Total ASP cost per live company (AED)'),
          field('other', 'Other monthly operating costs (AED)'),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Prices include 5% VAT (registered scenario)'),
            value: vat, onChanged: (v) => setState(() { vat = v; })),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Domestic card and subscription fees estimate'),
            value: cards, onChanged: (v) => setState(() { cards = v; })),
          const Text('Fee estimate: 3.6% + AED 1 per monthly payment; bank fees, fee taxes and FX are not estimated. Enter additional costs separately.'),
          const Divider(),
          if (result == null) const Text('Enter valid nonnegative amounts and a total of up to 100,000 customers.')
          else ...[
            Text('Customer payments: ${planningMoney(result.payments)}'),
            Text('Estimated VAT portion: ${planningMoney(result.payments - result.netRevenue)}'),
            Text('Estimated payment fees: ${planningMoney(result.fees)}'),
            Text('Estimated provider costs: ${planningMoney(result.providerCost)}'),
            Text('Estimated operating costs: ${planningMoney(result.expenses)}'),
            const SizedBox(height: 8),
            Text('Projected operating surplus: ${planningMoney(result.surplus)}',
              style: Theme.of(context).textTheme.titleLarge),
            Text('ASP break-even upgrade budget: ${planningMoney(result.upgradeBreakEvenAsp)} per company'),
            Text('Upgrade contribution: ${planningMoney(result.upgradeContribution)}',
              style: TextStyle(color: result.upgradeContribution < 0 ? Colors.red.shade800 : null)),
            if (result.upgradeContribution < 0)
              const Text('The upgrade reduces contribution. Negotiate ASP costs or revise the offer before activation.'),
            const Text('This is not recorded income, statutory profit, a provider price quote or a billing approval.'),
          ],
        ],
      ))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}
