import 'package:flutter/material.dart';

/// Product help only. No customer records, network requests, or write actions.
class HelpTopic {
  const HelpTopic(this.title,this.module,this.keywords,this.answer);
  final String title,module,answer;
  final List<String> keywords;
}
const infitHelpTopics=<HelpTopic>[
  HelpTopic('Company setup','settings',['company','profile','logo','branding','letterhead','design','trn','tin','settings','address','numbering'],
    'Open Settings and complete your company profile, tax registration and contact details. Upload your company logo and save it. Use Document designer to choose and save a layout when available. Review a sample PDF before issuing documents. Existing issued tax invoices retain their saved details.'),
  HelpTopic('Add a customer','customers',['customer','client','buyer','contact'],
    'Open Customers, add a customer, and enter their legal name, address and contact details. Add their verified tax registration and structured address if needed for e-invoicing. Save before creating a project.'),
  HelpTopic('Create a project','projects',['project','drawing','documents','site'],
    'Open Projects and create a project for your customer. Open its project card to manage drawings, estimates, quotations, invoices and related records.'),
  HelpTopic('Estimation and BOQ','projects',['estimate','estimation','boq','markup','margin','cost','selling rate','profit'],
    'Open Projects, choose your project and open Estimation & BOQ. Enter a subject, markup, description, quantity, unit and costs per unit. Blank optional costs count as zero. Review the cost and proposed selling amount; markup is a percentage of cost, not margin. Save and review a quotation draft if needed.'),
  HelpTopic('Create or revise a quotation','projects',['quote','quotation','revise','revision','variation','discount','lpo'],
    'Open Projects, choose a project and open Quotations. Add descriptions, quantities, units and rates, review the total and save. Use the revision action to revise an eligible quotation; approved or billed quotations may have restrictions. Review the PDF before sending it. Record the customer’s approval or LPO when applicable.'),
  HelpTopic('Create an invoice','projects',['invoice','tax invoice','advance','percentage','billing','progress','vat'],
    'Open the project and its invoice or tax invoice section. Choose the available billing method, such as an approved quotation, percentage billing or manual invoice. Check the amount, VAT and billing history before saving or issuing. Never create a duplicate payment claim.'),
  HelpTopic('Electronic invoicing','einvoicing',['e-invoice','einvoice','e invoic','electronic invoic','wafeq','asp','peppol','0235'],
    'Open E-Invoicing, select the saved eligible invoice and review the seller, buyer, billing stage and payment terms. Complete verified company and customer details in their profiles. Recheck the saved invoice after changes. A prepared local draft is not a transmitted invoice; live sending requires approved provider and identity checks. If preparation fails, contact support with the error code, not credentials.'),
  HelpTopic('Record a payment','finance',['payment','receipt','balance','outstanding','soa','statement','unpaid','allocation'],
    'Open Finance to record a payment and allocate it to the correct invoice. Check the received amount and outstanding balance. Use the customer statement or available statement export to review unpaid invoices.'),
  HelpTopic('Record expenses','expenses',['expense','material','purchase','supplier','petrol','admin expense'],
    'Open Expenses, enter the date, amount, expense category and project when relevant. Keep the supporting receipt and check VAT treatment. Review the saved record before exporting expenses.'),
  HelpTopic('Reports and dashboard','reports',['report','dashboard','analytics','chart','revenue','performance'],
    'Use Dashboard for an overview and Reports for financial summaries. Select the company and reporting dates, and check outstanding balances and recorded project expenses. Estimates are not actual profits.'),
];
const _tourIndexes=[0,1,2,3,4,5,7,6,8,9];
List<HelpTopic> get infitTour=>[for(final i in _tourIndexes)infitHelpTopics[i]];

HelpTopic? findInfitHelp(String question){
  final q=question.toLowerCase().trim();
  if(q.isEmpty)return null;
  HelpTopic? best;
  var score=0;
  for(final topic in infitHelpTopics){
    var total=0;
    for(final word in topic.keywords){
      if(RegExp('(^|[^a-z0-9])'+RegExp.escape(word)+'[a-z0-9]*').hasMatch(q)){
        total+=word.contains(' ')||word.contains('-')?5:word.length>=7?3:2;
      }
    }
    if(total>score){score=total;best=topic;}
  }
  // Electronic invoice queries must not be mistaken for ordinary invoices.
  if(RegExp(r'\be[- ]?invoic|\belectronic invoic|\bwafeq\b|\basp\b').hasMatch(q))return infitHelpTopics[6];
  return best;
}
const infitUnknownAnswer='I can guide you through Infit’s features, but I don’t have a verified answer to that question. Try asking about quotations, BOQ, payments, company settings or e-invoicing. For a specific error, contact your administrator or support. Please do not share passwords, API keys or private invoice details.';

Future<void> showInfitAssistant(BuildContext context,{String module='',bool welcome=false,ValueChanged<String>? onNavigate})=>showDialog<void>(
  context:context,
  builder:(_)=>Dialog(alignment:Alignment.centerRight,insetPadding:const EdgeInsets.all(16),
    child:InfitAssistantPanel(module:module,welcome:welcome,onNavigate:onNavigate)),
);

class InfitAssistantPanel extends StatefulWidget{
  const InfitAssistantPanel({super.key,this.module='',this.welcome=false,this.onNavigate});
  final String module;
  final bool welcome;
  final ValueChanged<String>? onNavigate;
  @override
  State<InfitAssistantPanel> createState()=>_InfitAssistantPanelState();
}
class _InfitAssistantPanelState extends State<InfitAssistantPanel>{
  final input=TextEditingController();
  final scroll=ScrollController();
  final messages=<(bool,String,HelpTopic?)>[];
  late bool touring=widget.welcome;
  int step=0;
  @override
  void initState(){
    super.initState();
    messages.add((false,'Hi! I’m your Infit Assistant. Ask me how to use the ERP, or start a quick tour. I use built-in product guidance and cannot access or change your records.',null));
  }
  @override
  void dispose(){input.dispose();scroll.dispose();super.dispose();}
  void ask(String question){
    final q=question.trim();
    if(q.isEmpty||q.length>500)return;
    final topic=findInfitHelp(q);
    setState((){
      touring=false;
      if(messages.length>=41)messages.removeRange(1,3);
      messages.add((true,q,null));
      messages.add((false,topic?.answer??infitUnknownAnswer,topic));
      input.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted&&scroll.hasClients)scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }
  void open(HelpTopic topic){
    final navigate=widget.onNavigate;
    if(navigate==null)return;
    Navigator.of(context).pop();
    navigate(topic.module);
  }
  @override
  Widget build(BuildContext context){
    final theme=Theme.of(context),topic=infitTour[step];
    final size=MediaQuery.sizeOf(context);
    final contextTopic=findInfitHelp(widget.module);
    return SizedBox(width:420,height:(size.height-40).clamp(280.0,640.0).toDouble(),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Padding(padding:const EdgeInsets.all(16),child:Row(children:[
          CircleAvatar(backgroundColor:theme.colorScheme.primary,foregroundColor:theme.colorScheme.onPrimary,child:const Icon(Icons.support_agent)),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Infit Assistant',style:theme.textTheme.titleLarge),
            Text('Your ERP guide',style:theme.textTheme.bodySmall),
          ])),
          IconButton(tooltip:'Close assistant',onPressed:()=>Navigator.of(context).pop(),icon:const Icon(Icons.close)),
        ])),
        const Divider(height:1),
        if(touring)Expanded(child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(step==0)Text('Welcome to InfitBooks!',style:theme.textTheme.headlineSmall),
          const SizedBox(height:12),
          Text('Quick tour · ${step+1} of ${infitTour.length}',style:theme.textTheme.bodySmall),
          const SizedBox(height:8),
          LinearProgressIndicator(value:(step+1)/infitTour.length),
          const SizedBox(height:24),
          Text(topic.title,style:theme.textTheme.titleLarge),
          const SizedBox(height:12),
          Text(topic.answer),
          const SizedBox(height:20),
          if(widget.onNavigate!=null)OutlinedButton.icon(onPressed:()=>widget.onNavigate!(topic.module),icon:const Icon(Icons.open_in_new),label:const Text('Show this section')),
          const SizedBox(height:12),
          Wrap(alignment:WrapAlignment.spaceBetween,spacing:8,runSpacing:8,children:[
            TextButton(onPressed:()=>setState(()=>touring=false),child:const Text('Skip tour')),
            if(step>0)TextButton(onPressed:()=>setState(()=>step--),child:const Text('Back')),
            FilledButton(onPressed:()=>setState((){if(step==infitTour.length-1){touring=false;}else{step++;}}),child:Text(step==infitTour.length-1?'Finish tour':'Next')),
          ]),
        ])))
        else...[
          Padding(padding:const EdgeInsets.fromLTRB(14,10,14,6),child:Wrap(spacing:8,runSpacing:6,children:[
            ActionChip(label:const Text('Start tour'),avatar:const Icon(Icons.explore_outlined,size:17),onPressed:()=>setState((){step=0;touring=true;})),
            if(contextTopic!=null)ActionChip(label:const Text('Help with this screen'),onPressed:()=>ask(contextTopic.title)),
            ActionChip(label:const Text('Create a quotation'),onPressed:()=>ask('How to create a quotation?')),
            ActionChip(label:const Text('Prepare e-invoice'),onPressed:()=>ask('How to prepare an e-invoice?')),
          ])),
          Expanded(child:ListView.builder(controller:scroll,padding:const EdgeInsets.all(14),itemCount:messages.length,itemBuilder:(context,i){
            final m=messages[i];
            return Align(alignment:m.$1?Alignment.centerRight:Alignment.centerLeft,child:Container(
              constraints:const BoxConstraints(maxWidth:340),margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(12),
              decoration:BoxDecoration(color:m.$1?theme.colorScheme.primary:theme.colorScheme.surfaceContainer,borderRadius:BorderRadius.circular(12)),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                SelectableText(m.$2,style:TextStyle(color:m.$1?theme.colorScheme.onPrimary:theme.colorScheme.onSurface)),
                if(m.$3!=null&&widget.onNavigate!=null)TextButton(onPressed:()=>open(m.$3!),child:Text('Open ${m.$3!.module}')),
              ]),
            ));
          })),
          const Divider(height:1),
          Padding(padding:const EdgeInsets.all(12),child:Row(children:[
            Expanded(child:TextField(controller:input,maxLength:500,onSubmitted:ask,decoration:const InputDecoration(hintText:'Ask how to use Infit…',counterText:''))),
            IconButton(tooltip:'Send question',onPressed:()=>ask(input.text),icon:const Icon(Icons.send_outlined)),
          ])),
        ],
      ]),
    );
  }
}
