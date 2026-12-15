import 'quote_math.dart';

/// Internal estimate only. Actual financial documents still use the existing
/// server-calculated quotation and invoice engines.
class EstimateLine {
  const EstimateLine({
    required this.description,
    required this.quantity,
    required this.unit,
    required this.material,
    required this.labour,
    required this.transport,
    required this.subcontract,
    this.other = '0',
  });

  final String description, quantity, unit;
  // Estimated AED cost per work unit, not the overall line amount.
  final String material, labour, transport, subcontract, other;

  List<String> get costInputs => [material, labour, transport, subcontract, other];
}

class EstimatedLine {
  const EstimatedLine({
    required this.source,
    required this.costs,
    required this.sellingRateFils,
    required this.sellingFils,
  });

  final EstimateLine source;
  final List<int> costs;
  final int sellingRateFils, sellingFils;
  int get costFils => costs.fold(0, (a, b) => a + b);
  int get profitFils => sellingFils - costFils;

  /// No internal costing is included in the quotation payload.
  Map<String, String> toQuoteLine() => {
    'description': source.description.trim(),
    'quantity': source.quantity.trim(),
    'unit': source.unit.trim(),
    'rate': '${sellingRateFils ~/ 100}.${(sellingRateFils % 100).toString().padLeft(2, '0')}',
  };
}

class EstimateTotals {
  const EstimateTotals(this.lines, this.categoryFils);
  final List<EstimatedLine> lines;
  final List<int> categoryFils;
  int get costFils => categoryFils.fold(0, (a, b) => a + b);
  int get sellingFils => lines.fold(0, (a, b) => a + b.sellingFils);
  int get profitFils => sellingFils - costFils;
  // Rounded basis points (hundredths of one percent); null if no sales.
  int? get marginBasisPoints => sellingFils == 0
      ? null
      : (profitFils < 0 ? -1 : 1) *
          roundRatio(BigInt.from(profitFils.abs()) * BigInt.from(10000), BigInt.from(sellingFils));
}

/// The markup is a percentage of cost, not a target margin. Use the same
/// quantity/rate precision and line rounding as the existing quote engine.
/// An estimate is not posted to accounts. All money is in integer AED fils.
EstimateTotals? calculateEstimate(List<EstimateLine> inputs, String markup) {
  final basisPoints = decimalScaled(markup, 2);
  if (inputs.isEmpty || inputs.length > 200 || basisPoints == null ||
      basisPoints < 0 || basisPoints > 100000) {
    return null;
  }
  final totals = List<int>.filled(5, 0);
  final results = <EstimatedLine>[];
  var totalSelling = 0;
  var totalCost = 0;
  const amountLimit = 1000000000000;
  for (final line in inputs) {
    final quantity = decimalScaled(line.quantity, 3);
    final unit = line.unit.trim();
    if (line.description.trim().isEmpty || line.description.trim().length > 1500 ||
        !RegExp(r'^[A-Z0-9][A-Z0-9 ./_-]{0,19}
        quoteLineFils(line.quantity, '0', unit) == null || quantity == null) {
      return null;
    }
    final rates = <int>[];
    for (final input in line.costInputs) {
      final rate = decimalScaled(input, 2);
      if (rate == null || rate < 0 || rate > 1000000000) {
        return null;
      }
      rates.add(rate);
    }
    final costRate = rates.fold(0, (a, b) => a + b);
    if (costRate > 1000000000) {
      return null;
    }
    final sellingRate = roundRatio(
      BigInt.from(costRate) * BigInt.from(10000 + basisPoints),
      BigInt.from(10000),
    );
    if (sellingRate > 1000000000) {
      return null;
    }
    // Round each cost category by line, so category totals reconcile exactly.
    final costs = rates.map((rate) => roundRatio(
      BigInt.from(quantity) * BigInt.from(rate), BigInt.from(1000),
    )).toList(growable: false);
    final selling = roundRatio(
      BigInt.from(quantity) * BigInt.from(sellingRate), BigInt.from(1000),
    );
    totalSelling += selling;
    totalCost += costs.fold(0, (a, b) => a + b);
    if (totalSelling > amountLimit || totalCost > amountLimit) {
      return null;
    }
    for (var i = 0; i < totals.length; i++) {
      totals[i] += costs[i];
    }
    results.add(EstimatedLine(
      source: line,
      costs: List.unmodifiable(costs),
      sellingRateFils: sellingRate,
      sellingFils: selling,
    ));
  }
  return EstimateTotals(List.unmodifiable(results), List.unmodifiable(totals));
}
).hasMatch(unit) ||
        quoteLineFils(line.quantity, '0', unit) == null || quantity == null) {
      return null;
    }
    final rates = <int>[];
    for (final input in line.costInputs) {
      final rate = decimalScaled(input, 2);
      if (rate == null || rate < 0 || rate > 1000000000) {
        return null;
      }
      rates.add(rate);
    }
    final costRate = rates.fold(0, (a, b) => a + b);
    if (costRate > 1000000000) {
      return null;
    }
    final sellingRate = roundRatio(
      BigInt.from(costRate) * BigInt.from(10000 + basisPoints),
      BigInt.from(10000),
    );
    if (sellingRate > 1000000000) {
      return null;
    }
    // Round each cost category by line, so category totals reconcile exactly.
    final costs = rates.map((rate) => roundRatio(
      BigInt.from(quantity) * BigInt.from(rate), BigInt.from(1000),
    )).toList(growable: false);
    final selling = roundRatio(
      BigInt.from(quantity) * BigInt.from(sellingRate), BigInt.from(1000),
    );
    totalSelling += selling;
    totalCost += costs.fold(0, (a, b) => a + b);
    if (totalSelling > amountLimit || totalCost > amountLimit) {
      return null;
    }
    for (var i = 0; i < totals.length; i++) {
      totals[i] += costs[i];
    }
    results.add(EstimatedLine(
      source: line,
      costs: List.unmodifiable(costs),
      sellingRateFils: sellingRate,
      sellingFils: selling,
    ));
  }
  return EstimateTotals(List.unmodifiable(results), List.unmodifiable(totals));
}
