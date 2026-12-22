import 'package:flutter/material.dart';
import 'infit_brand.dart';
import 'proposed_pricing.dart';
import 'marketing_policies.dart';

/// Public product information. No live records, credentials, or payments.
class MarketingPage extends StatefulWidget {
  const MarketingPage({super.key,required this.onTrial,required this.onLogin});
  final VoidCallback onTrial,onLogin;
  @override
  State<MarketingPage> createState()=>_MarketingPageState();
}

class _MarketingPageState extends State<MarketingPage>{
  static const forest=InfitBrand.forest,green=InfitBrand.green,lime=InfitBrand.lime,
    ink=InfitBrand.ink,muted=InfitBrand.muted,line=InfitBrand.line;
  static const paper=Color(0xFFF5F7F3), pale=Color(0xFFE7F0E3);
  final features=GlobalKey(),solutions=GlobalKey(),einvoice=GlobalKey(),pricing=GlobalKey(),faq=GlobalKey();
  int selected=0;
  static const modules=[
    ('Estimation & quotations','Prepare the work. Price it with confidence.',
      'Build itemized cost estimates and quotations, including material, labour and other job costs. Revise proposals without losing the history of approved work.',
      ['Cost estimates and selling prices','Itemized quantities, rates and section headings','Quotation revisions, approvals and variation quotations'],Icons.calculate_outlined),
    ('Projects & customers','Keep every project in order.',
      'Connect the client, scope, approved quotation, LPO, drawings and project documents. Follow the job from initial enquiry to completion.',
      ['Project and customer records','LPO and variation tracking','Drawing and document organization'],Icons.folder_open_outlined),
    ('Invoices & tax invoices','Bill according to the way you work.',
      'Generate invoices against quotations or from scratch. Handle advance and progress claims, percentage billing and tax invoices with professional document layouts.',
      ['Quotation-to-invoice workflow','Advance, staged and percentage billing','Tax invoices, credit notes and document history'],Icons.receipt_long_outlined),
    ('Payments & receivables','Know exactly what is outstanding.',
      'Record payments, allocate receipts against invoices and follow the remaining customer balance. Keep the billing and collection records connected to the project.',
      ['Payment receipts and allocation','Outstanding invoices by customer and project','Customer statements and receipt vouchers'],Icons.account_balance_wallet_outlined),
    ('Expenses & costs','Understand what your projects cost.',
      'Record material purchases and administrative expenses. Allocate project costs, organize expense records and review the financial impact of your work.',
      ['Material and administrative expenses','Project cost allocation','Expense records and Excel export'],Icons.inventory_2_outlined),
    ('Reports & documents','Make better decisions with clear records.',
      'Review project financial performance, invoicing and receivables. Create professional PDFs with your company identity rather than rebuilding documents in spreadsheets.',
      ['Project financial overview and unpaid invoices','Company profiles and document numbering','Custom document layouts, logo and PDF exports'],Icons.bar_chart_outlined),
  ];
  void jump(GlobalKey key){
    final target=key.currentContext;
    if(target!=null){
      Scrollable.ensureVisible(target,duration:const Duration(milliseconds:400),curve:Curves.easeOutCubic);
    }
  }
  TextStyle h(double size,{Color color=ink,double weight=750})=>TextStyle(fontFamily:'PlusJakartaSans',
    fontSize:size,height:1.12,letterSpacing:-size*.042,fontWeight:FontWeight.w700,
    fontVariations:[FontVariation('wght',weight)],color:color);
  TextStyle p({double size=16,Color color=muted})=>TextStyle(fontFamily:'PlusJakartaSans',fontSize:size,height:1.65,color:color);
  Widget eyebrow(String label,{bool dark=false})=>Text(label,style:TextStyle(fontSize:11,
    fontWeight:FontWeight.w700,letterSpacing:1.65,color:dark?lime:green));
  Widget cta(String label,VoidCallback action,{bool dark=false,bool secondary=false})=>
    secondary?OutlinedButton(onPressed:action,style:OutlinedButton.styleFrom(
      foregroundColor:dark?Colors.white:forest,side:BorderSide(color:dark?const Color(0xFF69857A):line),
      padding:const EdgeInsets.symmetric(horizontal:19,vertical:17),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(11))),
      child:Text(label)):FilledButton(onPressed:action,style:FilledButton.styleFrom(
      backgroundColor:dark?lime:forest,foregroundColor:dark?forest:Colors.white,
      padding:const EdgeInsets.symmetric(horizontal:20,vertical:17),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(11))),
      child:Row(mainAxisSize:MainAxisSize.min,children:[Flexible(child:Text(label)),const SizedBox(width:10),const Icon(Icons.arrow_forward,size:17)]));
  Widget split(Widget left,Widget right,{int a=1,int b=1,double threshold=850,double gap=48})=>LayoutBuilder(builder:(context,c)=>
    c.maxWidth>=threshold?Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
      Expanded(flex:a,child:left),SizedBox(width:gap),Expanded(flex:b,child:right),
    ]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[left,SizedBox(height:gap*.65),right]));
  Widget section(String label,String title,String body)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    eyebrow(label),const SizedBox(height:15),LayoutBuilder(builder:(context,c)=>Text(title,style:h(c.maxWidth>=700?43:32))),
    const SizedBox(height:14),Text(body,style:p()),
  ]);
  Widget check(String title,{bool dark=false})=>Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Icon(Icons.check,size:20,color:dark?lime:green),const SizedBox(width:10),Expanded(child:Text(title,style:p(size:14,color:dark?Colors.white:ink))),
  ]));
  Widget shell(Widget child,{Color color=Colors.white,EdgeInsetsGeometry padding=const EdgeInsets.all(24),Color border=line})=>Container(
    padding:padding,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(16),border:Border.all(color:border)),child:child);
  Widget nav()=>LayoutBuilder(builder:(context,c){
    final wide=c.maxWidth>=980;
    final links=Wrap(spacing:4,runSpacing:2,children:[
      TextButton(onPressed:()=>jump(features),child:const Text('Features')),
      TextButton(onPressed:()=>jump(solutions),child:const Text('Solutions')),
      TextButton(onPressed:()=>jump(einvoice),child:const Text('E-invoicing')),
      TextButton(onPressed:()=>jump(pricing),child:const Text('Pricing')),
      TextButton(onPressed:()=>jump(faq),child:const Text('FAQ')),
    ]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        if(wide)...[const SizedBox(width:220,child:InfitWordmark(size:25)),Expanded(child:Align(alignment:Alignment.center,child:links)),const SizedBox(width:12)]
        else Expanded(child:Align(alignment:Alignment.centerLeft,child:FittedBox(fit:BoxFit.scaleDown,child:InfitWordmark(size:c.maxWidth<380?21:25)))),
        TextButton(onPressed:widget.onLogin,child:const Text('Log in')),
        if(wide)cta('Start free trial',widget.onTrial),
      ]),
      if(!wide)links,
      const SizedBox(height:14),const Divider(height:1,color:line),
    ]);
  });
  Widget flowLine(String title,String subtitle,IconData icon,{bool last=false})=>Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Column(children:[Container(width:39,height:39,decoration:BoxDecoration(color:const Color(0xFF274C3E),borderRadius:BorderRadius.circular(5)),
      child:Icon(icon,color:lime,size:21)),if(!last)Container(height:34,width:1,color:const Color(0xFF648375))]),
    const SizedBox(width:15),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:h(16,color:Colors.white,weight:700)),const SizedBox(height:5),
      Text(subtitle,style:p(size:12,color:const Color(0xFFBBD1C5))),
    ])),
  ]);
  Widget previewMetric(String title,String value,IconData icon)=>Expanded(child:Container(
    padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Colors.white,
      borderRadius:BorderRadius.circular(10),border:Border.all(color:line)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(icon,color:green,size:18),const SizedBox(height:8),
      Text(title,style:p(size:11)),const SizedBox(height:5),
      FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text(value,style:h(21))),
    ])));
  Widget previewRow(String name,String subtitle,String value,IconData icon)=>Padding(
    padding:const EdgeInsets.symmetric(vertical:9),child:Row(children:[
      Container(width:34,height:34,decoration:BoxDecoration(color:pale,borderRadius:BorderRadius.circular(8)),
        child:Icon(icon,color:green,size:18)),const SizedBox(width:9),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(name,style:h(13,weight:680)),Text(subtitle,style:p(size:10)),
      ])),Text(value,style:h(12,weight:680)),
    ]));
  Widget heroVisual()=>Container(
    padding:const EdgeInsets.all(16),
    decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF102D27),Color(0xFF245949)],
      begin:Alignment.topLeft,end:Alignment.bottomRight),borderRadius:BorderRadius.circular(24)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[const InfitMark(dark:true,size:24),const SizedBox(width:8),
        Expanded(child:Text('Your business at a glance',style:h(16,color:Colors.white))),
        Text('Product preview',style:p(size:10,color:lime)),
      ]),
      const SizedBox(height:16),
      Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:paper,borderRadius:BorderRadius.circular(15)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Dashboard',style:h(25)),const SizedBox(height:4),
          Text('Illustrative example · AED',style:p(size:11)),
          const SizedBox(height:14),
          Row(children:[previewMetric('Invoiced','24,300',Icons.receipt_long_outlined),
            const SizedBox(width:8),previewMetric('Received','19,800',Icons.account_balance_wallet_outlined)]),
          const SizedBox(height:12),
          shell(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[Expanded(child:Text('Collection overview',style:h(15))),Text('81% received',style:p(size:11,color:green))]),
            const SizedBox(height:14),
            ClipRRect(borderRadius:BorderRadius.circular(8),child:const SizedBox(height:11,child:Row(children:[
              Expanded(flex:198,child:ColoredBox(color:green)),Expanded(flex:45,child:ColoredBox(color:Color(0xFFD8E4D5))),
            ]))),
            const SizedBox(height:16),
            previewRow('Outstanding','Track remaining payments','AED 4,500',Icons.schedule),
          ]),padding:const EdgeInsets.all(13)),
          const SizedBox(height:12),
          shell(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Project activity',style:h(15)),
            previewRow('Office fit-out','Quotation approved','Quote',Icons.description_outlined),
            const Divider(height:1,color:line),
            previewRow('Retail renovation','Invoice prepared','Billing',Icons.receipt_long_outlined),
            const Divider(height:1,color:line),
            previewRow('Site materials','Expense recorded','Costs',Icons.inventory_2_outlined),
          ]),padding:const EdgeInsets.all(13)),
        ])),
      const SizedBox(height:15),Text('Manage the job, the billing and the cash flow together.',style:p(size:13,color:Colors.white)),
    ]));
  Widget hero()=>LayoutBuilder(builder:(context,c)=>Container(
    padding:EdgeInsets.all(c.maxWidth>=1000?34:18),
    decoration:BoxDecoration(
      gradient:const LinearGradient(colors:[Color(0xFFF3F8F1),Color(0xFFFFFFFF),Color(0xFFE6F0E9)],
        begin:Alignment.topLeft,end:Alignment.bottomRight),
      borderRadius:BorderRadius.circular(26),border:Border.all(color:line)),
    child:split(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    eyebrow('BUSINESS MANAGEMENT FOR FIT-OUT & CONTRACTING'),const SizedBox(height:22),
    LayoutBuilder(builder:(context,c)=>Text.rich(TextSpan(text:'From projects\nto payments.',style:h(c.maxWidth>450?65:43),
      children:[TextSpan(text:'\nAll in one place.',style:h(c.maxWidth>450?65:43,color:green))]))),
    const SizedBox(height:22),
    Text('Win work with professional quotations. Keep every job, cost and invoice connected. Know what you’re owed and spend less time chasing spreadsheets.',style:p(size:18)),
    const SizedBox(height:28),Wrap(spacing:10,runSpacing:10,children:[
      cta('Start free trial',widget.onTrial),cta('Explore features',()=>jump(features),secondary:true),
    ]),
    const SizedBox(height:17),Text('No card required. No automatic charges. Company approval required.',style:p(size:12)),
  ]),heroVisual(),a:6,b:5,gap:38)));
  Widget industries()=>shell(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    eyebrow('BUILT AROUND YOUR BUSINESS'),const SizedBox(height:16),
    Wrap(spacing:28,runSpacing:16,children:[
      for(final item in const [(Icons.architecture_outlined,'Interior fit-out'),(Icons.construction_outlined,'Contracting'),(Icons.apartment_outlined,'Construction'),(Icons.handyman_outlined,'Specialist trades')])
        Row(mainAxisSize:MainAxisSize.min,children:[Icon(item.$1,color:green,size:21),const SizedBox(width:9),Text(item.$2,style:h(15,weight:650))]),
    ]),
  ]),color:paper);
  Widget onboarding()=>shell(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('Getting started is simple.',style:h(30)),const SizedBox(height:10),
    Text('Create your account, verify your email and submit your company details. Once approved, your workspace is ready to explore.',style:p(size:14)),
    const SizedBox(height:22),
    LayoutBuilder(builder:(context,c){
      final columns=c.maxWidth>=840?4:c.maxWidth>=520?2:1;
      final width=(c.maxWidth-(columns-1)*12)/columns;
      return Wrap(spacing:12,runSpacing:12,children:[
        for(final item in const [
          (Icons.person_add_alt_1_outlined,'Create an account','Register with your company email.'),
          (Icons.mark_email_read_outlined,'Verify your email','Use the confirmation link to sign in.'),
          (Icons.business_outlined,'Add your company','Submit your business details for approval.'),
          (Icons.dashboard_outlined,'Start working','Open your approved company workspace.'),
        ])SizedBox(width:width,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Container(width:42,height:42,decoration:BoxDecoration(color:pale,borderRadius:BorderRadius.circular(10)),
            child:Icon(item.$1,color:green,size:22)),const SizedBox(height:10),
          Text(item.$2,style:h(16)),const SizedBox(height:5),Text(item.$3,style:p(size:13)),
        ])),
      ]);
    }),const SizedBox(height:24),Align(alignment:Alignment.centerLeft,child:cta('Start free trial',widget.onTrial)),
  ]),color:paper,padding:const EdgeInsets.all(25));
  Widget moduleSection()=>LayoutBuilder(builder:(context,c){
    final m=modules[selected];
    final menu=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(var i=0;i<modules.length;i++)Padding(padding:const EdgeInsets.only(bottom:5),child:Material(
        color:i==selected?pale:paper,borderRadius:BorderRadius.circular(12),child:InkWell(key:ValueKey('module-$i'),borderRadius:BorderRadius.circular(12),onTap:()=>setState(()=>selected=i),
          child:Padding(padding:const EdgeInsets.symmetric(vertical:15,horizontal:13),child:Row(children:[
            Icon(modules[i].$5,size:20,color:green),const SizedBox(width:10),
            Expanded(child:Text(modules[i].$1,style:TextStyle(fontWeight:i==selected?FontWeight.w700:FontWeight.w500,fontSize:14))),
            Icon(Icons.chevron_right,color:i==selected?forest:muted,size:18),
          ]))))),
    ]);
    final details=shell(AnimatedSwitcher(duration:const Duration(milliseconds:180),child:KeyedSubtree(key:ValueKey(selected),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(width:48,height:48,alignment:Alignment.centerLeft,child:Icon(m.$5,size:34,color:green)),const SizedBox(height:16),
      eyebrow(m.$1.toUpperCase()),const SizedBox(height:11),Text(m.$2,style:h(31)),const SizedBox(height:14),
      Text(m.$3,style:p()),const SizedBox(height:18),
      for(final item in m.$4)check(item),
      const SizedBox(height:17),Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:widget.onTrial,child:const Text('Try this in your free trial →'))),
    ]))),color:paper,padding:const EdgeInsets.all(24));
    return c.maxWidth>=760?Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Expanded(flex:3,child:menu),const SizedBox(width:22),Expanded(flex:5,child:details),
    ]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[menu,const SizedBox(height:14),details]);
  });
  Widget benefit(String title,String body,IconData icon,Color surface,Color accent)=>shell(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Container(width:48,height:48,decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(14)),
      child:Icon(icon,color:accent,size:26)),
    const SizedBox(height:18),Text(title,style:h(23)),const SizedBox(height:10),Text(body,style:p(size:14,color:ink)),
  ]),color:surface,border:surface,padding:const EdgeInsets.all(24));
  Widget benefits()=>LayoutBuilder(builder:(context,c){
    final cols=c.maxWidth>=850?3:c.maxWidth>=550?2:1;
    final width=(c.maxWidth-14*(cols-1))/cols;
    return Wrap(spacing:14,runSpacing:14,children:[
      for(final item in const [
        ('Spend less time on paperwork','Turn an approved quotation into an invoice without starting over. Keep project details and billing records connected.',Icons.layers_outlined,Color(0xFFE5F2E9),Color(0xFF126A4B)),
        ('Stay on top of cash flow','See what you invoiced, what customers paid and what’s still outstanding. Follow up with confidence.',Icons.insights_outlined,Color(0xFFF0F4DF),Color(0xFF526A16)),
        ('Look professional on every job','Send branded quotations, invoices and statements with your own logo and business details.',Icons.description_outlined,Color(0xFFE9EFF6),Color(0xFF345D82)),
      ])SizedBox(width:width,child:benefit(item.$1,item.$2,item.$3,item.$4,item.$5)),
    ]);
  });
  Widget eStep(String title,String body,IconData icon)=>Padding(padding:const EdgeInsets.only(bottom:20),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Container(width:42,height:42,decoration:BoxDecoration(color:pale,borderRadius:BorderRadius.circular(5)),child:Icon(icon,color:green,size:23)),
    const SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(title,style:h(17,weight:700)),const SizedBox(height:6),Text(body,style:p(size:14)),
    ])),
  ]));
  Widget eDiagram()=>shell(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    eyebrow('HOW THE UAE MODEL WORKS',dark:true),const SizedBox(height:20),
    flowLine('Your business','Prepare invoice data in InfitBooks',Icons.business_outlined),
    flowLine('Your accredited provider','Validate and convert to the required structured format',Icons.verified_outlined),
    flowLine('Buyer’s accredited provider','Receive and route the electronic invoice',Icons.sync_alt),
    flowLine('Your customer','Receive invoice data electronically',Icons.business_center_outlined,last:true),
    const SizedBox(height:18),Container(height:1,color:const Color(0xFF496A5B)),const SizedBox(height:18),
    Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Icon(Icons.account_balance_outlined,color:lime,size:25),const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Tax reporting to the FTA',style:h(17,color:Colors.white)),
        const SizedBox(height:6),Text('Applicable tax data is reported through the accredited provider network under the UAE model.',style:p(size:13,color:const Color(0xFFBBD1C5))),
      ])),
    ]),
  ]),color:forest,border:forest,padding:const EdgeInsets.all(24));
  Widget eSection()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    section('UAE E-INVOICING','Prepare for electronic invoicing, without rebuilding your workflow.',
      'An electronic invoice is structured, machine-readable invoice data exchanged through accredited service providers. A PDF or an emailed tax invoice alone is not an e-invoice.'),
    const SizedBox(height:30),
    split(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      eStep('Connect your provider','Choose an eligible UAE Accredited Service Provider (ASP), complete its onboarding and connect supported access credentials securely.',Icons.link),
      eStep('Create and review the invoice','Prepare your invoice in InfitBooks. Check customer and supplier details, amounts, VAT and required structured fields before sending.',Icons.fact_check_outlined),
      eStep('Send through the ASP','After authorization, the planned integration submits structured invoice data to the connected provider, which handles exchange and required reporting.',Icons.send_outlined),
      eStep('Track the result','Review available provider validation, delivery and rejection statuses. Correct issues and retain an auditable invoice history.',Icons.track_changes),
    ]),eDiagram(),gap:38),
    const SizedBox(height:20),
    shell(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('What this means for your business',style:h(25)),const SizedBox(height:12),
      check('Less re-entering invoice information into separate systems.'),
      check('Earlier visibility of missing fields and validation problems.'),
      check('A clearer trail of submission status, corrections and invoice records.'),
      check('Practice invoice review, validation, submission and status tracking in a test environment before live onboarding.'),
      const SizedBox(height:14),Text('Practice mode is for testing only. InfitBooks is not an accredited service provider. Live exchange requires a supported accredited provider, completed onboarding and approved production access. Commercial terms and provider fees are subject to confirmation. Software alone does not guarantee tax compliance.',style:p(size:12)),
      const SizedBox(height:8),const SelectableText('Official UAE guidance: mof.gov.ae/en/about-us/initiatives/einvoicing/',style:TextStyle(fontSize:12,color:green)),
    ]),color:paper),
  ]);
  Widget plan()=>shell(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    eyebrow('STANDARD PLAN'),const SizedBox(height:14),
    Text('Free trial',style:h(45)),const SizedBox(height:7),
    Text('Try the tools your business needs, before committing to a subscription.',style:p(size:14)),
    const SizedBox(height:18),const Divider(height:1,color:line),const SizedBox(height:17),
    check('Quotations, projects, invoices and expenses'),
    check('Payment tracking and business reports'),
    check('Branded documents and e-invoicing practice'),
    const SizedBox(height:20),cta('Start free trial',widget.onTrial),
    const SizedBox(height:13),Text('No payment or card required. Approved trial access only. Paid subscriptions are not active.',style:p(size:12)),
    if(DateTime.now().toUtc().add(const Duration(hours:4)).isBefore(DateTime.utc(2027,1,11)))...[
      const SizedBox(height:12),shell(Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Icon(Icons.event_available_outlined,color:green,size:21),const SizedBox(width:10),
        Expanded(child:Text('Launch offer: approved companies get free access through 10 January 2027 (UAE time).',style:p(size:13,color:forest))),
      ]),color:pale,border:pale,padding:const EdgeInsets.all(12)),
    ],
    const SizedBox(height:22),const Divider(height:1,color:line),const SizedBox(height:16),
    Text('Planned monthly subscriptions',style:h(20)),const SizedBox(height:10),
    for(final tier in const [
      ('Standard',ProposedPricing.standardLabel,'Business and project management'),
      ('Complete',ProposedPricing.completeLabel,'Standard plus live e-invoicing, subject to provider agreement'),
    ])Padding(padding:const EdgeInsets.only(bottom:10),child:Container(padding:const EdgeInsets.all(12),
      decoration:BoxDecoration(color:tier.$1=='Complete'?pale:paper,borderRadius:BorderRadius.circular(12),border:Border.all(color:line)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Expanded(child:Text(tier.$1,style:h(17))),Text(tier.$2,style:h(23,color:green))]),
        Text(tier.$3,style:p(size:12)),Text('Per company / month · planned',style:p(size:11)),
      ]))),
    Text('VAT inclusive where applicable. Complete plan document allowance and provider fees are not finalized. No automatic charge or paid checkout.',style:p(size:12)),
  ]),padding:const EdgeInsets.all(26));
  Widget questions()=>Column(children:[
    for(final q in const [
      ('Who is InfitBooks designed for?','Interior fit-out, construction, contracting and specialist project-based companies.'),
      ('How do I start my free trial?','Create an account, verify your email and submit your company details. Access begins after administrator approval. No payment or card is required. Approved launch customers can use the trial through January 10, 2027 (UAE time). New approvals from January 11 receive 14 days free.'),
      ('Can I use my own company logo and document format?','Yes. Company profiles, numbering, document branding and customizable layouts support your own business identity.'),
      ('Is a PDF tax invoice an e-invoice?','No. UAE electronic invoicing uses structured data exchanged through accredited service providers. A PDF is a human-readable document, not a substitute for that exchange.'),
      ('Do I need an accredited provider?','For live electronic invoice exchange, you need an eligible provider, completed onboarding and a supported connection. InfitBooks is the business management application, not the provider.'),
      ('Will my free trial automatically charge me?','No. Paid subscription billing is not active. Any future subscription requires separate commercial activation.'),
    ])ExpansionTile(tilePadding:const EdgeInsets.symmetric(horizontal:0,vertical:5),childrenPadding:const EdgeInsets.only(bottom:18),
      title:Text(q.$1,style:h(15,weight:650)),children:[Align(alignment:Alignment.centerLeft,child:Text(q.$2,style:p(size:14)))]),
  ]);
  @override
  Widget build(BuildContext context){
    final base=Theme.of(context);
    final theme=base.copyWith(colorScheme:ColorScheme.fromSeed(seedColor:forest,primary:forest,secondary:green),
      textTheme:base.textTheme.apply(fontFamily:'PlusJakartaSans',bodyColor:ink,displayColor:ink));
    return Theme(data:theme,child:Scaffold(backgroundColor:Colors.white,
      body:SafeArea(child:SingleChildScrollView(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1260),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:22,vertical:22),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          nav(),const SizedBox(height:38),hero(),const SizedBox(height:32),industries(),
          const SizedBox(height:64),
          KeyedSubtree(key:solutions,child:section('WHY INFITBOOKS','More time for your business. Less time on admin.','Bring your jobs, documents and cash flow into one reliable workspace.')),
          const SizedBox(height:24),benefits(),const SizedBox(height:72),
          KeyedSubtree(key:features,child:section('PRODUCT','From the first quote to the final payment.','Choose a part of your workflow to see how InfitBooks helps you manage it.')),
          const SizedBox(height:28),moduleSection(),const SizedBox(height:76),
          KeyedSubtree(key:einvoice,child:eSection()),const SizedBox(height:50),
          onboarding(),const SizedBox(height:76),
          KeyedSubtree(key:pricing,child:split(section('PRICING','Start free. Choose your plan later.','Explore the workspace without entering card details. Choose the right plan for your business when paid subscriptions become available.'),plan(),gap:48)),
          const SizedBox(height:76),
          KeyedSubtree(key:faq,child:section('QUESTIONS','Frequently asked questions.','Understand the product, trial and electronic invoicing before getting started.')),
          const SizedBox(height:16),questions(),const SizedBox(height:36),
          shell(split(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            eyebrow('GET STARTED',dark:true),const SizedBox(height:12),
            Text('Your next project starts here.',style:h(36,color:Colors.white)),
            const SizedBox(height:10),Text('Give your business a clearer way to manage work, invoices and collections. Try InfitBooks free.',style:p(color:const Color(0xFFD4E5D9))),
          ]),Align(alignment:Alignment.centerRight,child:cta('Start free trial',widget.onTrial,dark:true)),gap:20,a:3,b:1),color:forest,border:forest),
          const SizedBox(height:34),const InfitWordmark(size:23),const SizedBox(height:12),
          Text('Project-based business management. From projects to payments.',style:p(size:13)),
          const SizedBox(height:9),Text('Prelaunch website. No payments are collected. Trial registration and live e-invoicing require separate approved environments. Commercial naming and launch remain subject to clearance.',style:p(size:11)),
          Wrap(spacing:8,children:[
            TextButton(onPressed:()=>MarketingPolicies.show(context,'Privacy information',MarketingPolicies.privacy),child:const Text('Privacy')),
            TextButton(onPressed:()=>MarketingPolicies.show(context,'Trial terms',MarketingPolicies.terms),child:const Text('Terms')),
            TextButton(onPressed:()=>MarketingPolicies.show(context,'Support',MarketingPolicies.contact),child:const Text('Support')),
          ]),
          const SizedBox(height:12),
        ])))))),
    ));
  }
}
