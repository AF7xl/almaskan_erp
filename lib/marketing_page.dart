import 'package:flutter/material.dart';
import 'erp_theme.dart';
import 'demo_data.dart';

/// Public prelaunch presentation. No auth, customer forms, backend or billing.
class MarketingPage extends StatefulWidget {
  const MarketingPage({super.key,required this.openWorkspace});
  final VoidCallback openWorkspace;
  @override
  State<MarketingPage> createState()=>_MarketingPageState();
}

class _MarketingPageState extends State<MarketingPage> {
  final features=GlobalKey(),pricing=GlobalKey(),guide=GlobalKey();
  final data=DemoData();
  int stage=0;
  final stages=const [
    ('Quotation','Prepare a detailed scope and track approval.',Icons.description_outlined),
    ('Project & LPO','Organize drawings, project progress and approved work.',Icons.folder_open_outlined),
    ('Invoice','Create staged billing and link issued documents.',Icons.receipt_long_outlined),
    ('Payment','Track outstanding balances and received payments.',Icons.account_balance_wallet_outlined),
  ];
  static const ink=Color(0xFF321822), cream=Color(0xFFF8F3EF),gold=Color(0xFFD8B79C);
  void jump(GlobalKey key){
    final target=key.currentContext;
    if(target!=null)Scrollable.ensureVisible(target,duration:const Duration(milliseconds:450));
  }
  void availability(String title)=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
    title:Text(title),
    content:const Text('The ERP is in prelaunch review. Account registration, trial access and paid subscriptions are not available on this preview. No personal details or payments are collected.'),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  ));
  Widget section(String eyebrow,String title,String body)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(eyebrow,style:const TextStyle(color:ErpStyle.brand,fontSize:12,fontWeight:FontWeight.w800,letterSpacing:2)),
    const SizedBox(height:10),
    Text(title,style:const TextStyle(fontSize:30,height:1.15,fontWeight:FontWeight.w800,color:ink)),
    const SizedBox(height:12),Text(body,style:const TextStyle(fontSize:16,height:1.55,color:ErpStyle.muted)),
  ]);
  Widget card(IconData icon,String title,String body)=>Container(
    padding:const EdgeInsets.all(20),
    decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(18),border:Border.all(color:ErpStyle.line)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(icon,color:ErpStyle.brand,size:28),const SizedBox(height:18),
      Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w800,color:ink)),
      const SizedBox(height:8),Text(body),
    ]),
  );
  Widget metric(String label,String value)=>Container(
    padding:const EdgeInsets.all(15),
    decoration:BoxDecoration(color:cream,borderRadius:BorderRadius.circular(12)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:const TextStyle(fontSize:12,color:ErpStyle.muted)),const SizedBox(height:6),
      Text(value,style:const TextStyle(color:ink,fontSize:20,fontWeight:FontWeight.w800)),
    ]),
  );
  Widget sample()=>Container(
    padding:const EdgeInsets.all(20),
    decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(22),border:Border.all(color:ErpStyle.line)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Row(children:[Expanded(child:Text('Sample project overview',style:TextStyle(color:ink,fontWeight:FontWeight.w800,fontSize:17))),Icon(Icons.science_outlined,color:ErpStyle.brand)]),
      const SizedBox(height:6),const Text('Villa ceiling works · Fictional data'),
      const SizedBox(height:18),
      metric('Approved contract incl. VAT',aed(data.contract('PRJ-001'))),
      const SizedBox(height:10),
      metric('Outstanding issued invoices',aed(data.outstanding('PRJ-001'))),
      const SizedBox(height:16),const Text('Site progress · 65%'),
      const SizedBox(height:8),const LinearProgressIndicator(value:0.65,minHeight:8,borderRadius:BorderRadius.all(Radius.circular(8))),
      const SizedBox(height:16),
      OutlinedButton.icon(onPressed:widget.openWorkspace,icon:const Icon(Icons.arrow_forward),label:const Text('Explore sample workspace')),
    ]),
  );
  @override
  Widget build(BuildContext context)=>Scaffold(
    backgroundColor:cream,
    appBar:AppBar(backgroundColor:cream,title:const Text('AL MASKAN  /  ERP',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800,letterSpacing:1.2)),
      actions:[TextButton(onPressed:()=>availability('Customer login'),child:const Text('Login')),const SizedBox(width:8)]),
    body:SingleChildScrollView(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1200),child:Padding(
      padding:const EdgeInsets.fromLTRB(20,14,20,32),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:8,runSpacing:8,children:[
          TextButton(onPressed:()=>jump(features),child:const Text('Features')),
          TextButton(onPressed:()=>jump(guide),child:const Text('How it works')),
          TextButton(onPressed:()=>jump(pricing),child:const Text('Pricing')),
          TextButton(onPressed:widget.openWorkspace,child:const Text('Interactive demo')),
        ]),
        const SizedBox(height:12),
        Container(padding:const EdgeInsets.all(26),decoration:BoxDecoration(
          gradient:const LinearGradient(colors:[ink,Color(0xFF722C40)],begin:Alignment.topLeft,end:Alignment.bottomRight),
          borderRadius:BorderRadius.circular(24)),
          child:LayoutBuilder(builder:(context,c){
            final intro=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Text('BUILT FOR FIT-OUT & CONTRACTING',style:TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.w800,letterSpacing:1.8)),
              const SizedBox(height:20),
              Text('Every project.\nEvery payment.\nOne workspace.',style:TextStyle(fontSize:c.maxWidth>700?50:36,color:Colors.white,height:1.08,fontWeight:FontWeight.w900,letterSpacing:-1.1)),
              const SizedBox(height:18),
              const Text('Bring quotations, project documents, billing, expenses and receivables together in one organized ERP.',style:TextStyle(color:Color(0xFFF1DDE2),fontSize:17,height:1.5)),
              const SizedBox(height:22),
              Wrap(spacing:10,runSpacing:10,children:[
                FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:gold,foregroundColor:ink),onPressed:widget.openWorkspace,icon:const Icon(Icons.play_arrow),label:const Text('Try interactive demo')),
                OutlinedButton(style:OutlinedButton.styleFrom(foregroundColor:Colors.white,side:const BorderSide(color:gold)),onPressed:()=>jump(pricing),child:const Text('View pricing')),
              ]),
              const SizedBox(height:14),const Text('Prelaunch preview · No signup or payment required',style:TextStyle(color:gold,fontSize:12)),
            ]);
            return c.maxWidth>=800?Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
              Expanded(flex:5,child:intro),const SizedBox(width:30),Expanded(flex:4,child:sample()),
            ]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[intro,const SizedBox(height:24),sample()]);
          })),
        const SizedBox(height:42),
        section('01 / WORKSPACE','From enquiry to final payment','A project-first workflow designed for the day-to-day needs of interior, gypsum and fit-out businesses.'),
        const SizedBox(height:18),
        LayoutBuilder(key:features,builder:(context,c){
          final cols=c.maxWidth>=900?3:c.maxWidth>=570?2:1;
          final width=(c.maxWidth-12*(cols-1))/cols;
          return Wrap(spacing:12,runSpacing:12,children:[
            for(final item in const [
              (Icons.description_outlined,'Quotations & variations','Create itemized scopes, revisions and variation quotations.'),
              (Icons.folder_copy_outlined,'Project management','Organize project records, LPO status and documents.'),
              (Icons.receipt_long_outlined,'Invoices & tax invoices','Track billing stages and generate business documents.'),
              (Icons.account_balance_wallet_outlined,'Receivables','Follow payments, balances and customer statements.'),
              (Icons.inventory_2_outlined,'Expenses','Separate project material costs and company overheads.'),
              (Icons.bar_chart_outlined,'Business reports','Review project performance and unpaid invoices.'),
            ]) SizedBox(width:width,child:card(item.$1,item.$2,item.$3)),
          ]);
        }),
        const SizedBox(height:42),
        KeyedSubtree(key:guide,child:section('02 / GUIDED TOUR','See the workflow in action','Explore a fictional project from quotation to receipt. Nothing is sent or saved to a real account.')),
        const SizedBox(height:16),
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(18)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Wrap(spacing:8,runSpacing:8,children:[for(var i=0;i<stages.length;i++) ChoiceChip(label:Text(stages[i].$1),selected:stage==i,onSelected:(_)=>setState(()=>stage=i))]),
          const SizedBox(height:18),Icon(stages[stage].$3,color:ErpStyle.brand,size:35),
          const SizedBox(height:12),Text(stages[stage].$1,style:Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height:8),Text(stages[stage].$2),
          const SizedBox(height:14),
          metric(switch(stage){0=>'Approved sample contract',1=>'Sample project progress',2=>'Issued sample tax invoices',_=>'Sample outstanding balance'},
            switch(stage){0=>aed(data.contract('PRJ-001')),1=>'65%',2=>aed(data.billed('PRJ-001')),_=>aed(data.outstanding('PRJ-001'))}),
          const SizedBox(height:14),FilledButton(onPressed:stage<3?()=>setState(()=>stage++):widget.openWorkspace,child:Text(stage<3?'Next step':'Explore full demo')),
        ])),
        const SizedBox(height:42),
        KeyedSubtree(key:pricing,child:section('03 / PRICING','One clear monthly plan','Planned launch pricing, subject to commercial readiness and final subscription terms.')),
        const SizedBox(height:18),
        Container(padding:const EdgeInsets.all(24),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(20),border:Border.all(color:ErpStyle.line)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Business plan',style:TextStyle(fontSize:21,fontWeight:FontWeight.w800,color:ink)),
          const SizedBox(height:12),
          const Text('AED 399 / month',style:TextStyle(fontSize:34,fontWeight:FontWeight.w900,color:ink)),
          const Text('Per company · VAT inclusive where applicable. ASP fees separate.'),
          const SizedBox(height:16),
          for(final feature in ['Projects and customers','Quotations, invoices and PDF documents','Expense and receivable tracking','Reports and business overview'])
            Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[const Icon(Icons.check_circle_outline,color:ErpStyle.brand,size:18),const SizedBox(width:10),Expanded(child:Text(feature))])),
          const SizedBox(height:18),FilledButton(onPressed:()=>availability('Request trial access'),child:const Text('Request trial access')),
          const SizedBox(height:10),const Text('Coming at launch. No payment is accepted in this preview.',style:TextStyle(color:ErpStyle.muted)),
        ])),
        const SizedBox(height:32),
        const Divider(),const SizedBox(height:16),
        const Text('AL MASKAN ERP  •  Prelaunch product preview',style:TextStyle(fontWeight:FontWeight.w800,color:ink)),
        const SizedBox(height:8),
        const Text('Fictional demonstration only. Live e-invoicing and subscriptions are not enabled. Branding and commercial release remain subject to approval. Do not enter real business information.'),
      ]),
    )))),
  );
}
