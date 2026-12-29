import 'quote_math.dart';

/// Blank optional cost means no cost; nonblank malformed inputs still fail.
String optionalEstimateCost(String value)=>value.trim().isEmpty?'0':value.trim();
const estimateCostKeys=['material','labour','transport','subcontract','other'];
String normalizedEstimateUnit(String unit)=>unit.trim().toUpperCase();
Map<String,String> normalizedEstimateLine(Map<String,String> line)=>line.map((key,value)=>MapEntry(key,estimateCostKeys.contains(key)?optionalEstimateCost(value):key=='unit'?normalizedEstimateUnit(value):value.trim()));

/// The same limits are enforced by calculateEstimate and the save RPC.
String? estimateMarkupIssue(String markup){
  final value=decimalScaled(markup,2);
  return value==null||value<0||value>100000?'Enter a markup from 0 to 1000%, with up to two decimal places.':null;
}
String? estimateLineIssue(EstimateLine line){
  if(line.description.trim().isEmpty||line.description.trim().length>1500)return 'Enter a work description (up to 1500 characters).';
  final unit=normalizedEstimateUnit(line.unit);
  if(!RegExp(r'^[A-Z0-9][A-Z0-9 ./_-]{0,19}$').hasMatch(unit))return 'Enter a valid unit such as RM, SQM or NOS.';
  if(quoteLineFils(line.quantity,'0',unit)==null)return 'Enter a positive quantity up to 1,000,000 (up to three decimal places; whole numbers for NOS and L/S).';
  const labels=['Material','Labour','Transportation','Subcontractor','Other'];
  for(var i=0;i<line.costInputs.length;i++){
    final rate=decimalScaled(optionalEstimateCost(line.costInputs[i]),2);
    if(rate==null||rate<0||rate>1000000000)return '${labels[i]}: enter a nonnegative amount with up to two decimal places, or leave blank.';
  }
  return null;
}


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
    'unit': normalizedEstimateUnit(source.unit),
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
    final unit = normalizedEstimateUnit(line.unit);
    if (line.description.trim().isEmpty || line.description.trim().length > 1500 ||
        !RegExp(r'^[A-Z0-9][A-Z0-9 ./_-]{0,19}$').hasMatch(unit) ||
        quoteLineFils(line.quantity, '0', unit) == null || quantity == null) {
      return null;
    }
    final rates = <int>[];
    for (final input in line.costInputs) {
      final rate = decimalScaled(optionalEstimateCost(input), 2);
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
