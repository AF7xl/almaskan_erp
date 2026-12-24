import 'package:flutter/material.dart';
import 'infit_brand.dart';
import 'proposed_pricing.dart';
import 'marketing_policies.dart';

/// Public product information. No live records, credentials, or payments.
class MarketingPage extends StatefulWidget {
  const MarketingPage({super.key,required this.onTrial,required this.onLogin,this.onPlans});
  final VoidCallback? onPlans;
  final VoidCallback onTrial,onLogin;
  @override
  State<MarketingPage> createState()=>_MarketingPageState();
}

class _MarketingPageState extends State<MarketingPage>{
  static const forest=InfitBrand.forest,green=InfitBrand.green,lime=InfitBrand.lime,
    ink=InfitBrand.ink,muted=InfitBrand.muted,line=InfitBrand.line;
  static const paper=Color(0xFFF3F6F3), pale=Color(0xFFE6F1EA),
    cream=Color(0xFFF8F5ED), midnight=Color(0xFF102B36), navy=Color(0xFF183E4B), mint=Color(0xFFD9F2DE);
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
  Widget band(Widget child,{Color? color,Gradient? gradient,double vertical=76,Key? key})=>
    Container(key:key,width:double.infinity,decoration:BoxDecoration(color:color,gradient:gradient),
      child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1280),
        child:LayoutBuilder(builder:(context,c)=>Padding(
          padding:EdgeInsets.symmetric(horizontal:c.maxWidth>=1000?48:20,vertical:vertical),child:child)))));
  Widget nav()=>LayoutBuilder(builder:(context,c){
    final wide=c.maxWidth>=980;
    final links=Wrap(spacing:8,runSpacing:0,alignment:WrapAlignment.center,children:[
      TextButton(onPressed:()=>jump(features),child:const Text('Features')),
      TextButton(onPressed:()=>jump(solutions),child:const Text('Solutions')),
      TextButton(onPressed:()=>jump(einvoice),child:const Text('E-invoicing')),
      TextButton(onPressed:()=>jump(pricing),child:const Text('Pricing')),
      TextButton(onPressed:()=>jump(faq),child:const Text('FAQ')),
    ]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        if(wide)...[const SizedBox(width:196,child:InfitWordmark(size:26)),Expanded(child:links),const SizedBox(width:12)]
        else Expanded(child:Align(alignment:Alignment.centerLeft,child:InfitWordmark(size:c.maxWidth<380?21:25))),
        TextButton(onPressed:widget.onLogin,child:const Text('Log in')),
        if(wide)...[const SizedBox(width:8),cta('Start free trial',widget.onTrial)],
      ]),
      if(!wide)...[const SizedBox(height:9),links],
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
  Widget heroVisual()=>LayoutBuilder(builder:(context,c){
    final detailed=c.maxWidth>=400;
    return Container(
      padding:EdgeInsets.all(detailed?16:9),
      decoration:BoxDecoration(color:const Color(0xFFFFFFFF).withAlpha(22),
        border:Border.all(color:const Color(0xFFFFFFFF).withAlpha(42)),borderRadius:BorderRadius.circular(24)),
      child:Container(
        decoration:BoxDecoration(color:const Color(0xFFF0F4F3),borderRadius:BorderRadius.circular(17),
          boxShadow:[BoxShadow(color:Colors.black.withAlpha(70),blurRadius:35,offset:const Offset(0,18))]),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Container(padding:const EdgeInsets.symmetric(horizontal:13,vertical:10),
            decoration:const BoxDecoration(color:Colors.white,borderRadius:BorderRadius.vertical(top:Radius.circular(17))),
            child:Row(children:[
              const InfitMark(size:25),const SizedBox(width:6),
              Expanded(child:Text('Company workspace',style:h(13,weight:700))),
              const Icon(Icons.circle,size:8,color:green),const SizedBox(width:5),
              Text('Preview',style:p(size:10)),
            ])),
          const Divider(height:1,color:line),
          Padding(padding:EdgeInsets.all(detailed?18:12),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text('Business overview',style:h(detailed?28:22)),const SizedBox(height:4),
              Text('Illustrative sample · AED',style:p(size:11)),
              const SizedBox(height:15),
              Row(children:[
                previewMetric('Invoiced','24,300',Icons.receipt_long_outlined),
                const SizedBox(width:8),
                previewMetric('Received','19,800',Icons.account_balance_wallet_outlined),
              ]),
              const SizedBox(height:10),
              shell(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                Row(children:[Expanded(child:Text('Cash collection',style:h(16))),
                  Text('81% received',style:p(size:11,color:green))]),
                const SizedBox(height:13),
                ClipRRect(borderRadius:BorderRadius.circular(6),child:const SizedBox(height:12,child:Row(children:[
                  Expanded(flex:198,child:ColoredBox(color:green)),
                  Expanded(flex:45,child:ColoredBox(color:Color(0xFFEEC779))),
                ]))),
                const SizedBox(height:13),
                previewRow('Outstanding','Follow up on unpaid invoices','AED 4,500',Icons.schedule),
              ]),padding:const EdgeInsets.all(13)),
              const SizedBox(height:10),
              shell(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text('Recent work',style:h(16)),
                previewRow('Office fit-out','Quotation approved','Quote',Icons.description_outlined),
                const Divider(height:1,color:line),
                previewRow('Retail renovation','Invoice prepared','Billing',Icons.receipt_long_outlined),
                const Divider(height:1,color:line),
                previewRow('Site materials','Expense recorded','Costs',Icons.inventory_2_outlined),
              ]),padding:const EdgeInsets.all(13)),
            ])),
        ]),
      ),
    );
  });
  Widget hero()=>split(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    eyebrow('BUILT FOR UAE PROJECT-BASED BUSINESSES',dark:true),const SizedBox(height:22),
    LayoutBuilder(builder:(context,c)=>Text.rich(TextSpan(
      text:'Run your business.\nNot your paperwork.',style:h(c.maxWidth>480?62:42,color:Colors.white),
      children:[TextSpan(text:'\nWith InfitBooks.',style:h(c.maxWidth>480?62:42,color:lime))]))),
    const SizedBox(height:24),
    Text('From projects to payments, manage quotations, site costs, professional invoices and customer balances in one connected workspace.',
      style:p(size:18,color:const Color(0xFFE1ECEA))),
    const SizedBox(height:28),
    Wrap(spacing:12,runSpacing:12,children:[
      cta('Start free trial',widget.onTrial,dark:true),
      cta('Explore features',()=>jump(features),dark:true,secondary:true),
    ]),
    const SizedBox(height:20),
    Wrap(spacing:18,runSpacing:8,children:[
      for(final label in ['No card required','No automatic charges'])
        Row(mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.check_circle_outline,color:lime,size:17),const SizedBox(width:7),
          Text(label,style:p(size:12,color:Colors.white)),
        ]),
    ]),
    const SizedBox(height:8),
    Text('Free access is subject to company approval.',style:p(size:12,color:const Color(0xFFB9CECA))),
  ]),heroVisual(),a:6,b:5,gap:46);
  Widget industries()=>Column(crossAxisAlignment:CrossAxisAlignment.center,children:[
    Text('Designed for the way UAE businesses work',style:h(20)),const SizedBox(height:22),
    Wrap(spacing:32,runSpacing:20,alignment:WrapAlignment.center,children:[
      for(final item in const [
        (Icons.architecture_outlined,'Interior fit-out'),(Icons.construction_outlined,'Contracting'),
        (Icons.apartment_outlined,'Construction'),(Icons.handyman_outlined,'Specialist trades')])
        Row(mainAxisSize:MainAxisSize.min,children:[
          Container(width:36,height:36,decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(10)),
            child:Icon(item.$1,color:green,size:21)),const SizedBox(width:9),Text(item.$2,style:h(15,weight:650))]),
    ]),
  ]);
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
        color:i==selected?midnight:Colors.white,borderRadius:BorderRadius.circular(12),child:InkWell(key:ValueKey('module-$i'),borderRadius:BorderRadius.circular(12),onTap:()=>setState(()=>selected=i),
          child:Padding(padding:const EdgeInsets.symmetric(vertical:15,horizontal:13),child:Row(children:[
            Icon(modules[i].$5,size:22,color:i==selected?lime:green),const SizedBox(width:10),
            Expanded(child:Text(modules[i].$1,style:TextStyle(color:i==selected?Colors.white:ink,fontWeight:i==selected?FontWeight.w700:FontWeight.w500,fontSize:14))),
            Icon(Icons.chevron_right,color:i==selected?lime:muted,size:18),
          ]))))),
    ]);
    final details=shell(AnimatedSwitcher(duration:const Duration(milliseconds:180),child:KeyedSubtree(key:ValueKey(selected),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(width:48,height:48,alignment:Alignment.centerLeft,child:Icon(m.$5,size:34,color:green)),const SizedBox(height:16),
      eyebrow(m.$1.toUpperCase()),const SizedBox(height:11),Text(m.$2,style:h(31)),const SizedBox(height:14),
      Text(m.$3,style:p()),const SizedBox(height:18),
      for(final item in m.$4)check(item),
      const SizedBox(height:17),Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:widget.onTrial,child:const Text('Try this in your free trial →'))),
    ]))),color:Colors.white,padding:const EdgeInsets.all(30));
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
  Widget tierCard({required bool complete})=>Container(
    padding:const EdgeInsets.all(26),decoration:BoxDecoration(
      color:complete?midnight:Colors.white,borderRadius:BorderRadius.circular(20),
      border:Border.all(color:complete?midnight:line)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      eyebrow(complete?'COMPLETE PLAN':'STANDARD PLAN',dark:complete),
      const SizedBox(height:15),
      Text(complete?ProposedPricing.completeLabel:ProposedPricing.standardLabel,
        style:h(44,color:complete?Colors.white:ink)),
      const SizedBox(height:6),
      Text('Per company / month · planned',style:p(size:13,color:complete?const Color(0xFFBBD0D4):muted)),
      const SizedBox(height:16),
      Text(complete?'For businesses preparing for live electronic invoicing.':'For managing projects, billing and collections in one place.',
        style:p(size:15,color:complete?Colors.white:ink)),
      const SizedBox(height:18),
      Divider(height:1,color:complete?const Color(0xFF42606B):line),const SizedBox(height:12),
      for(final item in (complete?const [
        'Everything in Standard','Live e-invoicing with a supported ASP, after onboarding','Invoice validation and status tracking',
      ]:const ['Quotations, projects and customers','Invoices, payments and expenses','Business reports and branded documents','E-invoicing practice mode']))
        check(item,dark:complete),
      if(complete)...[const SizedBox(height:10),Text('Subject to provider agreement and activation.',
        style:p(size:12,color:const Color(0xFFBBD0D4)))],
    ]),
  );
  Widget plan()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    LayoutBuilder(builder:(context,c)=>c.maxWidth>=700?IntrinsicHeight(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Expanded(child:tierCard(complete:false)),const SizedBox(width:20),Expanded(child:tierCard(complete:true)),
    ])):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      tierCard(complete:false),const SizedBox(height:15),tierCard(complete:true),
    ])),
    const SizedBox(height:20),
    shell(split(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Free trial',style:h(32)),const SizedBox(height:8),
      Text('Try the workspace with no card required and no automatic charges.',style:p(size:15)),
      const SizedBox(height:8),
      if(DateTime.now().toUtc().add(const Duration(hours:4)).isBefore(DateTime.utc(2027,1,11)))
        Text('Launch offer: approved companies get free access through 10 January 2027 (UAE time).',style:p(size:13,color:forest))
      else Text('Newly approved companies receive 14 days free.',style:p(size:13,color:forest)),
    ]),Align(alignment:Alignment.centerRight,child:cta('Start free trial',widget.onTrial)),gap:20,a:3,b:1),
      color:mint,border:mint,padding:const EdgeInsets.all(24)),
    const SizedBox(height:15),
    if(widget.onPlans!=null)Align(alignment:Alignment.centerRight,child:OutlinedButton.icon(
      onPressed:widget.onPlans,icon:const Icon(Icons.arrow_forward),label:const Text('View subscription plans'))),
    Text('Approved trial access only. Paid subscriptions are not active. Planned prices are VAT inclusive where applicable. Complete plan document allowance and provider fees are not finalized.',style:p(size:12)),
  ]);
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
    return Theme(data:theme,child:Scaffold(backgroundColor:cream,
      body:SafeArea(child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        band(nav(),color:Colors.white,vertical:16),
        band(hero(),key:const ValueKey('marketing-hero-v2'),gradient:const LinearGradient(
          colors:[midnight,navy,Color(0xFF20594F)],begin:Alignment.topLeft,end:Alignment.bottomRight),vertical:66),
        band(industries(),color:mint,vertical:33),
        band(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          section('WHY INFITBOOKS','Make every working day easier.','Spend more time running your business and less time sorting paperwork.'),
          const SizedBox(height:26),benefits(),
        ]),key:solutions,color:cream),
        band(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          section('PRODUCT','From the first quote to the final payment.','Explore the tools that connect your projects, customers and finances.'),
          const SizedBox(height:32),moduleSection(),
        ]),key:features,color:const Color(0xFFEAF1EF)),
        band(eSection(),key:einvoice,color:Colors.white),
        band(onboarding(),color:mint,vertical:50),
        band(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          section('PRICING','Start free. Choose what fits.','Simple plans for project-based businesses. Paid subscriptions are planned for after commercial activation.'),
          const SizedBox(height:30),plan(),
        ]),key:pricing,color:cream),
        band(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          section('QUESTIONS','Frequently asked questions.','Understand the product, trial and electronic invoicing before getting started.'),
          const SizedBox(height:20),questions(),
        ]),key:faq,color:Colors.white,vertical:60),
        band(split(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Your next project starts here.',style:h(42,color:Colors.white)),
          const SizedBox(height:12),Text('Give your business a clearer way to manage work, invoices and collections.',style:p(color:const Color(0xFFD4E5D9))),
        ]),Align(alignment:Alignment.centerRight,child:cta('Start free trial',widget.onTrial,dark:true)),gap:28,a:3,b:1),
          gradient:const LinearGradient(colors:[midnight,navy]),vertical:55),
        band(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const InfitWordmark(size:24),const SizedBox(height:12),
          Text('Project-based business management. From projects to payments.',style:p(size:13)),
          const SizedBox(height:10),
          Text('Prelaunch website. No payments are collected. Trial registration and live e-invoicing require separate approved environments. Commercial naming and launch remain subject to clearance.',style:p(size:11)),
          Wrap(spacing:8,children:[
            TextButton(onPressed:()=>MarketingPolicies.show(context,'Privacy information',MarketingPolicies.privacy),child:const Text('Privacy')),
            TextButton(onPressed:()=>MarketingPolicies.show(context,'Trial terms',MarketingPolicies.terms),child:const Text('Terms')),
            TextButton(onPressed:()=>MarketingPolicies.show(context,'Support',MarketingPolicies.contact),child:const Text('Support')),
          ]),
        ]),color:Colors.white,vertical:30),
      ]))),
    ));
  }
}

