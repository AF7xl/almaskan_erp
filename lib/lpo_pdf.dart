import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'commercial_document_format.dart';
import 'document_design.dart';
import 'document_archive.dart';
import 'quote_math.dart';

/// Same integer-fils rounding as quotation VAT. The issued-order editor
/// supports standard-rated 5% purchases; received orders retain their source VAT.
int? supplierLpoVat(int? netFils){
  if(netFils==null||netFils<0||netFils>1000000000000)return null;
  return calculateQuote([netFils],'none','0')?.vat;
}

/// Use the existing commercial layout without pretending an LPO is a quote
/// or tax invoice. Do not recalculate the saved amounts on export.
class SupplierLpoDocument extends CommercialDocument{
  SupplierLpoDocument(Map<String,dynamic> order,{DocumentDesign design=DocumentDesign.classic}):super(_documentRow(order),invoice:false,design:design);
  static Map<String,dynamic> _documentRow(Map<String,dynamic> order){
    if(order['direction']!='issued'||order['status']!='recorded'){
      throw StateError('Only a recorded supplier order can be exported.');
    }
    final items=List<Map<String,dynamic>>.from(order['items'] as List);
    final net=order['net_fils'] as int,vat=order['vat_fils'] as int;
    if(net<=0||vat<0||items.isEmpty||items.fold<int>(0,(sum,item)=>sum+(item['amount_fils'] as int))!=net){
      throw StateError('Order amount mismatch.');
    }
    return {
      ...order,
      'company_snapshot':order['issuer_snapshot'],
      'customer_snapshot':{'name':order['counterparty']},
      'project_snapshot':{'name':order['project_name']??''},
      'subject':order['description'],
      'subtotal_fils':net,
      'total_fils':net+vat,
      'lines':[for(var i=0;i<items.length;i++) {
        ...items[i],'line_no':i+1,'gross_fils':items[i]['amount_fils'],
      }],
      'notes':'',
    };
  }
  @override
  String get title=>'Local Purchase Order';
  @override
  String get number=>docField(row,'reference');
  @override
  String get date=>commercialDate(row['order_date']);
  @override
  List<(String,String)> get meta=>[
    ('LPO Date',date),('Revision',docField(row,'revision')),
    ('Project',docField(project,'name')),
  ];
  @override
  List<(String,String)> get totals=>[
    ('SUBTOTAL',docMoney(row['net_fils'])),
    (supplierLpoVat(row['net_fils'] as int)==row['vat_fils']?'VAT (5%)':'VAT',docMoney(row['vat_fils'])),
    ('TOTAL AMOUNT (AED)',docMoney(row['total_fils'])),
  ];
}

/// Match the existing logo placement, but leave the authorized-signature
/// area blank for actual approval rather than automatically signing an order.
Future<DocumentAssets> supplierLpoLogo(Map company) async{
  final paths=company['document_assets'] as Map? ?? {};
  final path=paths['logo'];
  if(path is! String||path.isEmpty)return const DocumentAssets();
  final bytes=await Supabase.instance.client.storage.from('erp-company-assets').download(path);
  return DocumentAssets(logo:pw.MemoryImage(bytes));
}

Future<Uint8List> buildSupplierLpoPdf(Map<String,dynamic> order,{DocumentAssets assets=const DocumentAssets(),DocumentDesign design=DocumentDesign.classic}) async{
  final doc=SupplierLpoDocument(order,design:design);
  final normal=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Regular.ttf'));
  final bold=pw.Font.ttf(await rootBundle.load('assets/fonts/Lato-Bold.ttf'));
  final pdf=pw.Document(theme:pw.ThemeData.withFont(base:normal,bold:bold));
  final logoOnly=DocumentAssets(logo:assets.logo,letterhead:assets.letterhead);
  pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.fromLTRB(24,34,24,25),maxPages:100,
    header:(c)=>c.pageNumber==1?commercialHeader(doc,logoOnly):pw.SizedBox(),
    footer:(c)=>pw.Column(children:[pw.Divider(color:PdfColors.grey600),pw.Text('Page ${c.pageNumber} of ${c.pagesCount}',style:const pw.TextStyle(fontSize:8))]),
    build:(_)=>commercialBody(doc,logoOnly),
  ));
  return pdf.save();
}
