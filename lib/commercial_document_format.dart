import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'document_archive.dart';
import 'quote_math.dart';
import 'document_section_headers.dart';
import 'document_design.dart';
import 'document_design_store.dart';

const documentRed=Color(0xFFC52527);
final documentPdfRed=PdfColor.fromHex('#C52527');
String docField(Map row,String key)=>row[key]?.toString()??'';
String docMoney(Object? value)=>quoteMoney((value as num?)?.toInt()??0);

/// Customer-facing quotation reference only. Never use it as a database key.
/// Invoice and tax invoice numbers must retain their unique issued identifiers.
String quotationReference(Object? value)=>(value?.toString()??'').replaceFirst(RegExp(r'-R[1-9][0-9]*$'),'');
String visibleQuotationNumber(Map row){
  final number=docField(row,'quote_number');
  if(number.isEmpty)return '';
  final base=docField(row,'base_number');
  if(base.isNotEmpty)return base;
  if(row['revision']==0)return number;
  return quotationReference(number);
}

/// Display-only short address for Sharjah-based issuers. Never overwrite
/// company records, addresses of recipients, or statutory tax-document data.
String commercialIssuerAddress(Map company,{bool statutory=false}){
  final saved=docField(company,'address').trim();
  if(statutory||saved.isEmpty)return saved;
  final sharjah=RegExp(r'\bSharjah\b',caseSensitive:false);
  final otherEmirate=RegExp(r'\b(?:Dubai|Abu Dhabi|Ajman|Ras Al Khaimah|Fujairah|Umm Al Quwain)\b',caseSensitive:false);
  return sharjah.hasMatch(saved)&&!otherEmirate.hasMatch(saved)
    ?'Sharjah\nUnited Arab Emirates':saved;
}
List<String> commercialIssuerDetails(Map company,{bool statutory=false})=>[
  if(commercialIssuerAddress(company,statutory:statutory).isNotEmpty)
    commercialIssuerAddress(company,statutory:statutory),
  for(final k in ['trn','phone','email'])if(docField(company,k).isNotEmpty)
    k=='trn'?'TRN: ${docField(company,k)}':docField(company,k),
];
String docDate(Object? value){
  final parsed=DateTime.tryParse(value?.toString()??'');
  if(parsed==null)return '';
  final d=value.toString().length==10?parsed:parsed.toUtc().add(const Duration(hours:4));
  return '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';
}
String commercialDate(Object? value){
  final parts=docDate(value).split('/');
  if(parts.length!=3)return '';
  const months=['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
  return '${parts[0]} ${months[int.parse(parts[1])-1]} ${parts[2]}';
}
const bankFields={'bank_account_name':'Account Name','bank_name':'Bank','bank_account_number':'Account No.','iban':'IBAN','bank_branch':'Branch'};

/// Document data shared by the on-screen preview and PDF export. No financial
/// calculations are performed here; amounts come from the approved calculation.
class CommercialDocument{
  CommercialDocument(this.row,{required this.invoice,this.design=DocumentDesign.classic});
  final DocumentDesign design;
  final Map row;
  final bool invoice;
  Map get company=>row['company_snapshot'] as Map? ?? {};
  Map get customer=>row['customer_snapshot'] as Map? ?? {};
  Map get project=>row['project_snapshot'] as Map? ?? {};
  List get lines=>row['lines'] as List? ?? [];
  String get title=>invoice?(row['kind']=='tax_invoice'?'Tax Invoice':'Invoice'):(row['kind']=='variation'?'Variation Quote':'Quote');
  String get number=>invoice?docField(row,'invoice_number'):visibleQuotationNumber(row);
  String get date=>commercialDate(row['issued_at']??row['created_at']);
  bool get taxInvoice=>invoice&&row['kind']=='tax_invoice';
  bool get simpleTax=>taxInvoice&&row['billing_mode']=='tax_percent';
  String get percentageTaxDescription{
    final raw=docField(row,'installment_percent').trim();
    final percent=raw.contains('.')?raw.replaceFirst(RegExp(r'0+$'),'').replaceFirst(RegExp(r'\.$'),''):raw;
    var description=docField(row,'subject').trim().replaceFirst(RegExp(r'^\d+(?:\.\d+)?\s*%\s*'),'');
    if(description.toLowerCase()=='work progress invoice'){
      description='Work in Progress Amount';
    }
    if(description.isEmpty)description='Invoice Amount';
    return '$percent% $description\nSubtotal Taxable amount: AED ${docMoney(row['taxable_base_fils'])}';
  }
  List<String> get headers=>taxInvoice?['#','Description','Rate','Amount']:['#','Description','Qty','Unit','Rate','Amount'];
  List<List<String>> get entries=>[
    if(simpleTax)[
      '1',percentageTaxDescription,
      docMoney(row['net_fils']),docMoney(row['net_fils']),
    ]else for(final l in lines)
      if(!invoice||(l['charge_fils'] as num? ?? 0)>0||l['work_percent']!=null)
        if(taxInvoice)[
          docField(l,'line_no'),
          [docField(l,'description'),'${docField(l,'quantity')} ${docField(l,'unit')} × AED ${docMoney(((l['rate'] as num? ?? 0)*100).round())}',if(l['work_percent']!=null)'Work completed: ${l['work_percent']}%'].join('\n'),
          docMoney(l['charge_fils']),docMoney(l['charge_fils']),
        ]else[
          docField(l,'line_no'),
          [docField(l,'description'),if(invoice&&l['work_percent']!=null)'Work completed: ${l['work_percent']}%${l['billing_mode']=='display'?' (information only)':''}',if(invoice&&((l['discount_fils'] as num? ?? 0)>0))'Discount AED ${docMoney(l['discount_fils'])}',if(invoice&&((l['previous_billed_fils'] as num? ?? 0)>0))'Previously billed AED ${docMoney(l['previous_billed_fils'])}'].join('\n'),
          docField(l,'quantity'),docField(l,'unit'),docMoney(((l['rate'] as num? ?? 0)*100).round()),docMoney(invoice?l['charge_fils']:l['gross_fils']),
        ],
  ];
  List<List<String>> get displayEntries{
    final headings=DocumentSectionHeaders(row['section_headers']).headings;
    final result=<List<String>>[];
    var h=0;
    List<String> headingRow(DocumentSectionHeading heading)=>['',heading.text,...List.filled(headers.length-2,'')];
    for(final entry in entries){
      final index=(int.tryParse(entry.first)??1)-1;
      while(h<headings.length&&headings[h].before<=index){result.add(headingRow(headings[h++]));}
      result.add(entry);
    }
    while(h<headings.length){result.add(headingRow(headings[h++]));}
    return result;
  }
  List<(String,String)> get meta=>[
    (invoice?'Invoice Date':'Quote Date',date),
    if(invoice)...[
      ('P.O. / QTN No.',[docField(project,'lpo_number'),quotationReference(row['quote_number'])].where((s)=>s.isNotEmpty).join(' / ')),
      if(taxInvoice&&commercialDate(row['supply_date']).isNotEmpty&&commercialDate(row['supply_date'])!=date)
        ('Supply date',commercialDate(row['supply_date'])),
    ]else ('Kind Attn.',docField(row,'attention')),
    ('Project',docField(project,'name')),
  ];
  List<(String,String)> get totals=>[
    if(!invoice)...[
      ('SUBTOTAL',docMoney(row['subtotal_fils'])),
      if((row['discount_fils'] as num? ?? 0)>0)('Discount',docMoney(row['discount_fils'])),
    ],
    if(invoice||(row['discount_fils'] as num? ?? 0)>0)('Total Taxable Amount',docMoney(row['net_fils'])),
    ('VAT (5%)',docMoney(row['vat_fils'])),
    ('TOTAL AMOUNT (AED)',docMoney(row['total_fils'])),
  ];
  List<(String,String)> get bankDetails=>[
    for(final e in bankFields.entries)
      (e.value,docField(company,e.key).trim().isEmpty?'Not configured':docField(company,e.key)),
  ];
  String get words=>amountWords((row['total_fils'] as num? ?? 0).toInt());
  String get subject=>docField(row,'subject');
  double get metadataWidth=>191;
  double get logoWidth=>taxInvoice?110:commercialLogoWidth;
  double get logoHeight=>taxInvoice?84:commercialLogoHeight;
  double spacing(double standard,double compact)=>taxInvoice?compact:standard;
  String get numberLabel=>number.isEmpty?'Number assigned on save':'# $number';
  List<String> get companyDetails=>commercialIssuerDetails(company,statutory:taxInvoice);
  List<String> get customerDetails=>[for(final k in ['address','trn'])if(docField(customer,k).isNotEmpty)k=='trn'?'TRN: ${docField(customer,k)}':docField(customer,k)];
  String get billingNote=>invoice&&row['billing_mode']=='installment'?'Installment: ${row['installment_percent']}% of approved quotation value.':'';
}

// A4 page content width: 595.28 - 2 × 24 = 547.28 points.
const commercialContentWidth=547.0;
const commercialLogoWidth=135.0;
const commercialLogoHeight=103.0;
Map<int,pw.TableColumnWidth> pdfColumnWidths(bool tax)=>tax?{
  0:const pw.FixedColumnWidth(24),1:const pw.FlexColumnWidth(),2:const pw.FixedColumnWidth(93),3:const pw.FixedColumnWidth(102),
}:{
  0:const pw.FixedColumnWidth(24),1:const pw.FlexColumnWidth(),2:const pw.FixedColumnWidth(48),3:const pw.FixedColumnWidth(43),4:const pw.FixedColumnWidth(84),5:const pw.FixedColumnWidth(94),
};
Map<int,TableColumnWidth> previewColumnWidths(bool tax)=>tax?{
  0:const FixedColumnWidth(24),1:const FlexColumnWidth(),2:const FixedColumnWidth(93),3:const FixedColumnWidth(102),
}:{
  0:const FixedColumnWidth(24),1:const FlexColumnWidth(),2:const FixedColumnWidth(48),3:const FixedColumnWidth(43),4:const FixedColumnWidth(84),5:const FixedColumnWidth(94),
};
pw.TextStyle get _pdfBody=>const pw.TextStyle(fontSize:10.5,lineSpacing:2);
pw.TextStyle get _pdfBold=>pw.TextStyle(fontSize:10.5,fontWeight:pw.FontWeight.bold,lineSpacing:2);
pw.Widget _pdfLogo(CommercialDocument doc,DocumentAssets assets)=>assets.logo!=null
  ?pw.Image(assets.logo!,width:doc.logoWidth,height:doc.logoHeight,fit:pw.BoxFit.contain)
  :pw.SizedBox(height:38);

pw.Widget _pdfTitle(CommercialDocument doc,{required bool left,bool center=false})=>pw.Column(
  crossAxisAlignment:center?pw.CrossAxisAlignment.center:left?pw.CrossAxisAlignment.start:pw.CrossAxisAlignment.end,
  children:[
    pw.Text(doc.title,style:pw.TextStyle(fontSize:25,fontWeight:pw.FontWeight.bold,color:doc.design.accentTitle?doc.design.pdfAccent:null),
      textAlign:center?pw.TextAlign.center:left?pw.TextAlign.left:pw.TextAlign.right),
    pw.SizedBox(height:4),pw.Text(doc.numberLabel,style:const pw.TextStyle(fontSize:12),
      textAlign:center?pw.TextAlign.center:left?pw.TextAlign.left:pw.TextAlign.right),
  ],
);

pw.Widget _pdfBrandHeader(CommercialDocument doc,DocumentAssets assets){
  if(doc.design.logoAlignment==DocumentLogoAlignment.center){
    return pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.center,children:[
      _pdfLogo(doc,assets),pw.SizedBox(height:8),_pdfTitle(doc,left:false,center:true),
    ]);
  }
  final right=doc.design.logoAlignment==DocumentLogoAlignment.right;
  final logo=pw.Expanded(child:pw.Align(alignment:right?pw.Alignment.topRight:pw.Alignment.topLeft,child:_pdfLogo(doc,assets)));
  final title=pw.Expanded(child:_pdfTitle(doc,left:right));
  return pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:right?[title,logo]:[logo,title]);
}

pw.Widget commercialHeader(CommercialDocument doc,DocumentAssets assets)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
  if(assets.letterhead!=null)...[pw.Center(child:pw.Image(assets.letterhead!,width:commercialContentWidth,height:60,fit:pw.BoxFit.contain)),pw.SizedBox(height:8)],
  if(assets.letterhead==null)_pdfBrandHeader(doc,assets)
  else _pdfTitle(doc,left:false,center:doc.design.logoAlignment==DocumentLogoAlignment.center),
  pw.SizedBox(height:doc.spacing(16,6)),
  pw.Text(docField(doc.company,'legal_name'),style:pw.TextStyle(fontSize:11.5,fontWeight:pw.FontWeight.bold)),
  pw.SizedBox(height:3),
  for(final line in doc.companyDetails)pw.Padding(padding:pw.EdgeInsets.only(top:doc.spacing(2,0)),child:pw.Text(line,style:_pdfBody)),
]);
pw.Widget _pdfMetadata(CommercialDocument doc)=>pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
  pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    pw.Text('To',style:_pdfBody),pw.SizedBox(height:4),
    pw.Text(docField(doc.customer,'name'),style:_pdfBold),
    for(final l in doc.customerDetails)pw.Padding(padding:pw.EdgeInsets.only(top:doc.spacing(2,0)),child:pw.Text(l,style:_pdfBody)),
  ])),
  pw.SizedBox(width:20),
  pw.SizedBox(width:doc.metadataWidth,child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    for(final m in doc.meta)pw.Padding(
      padding:pw.EdgeInsets.only(bottom:doc.spacing(5,2)),
      child:pw.Text('${m.$1}: ${m.$2}',style:_pdfBody,textAlign:pw.TextAlign.left),
    ),
  ])),
]);
pw.Widget _pdfTotals(CommercialDocument doc)=>pw.Container(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
  pw.SizedBox(height:doc.spacing(8,4)),
  for(var i=0;i<doc.totals.length;i++)pw.Align(alignment:pw.Alignment.centerRight,child:pw.Container(width:280,color:i==doc.totals.length-1?PdfColors.grey200:PdfColors.white,padding:pw.EdgeInsets.symmetric(horizontal:7,vertical:doc.spacing(5,3)),child:pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    pw.Expanded(child:pw.Text(doc.totals[i].$1,style:i==doc.totals.length-1?_pdfBold:_pdfBody)),
    pw.SizedBox(width:7),pw.SizedBox(width:100,child:pw.Text(doc.totals[i].$2,textAlign:pw.TextAlign.right,style:i==doc.totals.length-1?_pdfBold:_pdfBody)),
  ]))),
  pw.SizedBox(height:doc.spacing(8,4)),
  pw.RichText(textAlign:pw.TextAlign.left,text:pw.TextSpan(style:_pdfBody,children:[
    const pw.TextSpan(text:'Total In Words:'),
    pw.TextSpan(text:' ${doc.words}',style:pw.TextStyle(fontWeight:pw.FontWeight.bold,decoration:pw.TextDecoration.underline)),
  ])),
]));
List<pw.Widget> commercialBody(CommercialDocument doc,DocumentAssets assets)=>[
  pw.SizedBox(height:doc.spacing(24,10)),
  _pdfMetadata(doc),
  pw.SizedBox(height:doc.spacing(20,8)),
  pw.Text('Subject :',style:_pdfBold),pw.SizedBox(height:doc.spacing(5,3)),pw.Text(doc.subject,style:_pdfBody),
  if(docField(doc.row,'introduction').isNotEmpty)pw.Text(docField(doc.row,'introduction'),style:_pdfBody),
  if(doc.billingNote.isNotEmpty)pw.Text(doc.billingNote,style:_pdfBody),
  pw.Table(
    border:doc.design.bordered?pw.TableBorder.all(color:PdfColors.grey600,width:.5):const pw.TableBorder(horizontalInside:pw.BorderSide(color:PdfColors.grey300,width:.4),bottom:pw.BorderSide(color:PdfColors.grey800,width:.6)),
    columnWidths:pdfColumnWidths(doc.taxInvoice),
    children:[
      pw.TableRow(repeat:false,decoration:pw.BoxDecoration(color:doc.design.filled?doc.design.pdfAccent:PdfColors.white),verticalAlignment:pw.TableCellVerticalAlignment.middle,children:[
        for(var i=0;i<doc.headers.length;i++)pw.Padding(
          padding:pw.EdgeInsets.symmetric(horizontal:6,vertical:doc.spacing(9,5)),
          child:pw.Text(doc.headers[i],textAlign:i==1?pw.TextAlign.left:pw.TextAlign.center,
            style:pw.TextStyle(color:doc.design.filled?PdfColors.white:doc.design.pdfAccent,fontWeight:pw.FontWeight.bold,fontSize:10)),
        ),
      ]),
      for(final r in doc.displayEntries)pw.TableRow(decoration:r.first.isEmpty?const pw.BoxDecoration(color:PdfColors.grey200):null,verticalAlignment:pw.TableCellVerticalAlignment.middle,children:[
        for(var i=0;i<r.length;i++)pw.Padding(
          padding:pw.EdgeInsets.symmetric(horizontal:6,vertical:doc.spacing(9,5)),
          child:doc.simpleTax&&i==1
            ?pw.RichText(textAlign:pw.TextAlign.left,text:pw.TextSpan(style:const pw.TextStyle(fontSize:10,lineSpacing:2),children:[
              pw.TextSpan(text:r[i].split('\n').first,style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
              pw.TextSpan(text:['',...r[i].split('\n').skip(1)].join('\n')),
            ]))
            :pw.Text(r[i],textAlign:i==1?pw.TextAlign.left:i==0||(!doc.taxInvoice&&i<4)?pw.TextAlign.center:pw.TextAlign.right,
              style:r.first.isEmpty?pw.TextStyle(fontSize:10,lineSpacing:2,fontWeight:pw.FontWeight.bold):const pw.TextStyle(fontSize:10,lineSpacing:2)),
        ),
      ]),
    ],
  ),
  _pdfTotals(doc),
  pw.SizedBox(height:doc.spacing(24,10)),
  if(docField(doc.row,'notes').isNotEmpty)...[pw.Text('Notes',style:_pdfBold),pw.SizedBox(height:doc.spacing(5,3)),pw.Text(docField(doc.row,'notes'),style:_pdfBody),pw.SizedBox(height:doc.spacing(16,6))],
  if(docField(doc.row,'terms').isNotEmpty)...[pw.Text('Terms & Conditions',style:_pdfBold),pw.SizedBox(height:doc.spacing(5,3)),pw.Text(docField(doc.row,'terms'),style:_pdfBody),pw.SizedBox(height:doc.spacing(16,6))],
  if(doc.invoice)...[
    pw.Text('Bank Details:',style:_pdfBold),pw.SizedBox(height:doc.spacing(6,3)),
    pw.Align(alignment:pw.Alignment.centerLeft,child:pw.SizedBox(width:340,child:pw.Table(
      columnWidths:{0:const pw.FixedColumnWidth(108),1:const pw.FlexColumnWidth()},
      border:pw.TableBorder.all(color:PdfColors.grey600,width:.5),children:[
        for(final e in doc.bankDetails)pw.TableRow(children:[
          pw.Padding(padding:pw.EdgeInsets.symmetric(horizontal:5,vertical:doc.spacing(5,2.5)),child:pw.Text(e.$1,style:_pdfBody)),
          pw.Padding(padding:pw.EdgeInsets.symmetric(horizontal:5,vertical:doc.spacing(5,2.5)),child:pw.Text(e.$2,style:_pdfBody)),
        ]),
      ],
    ))),
    pw.SizedBox(height:doc.spacing(16,6)),
  ],
  pw.Container(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    pw.SizedBox(height:doc.spacing(12,4)),assets.signatureBlock(compact:doc.taxInvoice),pw.SizedBox(height:doc.spacing(8,4)),
    pw.Container(width:155,decoration:const pw.BoxDecoration(border:pw.Border(top:pw.BorderSide(color:PdfColors.grey600,width:.5))),padding:const pw.EdgeInsets.only(top:5),child:pw.Text('Authorized Signature',style:_pdfBold)),
  ])),
];

Future<Map<String,dynamic>> currentDocumentContext(int companyId,String projectId) async{
  final client=Supabase.instance.client;
  final company=await client.from('erp_company').select().eq('id',companyId).single();
  final project=await client.from('erp_projects').select().eq('company_id',companyId).eq('id',projectId).single();
  final customer=await client.from('erp_customers').select().eq('company_id',companyId).eq('id',project['customer_id'] as String).single();
  final assets=await client.rpc('erp_current_document_assets',params:{'p_company':companyId});
  return {'company_snapshot':{...company,'document_assets':assets},'project_snapshot':project,'customer_snapshot':customer};
}
/// Fill only blank company contact fields for rendered copies. Tax invoices
/// retain the original tax identity and address; only phone/email may be filled.
/// Never change the persisted snapshot, assets or financial amounts.
List<String> _supplementableFields(Map row)=>row['kind']=='tax_invoice'?['phone','email']:['address','trn','phone','email'];
Map<String,dynamic> supplementQuotationProfile(Map row,Map current){
  final result=Map<String,dynamic>.from(row);
  final company=Map<String,dynamic>.from(row['company_snapshot'] as Map? ?? {});
  if(company['legal_name']!=current['legal_name'])return result;
  var supplemented=false;
  for(final key in _supplementableFields(row)){
    if(docField(company,key).trim().isEmpty&&docField(current,key).trim().isNotEmpty){
      company[key]=current[key];
      supplemented=true;
    }
  }
  if(supplemented){
    result['company_snapshot']=company;
    result['preview_profile_supplemented']=true;
  }
  return result;
}
Future<Map<String,dynamic>> quotationWithCurrentContactDetails(Map row) async{
  final company=row['company_snapshot'] as Map? ?? {};
  final id=row['company_id']??company['id'];
  if(id==null||!_supplementableFields(row).any((k)=>docField(company,k).trim().isEmpty)){
    return Map<String,dynamic>.from(row);
  }
  final current=await Supabase.instance.client.from('erp_company').select('legal_name,address,trn,phone,email').eq('id',id).single();
  return supplementQuotationProfile(row,current);
}
/// Current company branding for quotation presentation copies only.
/// The stable company ID (not the editable legal name or TRN) identifies the
/// issuer. Never mutate stored quotation content, original assets or tax invoices.
Map<String,dynamic> quotationPresentationProfile(Map row,Map current,Map currentAssets){
  final result=Map<String,dynamic>.from(row);
  final id=row['company_id'];
  final kind=row['kind']?.toString()??'quotation';
  if(id is! int||current['id']!=id||!{'quotation','variation'}.contains(kind)){
    throw StateError('Quotation company mismatch');
  }
  final company=Map<String,dynamic>.from(row['company_snapshot'] as Map? ?? {});
  if(company['id']!=null&&company['id']!=id)throw StateError('Quotation company mismatch');
  var changed=false;
  for(final key in ['legal_name','address','trn','phone','email']){
    if(docField(current,key).trim().isNotEmpty&&docField(company,key)!=docField(current,key)){
      company[key]=current[key];
      changed=true;
    }
  }
  final logo=currentAssets['logo'];
  if(logo is String&&logo.trim().isNotEmpty){
    if(!logo.startsWith('$id/')||logo.split('/').any((s)=>s=='..'||s=='.')){
      throw StateError('Invalid company logo reference');
    }
    final paths=Map<String,dynamic>.from(company['document_assets'] as Map? ?? {});
    if(paths['logo']!=logo){
      paths['logo']=logo;
      company['document_assets']=paths;
      changed=true;
    }
  }
  if(changed){
    result['company_snapshot']=company;
    result['preview_branding_updated']=true;
  }
  return result;
}

Future<Map<String,dynamic>> loadQuotationPresentationProfile(Map row) async{
  final id=row['company_id'];
  if(id is! int)throw StateError('Quotation company missing');
  final client=Supabase.instance.client;
  final current=await client.from('erp_company').select('id,legal_name,address,trn,phone,email').eq('id',id).single();
  final assets=await client.rpc('erp_current_document_assets',params:{'p_company':id});
  if(assets!=null&&assets is! Map)throw StateError('Company branding unavailable');
  return quotationPresentationProfile(row,current,assets as Map? ?? {});
}

Future<Map<String,Uint8List>> previewAssets(Map company) async{
  final paths=company['document_assets'] as Map? ?? {};
  final result=<String,Uint8List>{};
  for(final slot in ['logo','stamp','signature']){
    final path=paths[slot];
    if(path is String&&path.isNotEmpty){
      result[slot]=await Supabase.instance.client.storage.from('erp-company-assets').download(path);
    }
  }
  return result;
}

class CommercialPreviewSheet extends StatelessWidget{
  const CommercialPreviewSheet({super.key,required this.doc,this.assets=const {}});
  final CommercialDocument doc;
  final Map<String,Uint8List> assets;
  static const bold=TextStyle(fontWeight:FontWeight.bold);
  Widget logo()=>assets['logo']==null?const SizedBox(height:38):Image.memory(assets['logo']!,width:doc.logoWidth,height:doc.logoHeight,fit:BoxFit.contain);
  Widget title({required bool left,bool center=false})=>Column(
    crossAxisAlignment:center?CrossAxisAlignment.center:left?CrossAxisAlignment.start:CrossAxisAlignment.end,
    children:[
      Text(doc.title,textAlign:center?TextAlign.center:left?TextAlign.left:TextAlign.right,style:TextStyle(fontSize:25,fontWeight:FontWeight.bold,color:doc.design.accentTitle?doc.design.accent:null)),
      const SizedBox(height:4),Text(doc.numberLabel,textAlign:center?TextAlign.center:left?TextAlign.left:TextAlign.right,style:const TextStyle(fontSize:12)),
    ],
  );
  Widget brandHeader(){
    if(doc.design.logoAlignment==DocumentLogoAlignment.center)return Column(children:[logo(),const SizedBox(height:8),title(left:false,center:true)]);
    final right=doc.design.logoAlignment==DocumentLogoAlignment.right;
    final logoWidget=Expanded(child:Align(alignment:right?Alignment.topRight:Alignment.topLeft,child:logo()));
    final titleWidget=Expanded(child:title(left:right));
    return Row(crossAxisAlignment:CrossAxisAlignment.start,children:right?[titleWidget,logoWidget]:[logoWidget,titleWidget]);
  }
  @override
  Widget build(BuildContext context)=>Container(
    width:commercialContentWidth+48,color:Colors.white,padding:EdgeInsets.fromLTRB(24,doc.spacing(34,24),24,doc.spacing(24,18)),
    child:DefaultTextStyle(style:TextStyle(color:Colors.black,fontSize:10.5,height:doc.spacing(1.35,1.2)),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        if(assets['letterhead']!=null)...[Center(child:Image.memory(assets['letterhead']!,width:commercialContentWidth,height:60,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Text('Invalid header image'))),const SizedBox(height:8)],
        if(assets['letterhead']==null)brandHeader()
        else title(left:false,center:doc.design.logoAlignment==DocumentLogoAlignment.center),
        SizedBox(height:doc.spacing(16,6)),Text(docField(doc.company,'legal_name'),style:const TextStyle(fontSize:11.5,fontWeight:FontWeight.bold)),
        const SizedBox(height:3),for(final l in doc.companyDetails)Padding(padding:EdgeInsets.only(top:doc.spacing(2,0)),child:Text(l)),
        SizedBox(height:doc.spacing(24,10)),
        Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('To'),const SizedBox(height:4),Text(docField(doc.customer,'name'),style:bold),
            for(final l in doc.customerDetails)Padding(padding:EdgeInsets.only(top:doc.spacing(2,0)),child:Text(l)),
          ])),
          const SizedBox(width:20),
          SizedBox(width:doc.metadataWidth,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            for(final m in doc.meta)Padding(
              padding:EdgeInsets.only(bottom:doc.spacing(5,2)),
              child:Text('${m.$1}: ${m.$2}',textAlign:TextAlign.left,softWrap:true),
            ),
          ])),
        ]),
        SizedBox(height:doc.spacing(20,8)),const Text('Subject :',style:bold),SizedBox(height:doc.spacing(5,3)),Text(doc.subject),
        if(docField(doc.row,'introduction').isNotEmpty)Text(docField(doc.row,'introduction')),
        if(doc.billingNote.isNotEmpty)Text(doc.billingNote),
        Table(
          columnWidths:previewColumnWidths(doc.taxInvoice),defaultVerticalAlignment:TableCellVerticalAlignment.middle,
          border:doc.design.bordered?TableBorder.all(color:const Color(0xFF757575),width:.5):const TableBorder(horizontalInside:BorderSide(color:Color(0xFFE0E0E0),width:.4),bottom:BorderSide(color:Color(0xFF555555),width:.6)),
          children:[
            TableRow(decoration:BoxDecoration(color:doc.design.filled?doc.design.accent:Colors.white),children:[
              for(var i=0;i<doc.headers.length;i++)Padding(padding:EdgeInsets.symmetric(horizontal:6,vertical:doc.spacing(9,5)),child:Text(doc.headers[i],textAlign:i==1?TextAlign.left:TextAlign.center,style:TextStyle(color:doc.design.filled?Colors.white:doc.design.accent,fontWeight:FontWeight.bold,fontSize:10))),
            ]),
            for(final r in doc.displayEntries)TableRow(decoration:r.first.isEmpty?const BoxDecoration(color:Color(0xFFF0F0F0)):null,children:[
              for(var i=0;i<r.length;i++)Padding(
                padding:EdgeInsets.symmetric(horizontal:6,vertical:doc.spacing(9,5)),
                child:doc.simpleTax&&i==1
                  ?Text.rich(TextSpan(style:const TextStyle(fontSize:10),children:[
                    TextSpan(text:r[i].split('\n').first,style:const TextStyle(fontWeight:FontWeight.bold)),
                    TextSpan(text:['',...r[i].split('\n').skip(1)].join('\n'),style:const TextStyle(fontWeight:FontWeight.normal)),
                  ]),textAlign:TextAlign.left)
                  :Text(r[i],textAlign:i==1?TextAlign.left:i==0||(!doc.taxInvoice&&i<4)?TextAlign.center:TextAlign.right,style:TextStyle(fontSize:10,fontWeight:r.first.isEmpty?FontWeight.bold:FontWeight.normal)),
              ),
            ]),
          ],
        ),
        SizedBox(height:doc.spacing(8,4)),
        for(var i=0;i<doc.totals.length;i++)Align(alignment:Alignment.centerRight,child:Container(width:280,color:i==doc.totals.length-1?const Color(0xFFF0F0F0):Colors.white,padding:EdgeInsets.symmetric(horizontal:7,vertical:doc.spacing(5,3)),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Expanded(child:Text(doc.totals[i].$1,style:i==doc.totals.length-1?bold:null)),
          const SizedBox(width:7),SizedBox(width:100,child:Text(doc.totals[i].$2,textAlign:TextAlign.right,style:i==doc.totals.length-1?bold:null)),
        ]))),
        SizedBox(height:doc.spacing(8,4)),
        Text.rich(TextSpan(children:[
          const TextSpan(text:'Total In Words:',style:TextStyle(fontWeight:FontWeight.normal)),
          TextSpan(text:' ${doc.words}',style:const TextStyle(fontWeight:FontWeight.bold,decoration:TextDecoration.underline)),
        ]),textAlign:TextAlign.left),
        SizedBox(height:doc.spacing(24,10)),
        for(final e in const {'notes':'Notes','terms':'Terms & Conditions'}.entries)if(docField(doc.row,e.key).isNotEmpty)...[
          Text(e.value,style:bold),SizedBox(height:doc.spacing(5,3)),Text(docField(doc.row,e.key)),SizedBox(height:doc.spacing(16,6)),
        ],
        if(doc.invoice)...[
          const Text('Bank Details:',style:bold),SizedBox(height:doc.spacing(6,3)),
          Align(alignment:Alignment.centerLeft,child:SizedBox(width:340,child:Table(
            columnWidths:const {0:FixedColumnWidth(108),1:FlexColumnWidth()},
            border:TableBorder.all(color:Colors.grey,width:.5),children:[
              for(final e in doc.bankDetails)TableRow(children:[
                Padding(padding:EdgeInsets.symmetric(horizontal:5,vertical:doc.spacing(5,2.5)),child:Text(e.$1)),
                Padding(padding:EdgeInsets.symmetric(horizontal:5,vertical:doc.spacing(5,2.5)),child:Text(e.$2)),
              ]),
            ],
          ))),
          SizedBox(height:doc.spacing(16,6)),
        ],
        SizedBox(height:doc.spacing(12,4)),
        Row(children:[
          if(assets['signature']!=null)Image.memory(assets['signature']!,width:doc.spacing(100,80),height:doc.spacing(45,36),fit:BoxFit.contain),
          if(assets['stamp']!=null)Image.memory(assets['stamp']!,width:doc.spacing(75,60),height:doc.spacing(75,60),fit:BoxFit.contain),
          if(assets['signature']==null&&assets['stamp']==null)SizedBox(height:doc.spacing(42,30)),
        ]),
        SizedBox(height:doc.spacing(8,4)),
        Align(alignment:Alignment.centerLeft,child:Container(width:155,decoration:const BoxDecoration(border:Border(top:BorderSide(color:Colors.grey,width:.5))),padding:const EdgeInsets.only(top:5),child:const Text('Authorized Signature',style:bold))),
      ],
    )),
  );
}
Future<void> showCommercialPreview(BuildContext context,CommercialDocument doc,{bool saved=false}) async{
  Map<String,Uint8List> assets={};
  String? assetError;
  var displayDoc=doc;
  String? profileNotice;
  bool updatedQuotationLayout=false;
  final savedQuotation=saved&&!doc.invoice&&{'quotation','variation'}.contains(doc.row['kind']?.toString()??'quotation');
  if(saved){
    try{
      final row=savedQuotation?await loadQuotationPresentationProfile(doc.row):await quotationWithCurrentContactDetails(doc.row);
      displayDoc=CommercialDocument(row,invoice:doc.invoice,design:doc.design);
      if(row['preview_branding_updated']==true){
        profileNotice='Showing current company branding. Original saved quotation is unchanged.';
      }else if(row['preview_profile_supplemented']==true){
        profileNotice='Missing contact details supplied from the current company profile. Original saved document is unchanged.';
      }
    }catch(_){
      if(savedQuotation){
        if(!context.mounted)return;
        await showDialog<void>(context:context,builder:(context)=>AlertDialog(
          title:const Text('Quotation preview unavailable'),
          content:const Text('Company branding could not be loaded. Please retry.'),
          actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
        ));
        return;
      }
      profileNotice='Could not load current company contact details. Showing the original saved details.';
    }
  }
  try{assets=await previewAssets(displayDoc.company);}catch(_){assetError='Some document images could not be loaded.';}
  final companyId=doc.row['company_id']??displayDoc.company['id'];
  if(saved||companyId is int){
    try{
      if(companyId is! int)throw StateError('Company missing from preview');
      final kind=doc.row['kind']?.toString()??(doc.invoice?'invoice':'quotation');
      final DocumentDesign? selected;
      if(savedQuotation){
        final layouts=await loadQuotationLayouts(doc.row);
        selected=layouts.currentLayout;
        updatedQuotationLayout=layouts.changed;
      }else{
        selected=saved?await issuedDocumentDesign(doc.row,kind):await draftDocumentDesign(companyId,kind);
      }
      if(selected!=null){
        displayDoc=CommercialDocument(displayDoc.row,invoice:doc.invoice,design:selected);
        final path=selected.letterheadPath;
        if(path!=null)assets['letterhead']=await readLetterhead(path,companyId);
      }
    }catch(_){
      if(!context.mounted)return;
      await showDialog<void>(context:context,builder:(context)=>AlertDialog(
        title:const Text('Document preview unavailable'),
        content:const Text('The saved design or letterhead could not be loaded. Retry rather than previewing an incorrect layout.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
      ));
      return;
    }
  }
  if(!context.mounted)return;
  await showDialog<void>(context:context,builder:(context)=>AlertDialog(
    title:Text('${doc.title} preview'),
    content:SizedBox(width:commercialContentWidth+64,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(!saved)const Text('Preview · number assigned when saved',style:TextStyle(color:Colors.grey,fontSize:12)),
      if(assetError!=null)Text(assetError,style:const TextStyle(color:Colors.red)),
      if(profileNotice!=null)Text(profileNotice,style:const TextStyle(color:Colors.grey,fontSize:12)),
      if(updatedQuotationLayout)const Text('Showing your current quotation design. The original saved quotation is unchanged.',style:TextStyle(color:Colors.grey,fontSize:12)),
      const SizedBox(height:12),
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:CommercialPreviewSheet(doc:displayDoc,assets:assets)),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(saved?'Close':'Back to editing'))],
  ));
}
