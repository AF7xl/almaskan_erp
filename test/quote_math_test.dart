import 'package:flutter_test/flutter_test.dart';
import 'package:almaskan_erp/quote_math.dart';

void main(){
  test('fractional quantities and discount rounding match database',(){
    final a=quoteLineFils('2.125','100.01','SQM')!;
    final b=quoteLineFils('3','10.00','RM')!;
    expect(a,21252);
    final t=calculateQuote([a,b],'percent','10')!;
    expect(t.subtotal,24252);
    expect(t.discount,2425);
    expect(t.net,21827);
    expect(t.vat,1091);
    expect(t.total,22918);
  });
  test('invalid units and excessive discounts are blocked',(){
    expect(quoteLineFils('1.5','10','NOS'),isNull);
    expect(calculateQuote([100],'amount','1.01'),isNull);
    expect(calculateQuote([100],'percent','100.01'),isNull);
  });
  test('amount words preserve fils',(){
    expect(amountWords(1890599),'Eighteen thousand nine hundred five dirhams and ninety nine fils only');
  });
}
