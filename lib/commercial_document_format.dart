import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'document_archive.dart';
import 'quote_math.dart';

const documentRed=Color(0xFFC52527);
final documentPdfRed=PdfColor.fromHex('#C52527');
String docField(Map row,String key)=>row[key]?.toString()??'';
String docMoney(Object? value)=>quoteMoney((value as num?)?.toInt()??0);
String docDate(Object? value){
  final parsed=DateTime.tryParse(value?.toString()??'');
  if(parsed==null)return '';
  final d=value.toString().length==10?parsed:parsed.toUtc().add(const Duration(hours:4));
  return '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year}';
}
const bankFields={'bank_account_name':'Account Name','bank_name':'Bank','bank_account_number':'Account No.','iban':'IBAN','bank_branch':'Branch'};

/// Document data shared by the on-screen preview and PDF export. No financial
/// calculations are performed here; amounts come from the approved calculation.
class CommercialDocument{
  CommercialDocument(this.row,{required this.invoice});
  final Map row;
  final bool invoice;
  Map get company=>row['company_snapshot'] as Map? ?? {};
  Map get customer=>row['customer_snapshot'] as Map? ?? {};
  Map get project=>row['project_snapshot'] as Map? ?? {};
  List get lines=>row['lines'] as List? ?? [];
  String get title=>invoice?(row['kind']=='tax_invoice'?'Tax Invoice':'Invoice'):(row['kind']=='variation'?'Variation Quote':'Quote');
  String get number=>docField(row,invoice?'invoice_number':'quote_number');
  String get date=>docDate(row['issued_at']??row['created_at']);
  List<String> get headers=>invoice?['#','Description','Rate','Amount','VAT (5%)']:['#','Description','Qty','Unit','Rate','Amount'];
  List<List<String>> get entries=>[
    for(final l in lines)
      if(!invoice||(l['charge_fils'] as num? ?? 0)>0||l['work_percent']!=null)
        if(invoice)[
          docField(l,'line_no'),
          [
            docField(l,'description'),
            '${docField(l,'quantity')} ${docField(l,'unit')} × AED ${docMoney(((l['rate'] as num? ?? 0)*100).round())}',
            if(l['work_percent']!=null)'Work completed: ${l['work_percent']}%${l['billing_mode']=='display'?' (information only)':''}',
          ].join('\n'),
          docMoney(l['charge_fils']),docMoney(l['charge_fils']),docMoney(l['line_vat_fils']),
        ]else[
          docField(l,'line_no'),docField(l,'description'),docField(l,'quantity'),docField(l,'unit'),
          docMoney(((l['rate'] as num? ?? 0)*100).round()),docMoney(l['gross_fils']),
        ],
  ];
  List<(String,String)> get meta=>[
    (invoice?'Invoice Date':'Quote Date',date),
    if(invoice)...[
      ('P.O. / QTN No.',[docField(project,'lpo_number'),docField(row,'quote_number')].where((s)=>s.isNotEmpty).join(' / ')),
      ('Supply date',docDate(row['supply_date'])),
    ]else ('Kind att',docField(row,'attention')),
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
  String get words=>amountWords((row['total_fils'] as num? ?? 0).toInt());
  String get subject=>docField(row,'subject');
  List<String> get companyDetails=>[for(final k in ['address','trn','phone','email'])if(docField(company,k).isNotEmpty)k=='trn'?'TRN: ${docField(company,k)}':docField(company,k)];
  List<String> get customerDetails=>[for(final k in ['address','trn'])if(docField(customer,k).isNotEmpty)k=='trn'?'TRN: ${docField(customer,k)}':docField(customer,k)];
  String get billingNote=>invoice&&row['billing_mode']=='installment'?'Installment: ${row['installment_percent']}% of approved quotation value.':'';
}

pw.Widget commercialHeader(CommercialDocument doc,DocumentAssets assets)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
  pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
    if(assets.logo!=null)pw.Image(assets.logo!,width:145,height:115,fit:pw.BoxFit.contain)else pw.SizedBox(height:36),
    pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.end,children:[pw.Text(doc.title,style:pw.TextStyle(fontSize:23,fontWeight:pw.FontWeight.bold)),pw.Text(doc.number.isEmpty?'Preview':'# ${doc.number}',style:const pw.TextStyle(fontSize:12))]),
  ]),
  pw.SizedBox(height:14),
  pw.Text(docField(doc.company,'legal_name'),style:pw.TextStyle(fontSize:12,fontWeight:pw.FontWeight.bold)),
  for(final line in doc.companyDetails)pw.Padding(padding:const pw.EdgeInsets.only(top:3),child:pw.Text(line)),
]);
List<pw.Widget> commercialBody(CommercialDocument doc,DocumentAssets assets)=>[
  pw.SizedBox(height:20),
  pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      pw.Text('To'),pw.SizedBox(height:4),pw.Text(docField(doc.customer,'name'),style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),
      for(final l in doc.customerDetails)pw.Text(l),
    ])),
    pw.SizedBox(width:12),
    pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      for(final l in doc.meta)pw.Padding(padding:const pw.EdgeInsets.only(bottom:4),child:pw.Text('${l.$1} : ${l.$2}')),
    ])),
  ]),
  pw.SizedBox(height:16),pw.Text('Subject :'),pw.Text(doc.subject),
  if(docField(doc.row,'introduction').isNotEmpty)pw.Text(docField(doc.row,'introduction')),
  if(doc.billingNote.isNotEmpty)pw.Text(doc.billingNote),
  pw.SizedBox(height:12),
  pw.TableHelper.fromTextArray(
    headers:doc.headers,data:doc.entries,
    headerStyle:pw.TextStyle(color:PdfColors.white,fontWeight:pw.FontWeight.bold,fontSize:9),
    headerDecoration:pw.BoxDecoration(color:documentPdfRed),cellStyle:const pw.TextStyle(fontSize:9),
    border:const pw.TableBorder(horizontalInside:pw.BorderSide(color:PdfColors.grey400,width:.4),bottom:pw.BorderSide(color:PdfColors.grey400,width:.5)),
    columnWidths:doc.invoice?{0:const pw.FixedColumnWidth(20),1:const pw.FlexColumnWidth(5),2:const pw.FlexColumnWidth(1.4),3:const pw.FlexColumnWidth(1.4),4:const pw.FlexColumnWidth(1.3)}:{0:const pw.FixedColumnWidth(22),1:const pw.FlexColumnWidth(4.5),2:const pw.FlexColumnWidth(1),3:const pw.FlexColumnWidth(.8),4:const pw.FlexColumnWidth(1.3),5:const pw.FlexColumnWidth(1.5)},
    cellAlignments:{0:pw.Alignment.center,2:pw.Alignment.centerRight,3:pw.Alignment.centerRight,4:pw.Alignment.centerRight,5:pw.Alignment.centerRight},cellPadding:const pw.EdgeInsets.all(6),
  ),
  pw.SizedBox(height:8),
  for(var i=0;i<doc.totals.length;i++)pw.Align(alignment:pw.Alignment.centerRight,child:pw.Container(width:255,color:i==doc.totals.length-1?PdfColors.grey200:PdfColors.white,padding:const pw.EdgeInsets.all(5),child:pw.Row(children:[
    pw.Expanded(child:pw.Text(doc.totals[i].$1,style:pw.TextStyle(fontWeight:i==doc.totals.length-1?pw.FontWeight.bold:pw.FontWeight.normal))),
    pw.Text(doc.totals[i].$2,style:pw.TextStyle(fontWeight:i==doc.totals.length-1?pw.FontWeight.bold:pw.FontWeight.normal)),
  ]))),
  pw.SizedBox(height:6),pw.Align(alignment:pw.Alignment.centerRight,child:pw.SizedBox(width:285,child:pw.Text('Total In Words: ${doc.words}',textAlign:pw.TextAlign.right))),
  if(docField(doc.row,'notes').isNotEmpty)...[pw.SizedBox(height:18),pw.Text('Notes'),pw.SizedBox(height:5),pw.Text(docField(doc.row,'notes'))],
  if(!doc.invoice&&docField(doc.row,'terms').isNotEmpty)...[pw.SizedBox(height:16),pw.Text('Terms & Conditions'),pw.SizedBox(height:5),pw.Text(docField(doc.row,'terms'))],
  if(doc.invoice)...[
    pw.SizedBox(height:18),pw.Text('Bank Details:',style:pw.TextStyle(fontWeight:pw.FontWeight.bold)),pw.SizedBox(height:5),
    pw.Align(alignment:pw.Alignment.centerLeft,child:pw.SizedBox(width:280,child:pw.Table(border:pw.TableBorder.all(color:PdfColors.grey600,width:.5),children:[
      for(final e in bankFields.entries)pw.TableRow(children:[pw.Padding(padding:const pw.EdgeInsets.all(4),child:pw.Text(e.value)),pw.Padding(padding:const pw.EdgeInsets.all(4),child:pw.Text(docField(doc.company,e.key)))]),
    ]))),
  ],
  pw.SizedBox(height:18),assets.signatureBlock(),pw.Text('Authorized Signature'),
];

Future<void> showCommercialPreview(BuildContext context,CommercialDocument doc,{bool saved=false})=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
  title:Text('${doc.title} preview'),
  content:SizedBox(width:760,child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
    if(!saved)const Text('Preview · number assigned when saved',style:TextStyle(color:Colors.grey,fontSize:12)),
    const SizedBox(height:12),
    Container(color:Colors.white,padding:const EdgeInsets.all(18),child:DefaultTextStyle(style:const TextStyle(color:Colors.black,fontSize:12,height:1.4),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Expanded(child:Icon(Icons.apartment_outlined,size:64,color:documentRed)),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.end,children:[Text(doc.title,style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold)),Text(doc.number.isEmpty?'Number assigned on save':doc.number)])),
      ]),
      const SizedBox(height:12),Text(docField(doc.company,'legal_name'),style:const TextStyle(fontWeight:FontWeight.bold)),for(final l in doc.companyDetails)Text(l),
      const SizedBox(height:18),
      Wrap(spacing:24,runSpacing:12,children:[
        Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('To'),Text(docField(doc.customer,'name'),style:const TextStyle(fontWeight:FontWeight.bold)),for(final l in doc.customerDetails)Text(l)]),
        Column(crossAxisAlignment:CrossAxisAlignment.start,children:[for(final m in doc.meta)Text('${m.$1} : ${m.$2}')]),
      ]),
      const SizedBox(height:18),const Text('Subject :'),Text(doc.subject),
      if(docField(doc.row,'introduction').isNotEmpty)Text(docField(doc.row,'introduction')),
      if(doc.billingNote.isNotEmpty)Text(doc.billingNote),
      const SizedBox(height:12),
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:DataTable(
        headingRowColor:const WidgetStatePropertyAll(documentRed),headingTextStyle:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold,fontSize:12),
        dataRowMinHeight:44,dataRowMaxHeight:180,columnSpacing:16,horizontalMargin:8,
        columns:[for(final h in doc.headers)DataColumn(label:Text(h))],
        rows:[for(final r in doc.entries)DataRow(cells:[for(var i=0;i<r.length;i++)DataCell(i==1?SizedBox(width:220,child:Text(r[i])):Text(r[i]))])],
      )),
      const SizedBox(height:12),
      for(var i=0;i<doc.totals.length;i++)Align(alignment:Alignment.centerRight,child:Container(width:300,color:i==doc.totals.length-1?const Color(0xFFF0F0F0):Colors.white,padding:const EdgeInsets.all(6),child:Row(children:[Expanded(child:Text(doc.totals[i].$1)),Text(doc.totals[i].$2,style:const TextStyle(fontWeight:FontWeight.bold))]))),
      const SizedBox(height:6),Text('Total In Words: ${doc.words}',textAlign:TextAlign.right),
      for(final e in const {'notes':'Notes','terms':'Terms & Conditions'}.entries)if(docField(doc.row,e.key).isNotEmpty)...[const SizedBox(height:16),Text(e.value,style:const TextStyle(fontWeight:FontWeight.bold)),Text(docField(doc.row,e.key))],
      if(doc.invoice)...[const SizedBox(height:18),const Text('Bank Details:'),for(final e in bankFields.entries)Text('${e.value}: ${docField(doc.company,e.key)}')],
      const SizedBox(height:24),const Text('Authorized Signature'),
    ]))),
  ]))),
  actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(saved?'Close':'Back to editing'))],
));
