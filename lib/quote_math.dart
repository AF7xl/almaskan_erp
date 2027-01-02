// Shared capacity for quotation, variation and standard invoice editors.
const int commercialLineLimit = 700;

int? decimalScaled(String text,int scale){
  final s=text.trim();
  if(!RegExp(r'^\d{1,10}(?:\.\d{1,3})?$').hasMatch(s))return null;
  final parts=s.split('.');
  final fraction=parts.length==2?parts[1]:'';
  if(fraction.length>scale)return null;
  var factor=1;
  for(var i=0;i<scale;i++){factor*=10;}
  return int.parse(parts.first)*factor+(scale==0?0:int.parse(fraction.padRight(scale,'0')));
}
int roundRatio(BigInt n,BigInt d)=>((n+d~/BigInt.two)~/d).toInt();
int? quoteLineFils(String quantity,String rate,String unit){
  final q=decimalScaled(quantity,3),r=decimalScaled(rate,2);
  if(q==null||r==null||q<=0||q>1000000000||r<0||r>1000000000||((unit=='NOS'||unit=='L/S')&&q%1000!=0))return null;
  return roundRatio(BigInt.from(q)*BigInt.from(r),BigInt.from(1000));
}
class QuoteTotals{
  const QuoteTotals(this.subtotal,this.discount,this.net,this.vat);
  final int subtotal,discount,net,vat;
  int get total=>net+vat;
}
QuoteTotals? calculateQuote(List<int> amounts,String kind,String value){
  if(amounts.length>commercialLineLimit)return null;
  final sum=amounts.fold<int>(0,(a,b)=>a+b);
  if(sum>1000000000000)return null;
  final v=kind=='none'?0:decimalScaled(value,2);
  if(v==null||v<0||(kind=='percent'&&v>10000))return null;
  final discount=kind=='percent'?roundRatio(BigInt.from(sum)*BigInt.from(v),BigInt.from(10000)):v;
  if(discount>sum)return null;
  final net=sum-discount;
  return QuoteTotals(sum,discount,net,roundRatio(BigInt.from(net)*BigInt.from(5),BigInt.from(100)));
}
String quoteMoney(int fils){
  final abs=fils.abs(),whole=(abs~/100).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>',');
  return '${fils<0?'-':''}$whole.${(abs%100).toString().padLeft(2,'0')}';
}
String amountWords(int fils){
  const small=['zero','one','two','three','four','five','six','seven','eight','nine','ten','eleven','twelve','thirteen','fourteen','fifteen','sixteen','seventeen','eighteen','nineteen'];
  const tens=['','','twenty','thirty','forty','fifty','sixty','seventy','eighty','ninety'];
  String words(int n){
    if(n<20)return small[n];
    if(n<100)return tens[n~/10]+(n%10==0?'':' ${small[n%10]}');
    if(n<1000)return '${small[n~/100]} hundred${n%100==0?'':' ${words(n%100)}'}';
    for(final pair in [(1000000000,'billion'),(1000000,'million'),(1000,'thousand')]){
      if(n>=pair.$1)return '${words(n~/pair.$1)} ${pair.$2}${n%pair.$1==0?'':' ${words(n%pair.$1)}'}';
    }
    throw StateError('Invalid amount');
  }
  final whole=fils~/100,part=fils%100;
  final s='${words(whole)} dirham${whole==1?'':'s'}${part==0?'':' and ${words(part)} fil${part==1?'':'s'}'} only';
  return s[0].toUpperCase()+s.substring(1);
}
