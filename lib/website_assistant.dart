import 'package:flutter/material.dart';

/// Public knowledge only; this module has no backend, credentials or ERP imports.
const publicPlanTerms='No payment or card required. Approved trial access only. Planned Standard subscription: AED 399 per company/month, VAT inclusive where applicable. ASP fees separate; billing is not active.';
const publicTrialTerms='Trial access requires a verified account and administrator approval. The trial duration is confirmed on activation. Hosted registration is not open on this prelaunch website; no payment or card is collected.';
class WebsiteHelpTopic{
  const WebsiteHelpTopic(this.question,this.keywords,this.answer,this.destination,this.action);
  final String question,answer,destination,action;
  final List<String> keywords;
}
const websiteHelpTopics=<WebsiteHelpTopic>[
  WebsiteHelpTopic('What is InfitBooks?',['what is infit','what does','overview','erp','software','how it works','features'],
    'InfitBooks connects estimation, quotations, project records, invoices, expenses, payments and reports for project-based businesses. It is designed to organize work from the first enquiry to the final payment.','features','Explore features'),
  WebsiteHelpTopic('Who is it for?',['who','industry','industries','fit-out','fitout','contracting','contractor','construction','gypsum','interior','suitable'],
    'InfitBooks is designed for interior fit-out, construction, contracting and specialist trades. If your business estimates work, manages projects and bills clients in stages, explore the available modules to see whether they meet your needs.','solutions','See solutions'),
  WebsiteHelpTopic('How much does it cost?',['price','pricing','cost','subscription','plan','monthly','399','aed','fee','charge','payment card'],
    publicPlanTerms,'pricing','View pricing'),
  WebsiteHelpTopic('How do I start a free trial?',['trial','sign up','signup','register','registration','activate','approval','account','get started'],
    publicTrialTerms,'trial','Start free trial'),
  WebsiteHelpTopic('Does the trial charge me automatically?',['automatic charge','automatically charge','card','auto renew','renewal','cancel subscription'],
    'No automatic trial charge is enabled. Paid subscription billing is not active. Future commercial subscription and cancellation terms must be confirmed before subscribing.','pricing','View pricing'),
  WebsiteHelpTopic('Can I use my own logo and PDF designs?',['logo','branding','brand','letterhead','pdf design','template','format','numbering'],
    'Company profiles, logos, numbering and customizable document layouts are supported. Check your preferred design during the trial and review an exported sample before issuing documents.','features','Explore features'),
  WebsiteHelpTopic('How does estimation and BOQ work?',['estimate','estimation','boq','markup','quantity','selling rate','profit','costing'],
    'Build itemized estimates using work descriptions, quantities, units, material, labour and other unit costs. Review the proposed selling rate and estimated margin, then prepare a quotation draft. Estimated profit is not actual accounting profit.','features','Explore features'),
  WebsiteHelpTopic('Can I create quotations and variations?',['quotation','quote','variation','revise','revision','lpo','approval'],
    'Prepare itemized quotations, retain revision history, record approval and track variations and LPOs within projects. Approved or billed documents can have revision restrictions.','features','Explore features'),
  WebsiteHelpTopic('Can I manage projects and drawings?',['project','drawing','document','customer','client','site'],
    'Keep project and customer information, drawings and related commercial documents together. Follow the project from estimation and quotation to billing and collection.','features','Explore features'),
  WebsiteHelpTopic('Can I create percentage tax invoices?',['invoice','invoices','tax invoice','vat','billing','advance','progress','credit note'],
    'Create invoices from quotations or supported manual billing workflows, including advance and percentage claims. Review VAT and the earlier billing history. Invoice preparation alone does not establish tax compliance.','features','Explore features'),
  WebsiteHelpTopic('Does InfitBooks support UAE e-invoicing?',['e-invoice','einvoice','e invoic','electronic invoic','peppol','fta','wafeq','asp','accredited','provider'],
    'InfitBooks supports e-invoice preparation; sandbox validation and production acceptance are in progress. It is not an accredited service provider. Live exchange requires a supported accredited provider, onboarding and approved production access. Provider fees are separate. A PDF alone is not an e-invoice.','einvoice','Read e-invoicing guide'),
  WebsiteHelpTopic('Can I track payments and unpaid invoices?',['payment','receipt','receivable','balance','unpaid','outstanding','statement','soa'],
    'Record payments and allocate them to the correct invoices. Review remaining balances, outstanding invoices by customer or project and available customer statements and receipt vouchers.','features','Explore features'),
  WebsiteHelpTopic('Can I track expenses and export reports?',['expense','expenses','material','purchase','excel','export','report','reports','analytics'],
    'Record project material costs and administrative expenses, review financial reports and export supported expense records to Excel. Try the reporting and exports with your own test workflow before subscribing.','features','Explore features'),
  WebsiteHelpTopic('How is my data protected?',['secure','security','privacy','protected','data safe','backup','encryption','password','access control'],
    'InfitBooks uses authenticated company workspaces and company-scoped access controls. Security and recovery acceptance remain launch requirements; no guarantee of zero incidents is made. This public assistant cannot read company records. Do not enter credentials or confidential business data here.','faq','Read FAQ'),
  WebsiteHelpTopic('Can I import existing data or connect other software?',['import','migration','migrate','integration','integrate','existing data','quickbooks','tally','wafeq accounting','api'],
    'General accounting-system migration and third-party integrations are not promised by the current public plan. Confirm your exact import or integration requirements with the InfitBooks team before subscribing. The website describes supported e-invoicing preparation separately.','faq','Read FAQ'),
  WebsiteHelpTopic('Where do I log in?',['log in','login','sign in','signin','access account'],
    'Use Log in on the website when your approved account and environment are available. Hosted customer access remains gated during prelaunch.','login','Log in'),
  WebsiteHelpTopic('Can I get help before subscribing?',['help','support','contact','demo','training','onboarding','question','language','mobile','device','windows'],
    'Use this assistant and the product sections to explore the features and trial process. The ERP includes a built-in guide in development. A public support contact channel and final device or service commitments are not yet published. Confirm any requirement that matters to your business before subscribing.','faq','Read FAQ'),
];
const websiteUnknownAnswer='I don’t have a verified answer to that yet. You can explore the FAQ or ask a more specific question about features, pricing, trial access, security or e-invoicing. If your decision depends on an unsupported question, confirm it with the InfitBooks team before subscribing. Please do not share passwords or confidential business details.';

WebsiteHelpTopic? findWebsiteHelp(String question){
  final q=question.toLowerCase().trim();
  if(q.isEmpty)return null;
  for(final topic in websiteHelpTopics){
    if(topic.question.toLowerCase()==q)return topic;
  }
  // Prioritize explicit financial and access questions over feature words.
  if(RegExp(r'automatic(?:ally)? charge|auto.?renew|cancel subscription|credit card|debit card').hasMatch(q))return websiteHelpTopics[4];
  if(RegExp(r'\b(price|pricing|subscription|monthly|399|fees?|charges?)\b|how much|\bcost of\b').hasMatch(q))return websiteHelpTopics[2];
  if(RegExp(r'\be[- ]?invoic|\belectronic invoic|\bpeppol\b|\basp\b|\bfta\b|\bwafeq\b').hasMatch(q))return websiteHelpTopics[10];
  if(RegExp(r'\b(log ?in|sign ?in)\b').hasMatch(q))return websiteHelpTopics[15];
  if(RegExp(r'\b(free trial|sign ?up|register|registration)\b').hasMatch(q))return websiteHelpTopics[3];
  WebsiteHelpTopic? best;
  var score=0;
  for(final topic in websiteHelpTopics){
    var total=0;
    for(final word in topic.keywords){
      if(RegExp('(^|[^a-z0-9])${RegExp.escape(word)}[a-z0-9]*').hasMatch(q)){
        total+=word.contains(' ')||word.contains('-')?6:word.length>=7?3:2;
      }
    }
    if(total>score){score=total;best=topic;}
  }
  return best;
}
Future<String?> showWebsiteAssistant(BuildContext context)=>showDialog<String>(
  context:context,builder:(_)=>const Dialog(alignment:Alignment.centerRight,insetPadding:EdgeInsets.all(12),child:WebsiteAssistantPanel()),
);
class WebsiteAssistantPanel extends StatefulWidget{
  const WebsiteAssistantPanel({super.key});
  @override
  State<WebsiteAssistantPanel> createState()=>_WebsiteAssistantPanelState();
}
class _WebsiteAssistantPanelState extends State<WebsiteAssistantPanel>{
  final input=TextEditingController(),scroll=ScrollController();
  final messages=<(bool,String,WebsiteHelpTopic?)>[];
  bool showTopics=false;
  @override
  void dispose(){input.dispose();scroll.dispose();super.dispose();}
  void ask(String question){
    final q=question.trim();
    if(q.isEmpty||q.length>500)return;
    final answer=findWebsiteHelp(q);
    setState((){
      if(messages.length>=40)messages.removeRange(0,2);
      messages.add((true,q,null));
      messages.add((false,answer?.answer??websiteUnknownAnswer,answer));
      showTopics=false;
      input.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&scroll.hasClients)scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }
  @override
  Widget build(BuildContext context){
    final theme=Theme.of(context),scheme=theme.colorScheme;
    return SizedBox(width:420,height:640,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.all(14),child:Row(children:[
        CircleAvatar(backgroundColor:scheme.primary,foregroundColor:scheme.onPrimary,child:const Icon(Icons.support_agent)),
        const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Infit Assistant',style:theme.textTheme.titleLarge),
          const Text('Product and trial guide'),
        ])),
        IconButton(tooltip:'Close website assistant',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close)),
      ])),
      const Divider(height:1),
      Expanded(child:ListView(controller:scroll,padding:const EdgeInsets.all(14),children:[
        Text('Welcome to InfitBooks!',style:theme.textTheme.titleLarge),
        const SizedBox(height:8),
        const Text('Ask about our software before you get started. I use public product guidance, not private company data.'),
        const SizedBox(height:12),
        Wrap(spacing:6,runSpacing:6,children:[
          for(final i in (showTopics?List<int>.generate(websiteHelpTopics.length,(i)=>i):[0,2,3,10]))
            ActionChip(label:Text(websiteHelpTopics[i].question),onPressed:()=>ask(websiteHelpTopics[i].question)),
          ActionChip(label:Text(showTopics?'Show fewer topics':'More questions'),onPressed:()=>setState(()=>showTopics=!showTopics)),
        ]),
        const SizedBox(height:12),
        for(final m in messages)Align(alignment:m.$1?Alignment.centerRight:Alignment.centerLeft,child:Container(
          constraints:const BoxConstraints(maxWidth:340),margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(color:m.$1?scheme.primary:scheme.surfaceContainer,borderRadius:BorderRadius.circular(12)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            SelectableText(m.$2,style:TextStyle(color:m.$1?scheme.onPrimary:scheme.onSurface)),
            if(m.$3!=null)TextButton(onPressed:()=>Navigator.pop(context,m.$3!.destination),child:Text(m.$3!.action)),
            if(!m.$1&&m.$3==null)TextButton(onPressed:()=>Navigator.pop(context,'faq'),child:const Text('Read FAQ')),
          ]),
        )),
      ])),
      const Divider(height:1),
      Padding(padding:const EdgeInsets.all(10),child:Row(children:[
        Expanded(child:TextField(controller:input,maxLength:500,onSubmitted:ask,decoration:const InputDecoration(hintText:'Ask about InfitBooks…',counterText:''))),
        IconButton(tooltip:'Send website question',onPressed:()=>ask(input.text),icon:const Icon(Icons.send_outlined)),
      ])),
    ]));
  }
}
