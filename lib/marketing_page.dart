import 'package:flutter/material.dart';
import 'demo_data.dart';
import 'infit_brand.dart';

/// Standalone public preview: all interactions use fictional, in-memory data.
/// No authentication, account collection, payments or provider requests.
class MarketingPage extends StatefulWidget {
  const MarketingPage({super.key,required this.openWorkspace});
  final VoidCallback openWorkspace;
  @override
  State<MarketingPage> createState()=>_MarketingPageState();
}

class _MarketingPageState extends State<MarketingPage>{
  static const forest=InfitBrand.forest,green=InfitBrand.green,lime=InfitBrand.lime,
    paper=InfitBrand.paper,ink=InfitBrand.ink,muted=InfitBrand.muted,line=InfitBrand.line;
  final features=GlobalKey(),guide=GlobalKey(),pricing=GlobalKey(),faq=GlobalKey();
  final data=DemoData();
  int preview=0,stage=0;
  final stages=const [
    ('Quotation','Turn a detailed scope of work into a professional quotation, with revisions and approval history.',Icons.description_outlined),
    ('Project & LPO','Keep approved work, drawings, variations and project progress together.',Icons.folder_open_outlined),
    ('Invoice','Create advance and progress billing, and keep issued documents connected to the project.',Icons.receipt_long_outlined),
    ('Payment','Record receipts and see precisely what remains outstanding.',Icons.account_balance_wallet_outlined),
  ];
  void jump(GlobalKey key){
    final target=key.currentContext;
    if(target!=null)Scrollable.ensureVisible(target,duration:const Duration(milliseconds:450),curve:Curves.easeOutCubic);
  }
  void availability(String title)=>showDialog<void>(context:context,builder:(context)=>AlertDialog(
    title:Text(title),
    content:const Text('InfitBooks is in prelaunch review. Online account registration, trial activation and paid subscriptions are not available on this preview. No personal details or payments are collected.'),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Close'))],
  ));
  TextStyle headline(double size,{Color color=ink})=>TextStyle(fontSize:size,height:1.06,
    fontWeight:FontWeight.w900,letterSpacing:-size*.035,color:color);
  Widget button(String label,VoidCallback action,{bool light=false,IconData? icon})=>FilledButton(
    style:FilledButton.styleFrom(backgroundColor:light?lime:forest,foregroundColor:light?forest:Colors.white,
      padding:const EdgeInsets.symmetric(horizontal:20,vertical:17),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10))),
    onPressed:action,child:Row(mainAxisSize:MainAxisSize.min,children:[Text(label),if(icon!=null)...[const SizedBox(width:10),Icon(icon,size:18)]]));
  Widget outline(String label,VoidCallback action,{bool dark=false})=>OutlinedButton(
    style:OutlinedButton.styleFrom(foregroundColor:dark?Colors.white:forest,side:BorderSide(color:dark?const Color(0xFF66877A):line),
      padding:const EdgeInsets.symmetric(horizontal:20,vertical:17),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10))),
    onPressed:action,child:Text(label));
  Widget eyebrow(String label,{bool dark=false})=>Text(label,style:TextStyle(color:dark?lime:green,fontSize:12,
    fontWeight:FontWeight.w900,letterSpacing:1.6));
  Widget section(String label,String title,String body,{bool dark=false})=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    eyebrow(label,dark:dark),const SizedBox(height:12),
    Text(title,style:headline(36,color:dark?Colors.white:ink)),
    const SizedBox(height:12),Text(body,style:TextStyle(color:dark?const Color(0xFFCADAD2):muted,fontSize:16,height:1.55)),
  ]);
  Widget panel(Widget child,{Color color=Colors.white,EdgeInsetsGeometry padding=const EdgeInsets.all(22),double radius=22})=>Container(
    padding:padding,decoration:BoxDecoration(color:color,borderRadius:BorderRadius.circular(radius),border:Border.all(color:color==forest?forest:line)),child:child);
  Widget responsive(Widget left,Widget right,{double threshold=760,int leftFlex=1,int rightFlex=1,double gap=24})=>LayoutBuilder(builder:(context,c)=>
    c.maxWidth>=threshold?Row(crossAxisAlignment:CrossAxisAlignment.center,children:[
      Expanded(flex:leftFlex,child:left),SizedBox(width:gap),Expanded(flex:rightFlex,child:right),
    ]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[left,SizedBox(height:gap),right]));
  Widget nav()=>LayoutBuilder(builder:(context,c){
    final wide=c.maxWidth>=850;
    final links=Wrap(spacing:6,runSpacing:2,children:[
      TextButton(onPressed:()=>jump(features),child:const Text('Features')),
      TextButton(onPressed:()=>jump(guide),child:const Text('How it works')),
      TextButton(onPressed:()=>jump(pricing),child:const Text('Pricing')),
      TextButton(onPressed:()=>jump(faq),child:const Text('FAQ')),
    ]);
    final top=Row(children:[
      const InfitWordmark(size:24),const Spacer(),
      if(wide)...[links,const SizedBox(width:18)],
      TextButton(onPressed:()=>availability('Customer login'),child:const Text('Login')),
      if(wide)button('Request access',()=>availability('Request trial access'),icon:Icons.arrow_outward),
    ]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[top,if(!wide)links]);
  });
  Widget metric(String label,String value,{bool accent=false})=>Container(
    padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:accent?const Color(0xFFE6F4D9):paper,borderRadius:BorderRadius.circular(12)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:const TextStyle(color:muted,fontSize:12)),const SizedBox(height:7),
      FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text(value,style:headline(23))),
    ]));
  Widget previewRow(String title,String subtitle,String value,{IconData icon=Icons.description_outlined})=>Padding(
    padding:const EdgeInsets.symmetric(vertical:9),child:Row(children:[
      Container(width:32,height:32,decoration:BoxDecoration(color:paper,borderRadius:BorderRadius.circular(9)),child:Icon(icon,size:17,color:green)),
      const SizedBox(width:9),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:12),maxLines:2,overflow:TextOverflow.ellipsis),
        Text(subtitle,style:const TextStyle(color:muted,fontSize:11),maxLines:1,overflow:TextOverflow.ellipsis),
      ])),const SizedBox(width:8),Flexible(child:Text(value,textAlign:TextAlign.end,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700))),
    ]));
  Widget previewContent(){
    if(preview==1)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      metric('Approved contract incl. VAT',aed(data.contract()),accent:true),const SizedBox(height:9),
      for(final job in data.jobs) ...[
        previewRow(job.name,job.status.label,'${job.progress}%',icon:Icons.folder_outlined),
        LinearProgressIndicator(value:job.progress/100,minHeight:5,color:green,backgroundColor:line,borderRadius:BorderRadius.circular(8)),
      ],
    ]);
    if(preview==2)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      metric('Total issued tax invoices',aed(data.billed()),accent:true),const SizedBox(height:8),
      for(final d in data.docs.where((d)=>d.kind==DocKind.taxInvoice))previewRow(d.title,d.id,aed(d.total)),
    ]);
    if(preview==3)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      metric('Received payments',aed(data.received()),accent:true),const SizedBox(height:8),
      metric('Outstanding issued invoices',aed(data.outstanding())),
      for(final r in data.receipts)previewRow(r.id,r.method,aed(r.amount),icon:Icons.account_balance_wallet_outlined),
    ]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[Expanded(child:metric('Approved contract',aed(data.contract()),accent:true)),const SizedBox(width:8),
        Expanded(child:metric('Outstanding',aed(data.outstanding())))]),
      const SizedBox(height:14),
      const Text('Project activity',style:TextStyle(fontSize:13,fontWeight:FontWeight.w900)),
      for(final j in data.jobs)previewRow(j.name,j.status.label,'${j.progress}%',icon:Icons.folder_outlined),
      const SizedBox(height:4),const Divider(height:1),const SizedBox(height:9),
      Row(children:[const Icon(Icons.check_circle_outline,color:green,size:16),const SizedBox(width:6),
        Expanded(child:Text('${data.jobs.length} sample projects · All amounts illustrative',style:const TextStyle(fontSize:11,color:muted)))]),
    ]);
  }
  Widget productPreview()=>Container(
    decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(22),border:Border.all(color:line),
      boxShadow:const [BoxShadow(color:Color(0x24102D27),blurRadius:32,offset:Offset(0,14))]),
    padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[for(final color in const [Color(0xFFE4B9AD),Color(0xFFE8D4A3),Color(0xFF9FCE99)])
        Padding(padding:const EdgeInsets.only(right:5),child:CircleAvatar(radius:4,backgroundColor:color)),
        const Spacer(),const Text('FICTIONAL WORKSPACE',style:TextStyle(fontSize:9,color:muted,fontWeight:FontWeight.w700,letterSpacing:.7))]),
      const SizedBox(height:13),const Divider(height:1),const SizedBox(height:12),
      const InfitWordmark(size:17),const SizedBox(height:14),
      Wrap(spacing:5,runSpacing:5,children:[
        for(var i=0;i<4;i++)ChoiceChip(key:ValueKey('preview-$i'),label:Text(const ['Overview','Projects','Billing','Payments'][i]),
          selected:preview==i,onSelected:(_)=>setState(()=>preview=i),showCheckmark:false,labelStyle:const TextStyle(fontSize:11),
          selectedColor:lime,backgroundColor:paper,side:BorderSide.none,padding:const EdgeInsets.symmetric(horizontal:1)),
      ]),
      const SizedBox(height:14),
      AnimatedSwitcher(duration:const Duration(milliseconds:200),child:KeyedSubtree(key:ValueKey(preview),child:previewContent())),
      const SizedBox(height:13),outline('Explore sample workspace',widget.openWorkspace),
    ]));
  Widget hero()=>Container(
    padding:const EdgeInsets.all(24),decoration:BoxDecoration(color:forest,borderRadius:BorderRadius.circular(28)),
    child:responsive(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),decoration:BoxDecoration(color:const Color(0xFF26483C),borderRadius:BorderRadius.circular(30)),
        child:const Text('MADE FOR FIT-OUT & CONTRACTING',style:TextStyle(fontSize:10,color:lime,fontWeight:FontWeight.w900,letterSpacing:1.1))),
      const SizedBox(height:23),
      LayoutBuilder(builder:(context,c)=>Text.rich(TextSpan(style:headline(c.maxWidth>440?54:39,color:Colors.white),
        text:'From projects\n',children:const [TextSpan(text:'to payments.',style:TextStyle(color:lime))]))),
      const SizedBox(height:18),
      const Text('One organized workspace for quotations, project delivery, invoicing and financial control. Built for the way contractors work.',style:TextStyle(color:Color(0xFFD5E4DB),fontSize:17,height:1.55)),
      const SizedBox(height:24),
      Wrap(spacing:10,runSpacing:10,children:[
        button('Try interactive demo',widget.openWorkspace,light:true,icon:Icons.arrow_forward),
        outline('View pricing',()=>jump(pricing),dark:true),
      ]),
      const SizedBox(height:16),
      const Text('Free preview · No signup or payment required',style:TextStyle(color:Color(0xFFBBD2C4),fontSize:12)),
    ]),productPreview(),threshold:820,leftFlex:5,rightFlex:5,gap:30));
  Widget featuresGrid()=>LayoutBuilder(builder:(context,c){
    final cols=c.maxWidth>=900?3:c.maxWidth>=570?2:1;
    final w=(c.maxWidth-14*(cols-1))/cols;
    return Wrap(spacing:14,runSpacing:14,children:[
      for(final item in const [
        (Icons.description_outlined,'Win the work','Prepare estimates, professional quotations, revisions and variations.'),
        (Icons.folder_open_outlined,'Keep projects organized','Track project details, LPOs and drawings in one place.'),
        (Icons.receipt_long_outlined,'Bill with confidence','Create staged invoices, tax invoices and professional PDF documents.'),
        (Icons.account_balance_wallet_outlined,'Stay on top of cash','Record received payments and review outstanding customer balances.'),
        (Icons.inventory_2_outlined,'Know your costs','Track material costs and administrative expenses.'),
        (Icons.bar_chart_outlined,'See the bigger picture','Review financial reports and project performance.'),
      ]) SizedBox(width:w,child:panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Container(width:46,height:46,decoration:BoxDecoration(color:const Color(0xFFE6F4D9),borderRadius:BorderRadius.circular(13)),
          child:Icon(item.$1,color:forest,size:24)),
        const SizedBox(height:19),Text(item.$2,style:headline(21)),const SizedBox(height:9),
        Text(item.$3,style:const TextStyle(color:muted,fontSize:15,height:1.5)),
      ]))),
    ]);
  });
  Widget tour()=>panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Wrap(spacing:8,runSpacing:8,children:[
      for(var i=0;i<stages.length;i++)ChoiceChip(label:Text('${i+1}. ${stages[i].$1}'),selected:stage==i,
        onSelected:(_)=>setState(()=>stage=i),showCheckmark:false,selectedColor:lime,backgroundColor:paper),
    ]),
    const SizedBox(height:24),
    responsive(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      eyebrow('STEP 0${stage+1} / 04'),const SizedBox(height:10),
      Icon(stages[stage].$3,color:green,size:34),const SizedBox(height:10),
      Text(stages[stage].$1,style:headline(29)),const SizedBox(height:12),
      Text(stages[stage].$2,style:const TextStyle(color:muted,fontSize:16,height:1.5)),
      const SizedBox(height:22),
      Wrap(spacing:8,runSpacing:8,children:[
        if(stage>0)outline('Previous',()=>setState(()=>stage--)),
        button(stage<3?'Next step':'Explore full demo',stage<3?()=>setState(()=>stage++):widget.openWorkspace,icon:Icons.arrow_forward),
      ]),
    ]),panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('VILLA CEILING WORKS · SAMPLE',style:TextStyle(fontWeight:FontWeight.w700,color:muted,fontSize:11)),
      const SizedBox(height:15),
      metric(switch(stage){0=>'Approved sample contract',1=>'Sample project progress',2=>'Issued sample tax invoices',_=>'Sample outstanding balance'},
        switch(stage){0=>aed(data.contract('PRJ-001')),1=>'65%',2=>aed(data.billed('PRJ-001')),_=>aed(data.outstanding('PRJ-001'))},accent:true),
      const SizedBox(height:12),
      if(stage==1)...[
        const LinearProgressIndicator(value:.65,minHeight:7,color:green,backgroundColor:line,borderRadius:BorderRadius.all(Radius.circular(8))),
        const SizedBox(height:12),const Text('LPO-DEMO-001 · Sample progress'),
      ]else if(stage==0)...[
        for(final d in data.documents('PRJ-001').where((d)=>d.approved))previewRow(d.id,d.title,aed(d.total)),
      ]else if(stage==2)...[
        for(final d in data.documents('PRJ-001').where((d)=>d.kind==DocKind.taxInvoice))previewRow(d.id,d.title,aed(d.total)),
      ]else ...[
        previewRow('Payments received','Sample receipts',aed(data.received('PRJ-001')),icon:Icons.check_circle_outline),
        previewRow('Balance remaining','Issued invoices',aed(data.outstanding('PRJ-001')),icon:Icons.receipt_outlined),
      ],
    ]),color:paper),gap:30),
  ]));
  Widget priceCard()=>panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    eyebrow('BUSINESS PLAN'),const SizedBox(height:14),
    Text('AED 399',style:headline(46)),const Text('per company / month',style:TextStyle(color:muted,fontSize:16)),
    const SizedBox(height:12),const Text('VAT inclusive where applicable. ASP fees separate.',style:TextStyle(color:muted,fontSize:13)),
    const Divider(height:36),
    for(final feature in const ['Project and customer management','Estimations, quotations and billing','Payments, material expenses and reports','Custom document branding and PDF exports'])
      Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[const Icon(Icons.check_circle,color:green,size:18),const SizedBox(width:10),Expanded(child:Text(feature))])),
    const SizedBox(height:20),button('Request trial access',()=>availability('Request trial access'),icon:Icons.arrow_forward),
    const SizedBox(height:10),const Text('Planned launch price. No payment is collected in this preview.',style:TextStyle(fontSize:12,color:muted)),
  ]));
  Widget questions()=>panel(Column(children:[
    for(final q in const [
      ('Who is InfitBooks designed for?','Interior fit-out, gypsum, construction and project-based contracting businesses.'),
      ('Can I see the software before signing up?','Yes. Open the interactive sample workspace and explore fictional project records. The preview does not connect to live business data.'),
      ('Does it replace my accounting system?','InfitBooks focuses on project-based billing, expenses, payments and reporting. Assess your complete accounting and statutory requirements before replacing an existing system.'),
      ('Is e-invoicing included?','E-invoicing is being prepared with a separate ASP connection. Provider charges and live availability depend on the approved integration and commercial readiness.'),
      ('Can I subscribe today?','Not yet. Registration, trial activation and paid subscriptions will be available only after launch acceptance.'),
    ]) ExpansionTile(tilePadding:EdgeInsets.zero,childrenPadding:const EdgeInsets.only(bottom:15),title:Text(q.$1,style:const TextStyle(fontWeight:FontWeight.w700)),
      children:[Align(alignment:Alignment.centerLeft,child:Text(q.$2,style:const TextStyle(color:muted,height:1.5)))]),
  ]));
  @override
  Widget build(BuildContext context){
    final theme=Theme.of(context);
    return Theme(data:theme.copyWith(colorScheme:ColorScheme.fromSeed(seedColor:forest,primary:forest,secondary:green),
      textTheme:theme.textTheme.apply(bodyColor:ink,displayColor:ink)),child:Scaffold(
      backgroundColor:paper,
      body:SafeArea(child:SingleChildScrollView(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1260),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          nav(),const SizedBox(height:18),hero(),const SizedBox(height:22),
          panel(Wrap(alignment:WrapAlignment.spaceAround,spacing:28,runSpacing:14,children:[
            for(final item in const [(Icons.layers_outlined,'Project-first workflow'),(Icons.lock_outline,'Company-specific access'),(Icons.description_outlined,'Professional documents'),(Icons.devices_outlined,'One workspace')])
              Row(mainAxisSize:MainAxisSize.min,children:[Icon(item.$1,size:20,color:green),const SizedBox(width:8),Text(item.$2,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:13))]),
          ]),padding:const EdgeInsets.all(18)),
          const SizedBox(height:55),
          KeyedSubtree(key:features,child:section('01 / WORKSPACE','Less paperwork. More progress.','All the essential tools for managing a project-based business — organized around your daily work.')),
          const SizedBox(height:22),featuresGrid(),
          const SizedBox(height:55),
          KeyedSubtree(key:guide,child:section('02 / INTERACTIVE TOUR','Follow the money, from start to finish.','Choose a step to explore a fictional project, from its quotation to its final payment.')),
          const SizedBox(height:22),tour(),
          const SizedBox(height:55),
          KeyedSubtree(key:pricing,child:responsive(section('03 / SIMPLE PRICING','One plan. One connected business.','A straightforward monthly plan designed for growing fit-out and contracting companies. Planned commercial launch pricing.'),priceCard(),gap:30)),
          const SizedBox(height:55),
          KeyedSubtree(key:faq,child:section('04 / QUESTIONS','Good to know.','A few things to know before exploring the product.')),
          const SizedBox(height:22),questions(),const SizedBox(height:36),
          panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const InfitWordmark(dark:true,size:30),const SizedBox(height:18),
            Text('Your next project starts here.',style:headline(36,color:Colors.white)),const SizedBox(height:12),
            const Text('Explore InfitBooks with fictional data and discover a more organized way to work.',style:TextStyle(color:Color(0xFFD5E4DB),fontSize:16)),
            const SizedBox(height:20),button('Open the demo',widget.openWorkspace,light:true,icon:Icons.arrow_forward),
          ]),color:forest,padding:const EdgeInsets.all(28)),
          const SizedBox(height:24),
          const InfitWordmark(size:21),const SizedBox(height:12),
          const Text('From projects to payments.',style:TextStyle(fontWeight:FontWeight.w700)),
          const SizedBox(height:8),
          const Text('Prelaunch product preview. Fictional demonstration only. Live e-invoicing and subscriptions are disabled. Commercial naming and release remain subject to clearance. Do not enter real business information.',style:TextStyle(color:muted,fontSize:12,height:1.5)),
          const SizedBox(height:12),
        ])))))),
    ));
  }
}
