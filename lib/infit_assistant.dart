import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Navigation and guidance only. This layer never creates or issues records.
class GuideTask{
  const GuideTask(this.id,this.title,this.module,this.tab,this.instructions,this.example,this.fields,{this.manual=false});
  final String id,title,module,tab,instructions,example;
  final Map<String,String> fields;
  final bool manual;
}
const guideTasks=<GuideTask>[
  GuideTask('profile','Set up your company','settings','','1. Open Company identity. Enter your legal company name and trading name.\n2. Enter your address, phone and email. Complete relevant tax and business details.\n3. Review bank details if applicable. Click Save company details.','Use the legal name from your trade licence, not a nickname. Never enter invented tax or banking details.',{'legal name':'The registered name on your trade licence. It appears on documents.','trn':'Tax Registration Number. Enter the verified 15-digit VAT TRN if applicable; do not invent one.','tin':'Taxpayer identifier used in applicable e-invoicing workflows. Verify the correct identifier with your provider; do not assume a suffix.','address':'Enter the address you want printed on documents; structured address fields are separate.','iban':'Use your verified bank account IBAN if you want bank details printed.'}),
  GuideTask('design','Set up your branding','settings','','1. Find company document assets and upload your logo.\n2. Open Document designer if enabled. Select the document type, layout and colours.\n3. Preview and click Save design.','Review a sample before sharing any customer document. If you have no logo, you can skip the logo upload.',{'logo':'Use your authorized company logo. Choose a supported image and review it after upload.','letterhead':'A custom header image can replace the separate logo when supported.','design':'Select a layout and preview it before saving. Existing archived records remain unchanged.'}),
  GuideTask('customer','Add your first customer','customers','','1. Click New customer.\n2. Choose company or individual. Enter the name, address and contact information.\n3. Add verified tax and structured business details if applicable. Save.','Choose a real customer only when you are ready. Use fictional data only in a test environment.',{'customer type':'Choose company for a registered business or individual for a person.','name':'The customer’s legal name for billing and documents.','trn':'Use the customer’s verified VAT registration number if applicable.','tin':'Verify the customer’s e-invoicing identifier with the relevant provider.'}),
  GuideTask('project','Create your first project','projects','','1. Click New project. Select the customer you added.\n2. Enter a clear project name and choose its status.\n3. Save and open the project card.','Example project name: Office ceiling works. The ERP assigns the project number.',{'project name':'A name that identifies the job, location or scope.','status':'Enquiry for potential jobs, ongoing for active work, and completed when finished.','customer':'Select the actual client responsible for this project.'}),
  GuideTask('estimate','Prepare your first estimate','projects','Estimation & BOQ','1. Open your project and Estimation & BOQ. Click New estimate.\n2. Enter the subject, markup, work description, quantity and unit.\n3. Enter each cost per unit. Review selling rate, cost and profit. Save estimate.','Example: quantity 100 RM, material AED 20/unit, labour AED 10/unit, markup 20%. Cost AED 3,000; selling AED 3,600; profit AED 600 before VAT.',{'markup':'Markup is profit as a percentage of cost. A cost of AED 100 at 20% markup sells for AED 120.','margin':'Margin is profit divided by selling price. AED 20 profit on AED 120 sales is 16.67%.','quantity':'How much work is being measured. Use a positive quantity.','unit':'SQM for square metres, RM for running metres, NOS for count, L/S for lump sum.','cost':'Enter cost per unit, not the full line total. Leave unused cost categories blank or zero.'}),
  GuideTask('quote','Create your first quotation','projects','Quotations','1. Open the project’s Quotations tab. Choose the new quotation action, or use an estimate to prepare a draft.\n2. Enter subject, descriptions, quantities, units, rates, terms and notes.\n3. Review totals and PDF. Save only when the details are correct.','Example: 100 RM at AED 36/RM gives AED 3,600 before any discount or VAT.',{'subject':'A short heading describing the work.','rate':'The selling price per unit, not the full line amount.','discount':'A reduction in the quoted amount; check the final taxable amount.','terms':'Agreed conditions such as payment terms, validity and scope.','revision':'Create a revision for changed scope or price when eligible; keep the prior history.'}),
  GuideTask('approval','Record approval and LPO','projects','Quotations','1. Open the quotation and review the actual customer decision.\n2. Mark approved only if the customer has really approved it.\n3. If a purchase order arrives, open the project LPOs section when available and record its reference.','Do not approve a quotation or invent an LPO merely to finish onboarding.',{'lpo':'Local Purchase Order: the customer’s order reference and evidence of authorized work.','approval':'Customer acceptance of a specific quotation version. Record only genuine approval.'},manual:true),
  GuideTask('invoice','Create your first invoice','projects','Invoices','1. Open Invoices or Tax invoices in the project.\n2. Select an approved quotation or an appropriate manual billing method.\n3. Enter subject, billed value or percentage, check prior claims and VAT. Review before saving.','A 30% claim on an AED 10,000 taxable base is AED 3,000 before VAT. Never bill the same work twice.',{'percentage':'The part of the relevant taxable base being claimed now; check previous billing.','advance':'A payment claim before the corresponding work is completed, when applicable.','vat':'Use the appropriate tax treatment for the actual supply; do not guess.','supply date':'The applicable supply date, which can differ from invoice issue date.','due date':'The agreed payment deadline.'}),
  GuideTask('einvoice','Prepare an electronic invoice','einvoicing','','1. Select an eligible saved tax invoice in E-Invoicing.\n2. Review seller and buyer details, billing stage and payment terms.\n3. Resolve validation messages, confirm the review and prepare the draft.','A prepared draft is not a sent electronic invoice. Live sending requires approved provider access.',{'asp':'Accredited Service Provider. A supported provider handles electronic exchange.','trn':'Verify seller and buyer tax registration details against the actual records.','tin':'Verify the identifier used for electronic routing with your provider.','billing stage':'Classify the actual claim as advance, progress, final or standalone where applicable.','due date':'The agreed date for payment; select terms based on the invoice date.'}),
  GuideTask('payment','Record your first payment','finance','','1. Open Finance and choose the receipt/payment creation action.\n2. Select the customer, actual received date, amount and method.\n3. Allocate the payment to the correct invoice(s), review and save.','Record only money actually received. Do not create fictional receipts in a live company.',{'allocation':'The portion of the receipt applied against an invoice.','balance':'The remaining amount owed after valid receipts and credits.','method':'The actual payment method, such as bank transfer or cash.','reference':'The real transaction or receipt reference.'}),
  GuideTask('expense','Record your first expense','expenses','','1. Open Expenses. Choose material or administrative expense.\n2. Enter date, description or supplier, invoice reference and actual amounts.\n3. Review VAT evidence and project allocation, then save.','Keep the supplier receipt. Do not guess recoverable VAT or add a fictional expense.',{'material':'Purchases attributable to project work.','administrative':'Office and general business costs.','recoverable vat':'Only VAT supported by the applicable evidence and rules.','allocation':'Assign actual project costs to the relevant project without double counting.'}),
  GuideTask('reports','Review your dashboard and reports','reports','','1. Open Reports and select the relevant period.\n2. Review invoicing, payments, costs and outstanding balances.\n3. Open Dashboard for a summary and verify the figures against your source records.','Estimates and actual financial results are different. Confirm any discrepancy before relying on reports.',{'profit':'Review actual recorded revenue and costs; estimated profit is not actual profit.','outstanding':'The amount remaining unpaid on eligible invoices.','date':'Choose the reporting period that matches your review.'},manual:true),
];

GuideTask? guideTopic(String question,{GuideTask? previous}){
  final q=question.toLowerCase().trim();
  if(q.isEmpty)return null;
  if(q.startsWith('new project estimate')||q.startsWith('new estimate revision'))return guideTasks[4];
  if(RegExp(r'e[- ]?invoic|electronic invoic|\basp\b|peppol').hasMatch(q))return guideTasks[8];
  const words=[['company profile','company setup','company identity','settings','legal name'],['logo','branding','letterhead','design'],['customer','client','buyer'],['project','drawing'],['boq','estimate','estimation','markup','margin'],['quote','quotation','revision','variation'],['approval','approve','lpo'],['invoice','billing','advance','tax invoice'],['e-invoice'],['payment','receipt','allocation','balance'],['expense','supplier','material cost'],['dashboard','report','analytics']];
  var best=0;GuideTask? match;
  for(var i=0;i<words.length;i++){
    var score=0;
    for(final w in words[i]){
      if(RegExp('(^|[^a-z0-9])${RegExp.escape(w)}[a-z0-9]*').hasMatch(q))score+=w.contains(' ')?5:2;
    }
    if(score>best){best=score;match=guideTasks[i];}
  }
  if(previous!=null&&(RegExp(r'^(what about|what if|why|how much|how do i|how to|where|can i|do i|is it|does it|and|then|next|explain)').hasMatch(q))){
    if(previous.fields.keys.any((k)=>q.contains(k))||match==null)return previous;
  }
  return match;
}
typedef GuideReply=({GuideTask? topic,String text,String? field});
GuideReply guideReply(String question,{GuideTask? previous,String? previousField,GuideTask? screen}){
  final q=question.toLowerCase().trim();
  final topic=guideTopic(q,previous:previous??screen)??(RegExp(r'\b(trn|tin|iban|unit|quantity|rate|subject|due date|address|status|markup|margin|vat)\b').hasMatch(q)?previous??screen:null);
  if(topic==null)return (topic:null,text:'I don’t have a verified answer to that. Ask about an ERP feature or field, or contact your administrator. Do not share passwords, API keys or private records.',field:null);
  String? field;
  for(final name in topic.fields.keys){
    if(q.contains(name)&&(field==null||name.length>field.length))field=name;
  }
  if(field==null&&topic==previous&&RegExp(r'^(what if|why|can i|do i|is it|and|then|how)').hasMatch(q))field=previousField;
  if(field!=null&&topic.fields.containsKey(field)){
    final details=topic.fields[field]!;
    final missing=RegExp(r'don.t have|not have|without|leave.*blank|mandatory|required|optional').hasMatch(q);
    final text=missing?'$details\nIf you do not have this information, do not invent it. Leave it blank only if the form allows it and it is appropriate for your actual business. Otherwise verify the information or skip this task for now.':details;
    final where=RegExp(r'where|which screen|which field|how.*enter').hasMatch(q);
    return (topic:topic,text:where?'$text\n\n${topic.instructions}':text,field:field);
  }
  if(q.contains('example'))return (topic:topic,text:topic.example,field:null);
  return (topic:topic,text:'${topic.title}\n\n${topic.instructions}\n\n${topic.example}',field:null);
}
class InfitGuideController extends ChangeNotifier{
  String? user;int? company;Object? owner;
  bool visible=false,active=false,touring=false,loading=false;
  int step=0;
  String module='dashboard',screen='';
  final completed=<String,String>{};
  final messages=<(bool,String,GuideTask?)>[];
  GuideTask? lastTopic;String? lastField;
  bool Function(GuideTask)? navigate;
  SharedPreferences? _prefs;
  bool _disposed=false;
  Future<void> _preferenceWrites=Future<void>.value();
  @override void dispose(){_disposed=true;owner=null;active=false;super.dispose();}
  String get _key=>'infit.guide.v2.$user.$company';
  GuideTask get current=>guideTasks[step.clamp(0,guideTasks.length-1).toInt()];
  int get done=>completed.length;
  Future<void> bind(Object token,String identity,int companyId,bool Function(GuideTask) onNavigate) async{
    if(_disposed)return;
    owner=token;user=identity;company=companyId;navigate=onNavigate;
    active=true;visible=false;touring=false;loading=true;step=0;
    module='dashboard';screen='';completed.clear();messages.clear();lastTopic=null;lastField=null;_prefs=null;
    messages.add((false,'Welcome to InfitBooks. I can walk you through your first business records or answer questions while you work. I never save or issue documents for you.',null));
    notifyListeners();
    final key=_key;
    try{
      await _preferenceWrites;
      final prefs=await SharedPreferences.getInstance();
      if(owner!=token||_key!=key)return;
      _prefs=prefs;
      for(final item in prefs.getStringList('$key.tasks')??<String>[]){
        final parts=item.split(':');
        if(parts.length==2&&guideTasks.any((t)=>t.id==parts[0])&&const ['verified','confirmed','skipped'].contains(parts[1]))completed[parts[0]]=parts[1];
      }
      step=(prefs.getInt('$key.step')??0).clamp(0,guideTasks.length-1).toInt();
      visible=!(prefs.getBool('$key.welcomed')??false);
      touring=visible||((prefs.getBool('$key.touring')??false)&&done<guideTasks.length);
    }catch(_){if(owner==token&&_key==key){visible=true;touring=true;}}
    if(owner==token&&_key==key){loading=false;notifyListeners();}
  }
  void detach(Object token){
    if(_disposed||owner!=token)return;
    owner=null;user=null;company=null;active=false;visible=false;touring=false;loading=false;navigate=null;_prefs=null;
    completed.clear();messages.clear();lastTopic=null;lastField=null;
    notifyListeners();
  }
  void persist(){
    final p=_prefs;if(p==null||!active)return;
    final key=_key;
    final index=step,tour=touring,tasks=completed.entries.map((e)=>'${e.key}:${e.value}').toList();
    _preferenceWrites=_preferenceWrites.then((_)=>_savePreferences(p,key,index,tour,tasks));
  }
  Future<void> _savePreferences(SharedPreferences p,String key,int index,bool tour,List<String> tasks) async{
    try{await p.setBool('$key.welcomed',true);await p.setInt('$key.step',index);await p.setBool('$key.touring',tour);await p.setStringList('$key.tasks',tasks);}catch(_){/* Device storage is optional. */}
  }
  void show({String? contextLabel}){
    if(!active)return;
    if(contextLabel!=null)screen=contextLabel;
    visible=true;notifyListeners();
  }
  void hide(){visible=false;persist();notifyListeners();}
  void setScreen(String value){if(!active)return;module=value;screen='';notifyListeners();}
  void setEditor(String value){if(!active||screen==value)return;screen=value;notifyListeners();}
  void start(){touring=true;step=guideTasks.indexWhere((t)=>!completed.containsKey(t.id));if(step<0)step=0;visible=true;persist();notifyListeners();}
  void pause(){touring=false;persist();notifyListeners();}
  void ask(String question){
    final q=question.trim();if(!active||q.isEmpty||q.length>500)return;
    final contextTopic=guideTopic(screen.isEmpty?module:screen)??(touring?current:null);
    final reply=guideReply(q,previous:lastTopic,previousField:lastField,screen:contextTopic);
    if(reply.topic!=null){lastTopic=reply.topic;lastField=reply.field;}
    else{lastTopic=null;lastField=null;}
    if(messages.length>=61)messages.removeRange(1,3);
    messages.add((true,q,null));messages.add((false,reply.text,reply.topic));notifyListeners();
  }
  void open(GuideTask task){
    if(navigate?.call(task)!=true){
      messages.add((false,'Finish or close the current editor first, then choose Open section again. Your guide and questions will remain here.',null));
    }
    notifyListeners();
  }
  void record(int companyId,String id){
    if(!active||company!=companyId||!guideTasks.any((t)=>t.id==id))return;
    completed[id]='verified';persist();notifyListeners();
  }
  void advance({required String status}){
    if(!active||!touring)return;
    if(status=='verified'&&completed[current.id]!='verified')return;
    if(status=='confirmed'&&completed[current.id]!='verified'){completed[current.id]='confirmed';}
    if(status=='skipped'&&!completed.containsKey(current.id))completed[current.id]='skipped';
    if(step==guideTasks.length-1){touring=false;}else{step++;open(current);}
    persist();notifyListeners();
  }
  void back(){if(step>0){step--;persist();notifyListeners();}}
}

class InfitGuideScope extends InheritedWidget{
  const InfitGuideScope({super.key,required this.controller,required super.child});
  final InfitGuideController controller;
  static InfitGuideController? of(BuildContext context)=>context.getInheritedWidgetOfExactType<InfitGuideScope>()?.controller;
  @override
  bool updateShouldNotify(InfitGuideScope oldWidget)=>controller!=oldWidget.controller;
}
void confirmGuideSave(BuildContext context,int companyId,String task)=>InfitGuideScope.of(context)?.record(companyId,task);
Future<void> showInfitAssistant(BuildContext context,{String module=''})async{
  InfitGuideScope.of(context)?.show(contextLabel:module);
}

/// App-level sibling to the Navigator, not a modal dialog. All routes and
/// dialogs keep their own state while the assistant is shown or hidden.
class InfitGuideHost extends StatefulWidget{
  const InfitGuideHost({super.key,required this.child});
  final Widget child;
  @override State<InfitGuideHost> createState()=>_InfitGuideHostState();
}
class _InfitGuideHostState extends State<InfitGuideHost>{
  final guide=InfitGuideController();
  @override void dispose(){guide.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>InfitGuideScope(controller:guide,child:ListenableBuilder(
    listenable:guide,builder:(context,_)=>LayoutBuilder(builder:(context,c){
      final wide=c.maxWidth>=1000;
      final show=guide.active&&guide.visible;
      return Flex(
        direction:wide?Axis.horizontal:Axis.vertical,
        crossAxisAlignment:CrossAxisAlignment.stretch,
        children:[
          Expanded(child:widget.child),
          if(show)SizedBox(
            width:wide?340:null,
            height:wide?null:(c.maxHeight*.43).clamp(180.0,340.0).toDouble(),
            // This panel is a sibling of the app Navigator. Give it a local
            // Overlay for tooltips, editable text and selection menus without
            // moving or replacing the ERP's existing navigation stack.
            child:Overlay.wrap(child:Material(
              elevation:8,color:Theme.of(context).colorScheme.surface,
              child:InfitAssistantPanel(controller:guide),
            )),
          ),
        ],
      );
    }),
  ));
}

class GuideScreen extends StatefulWidget{
  const GuideScreen({super.key,required this.label,required this.child});
  final String label;final Widget child;
  @override State<GuideScreen> createState()=>_GuideScreenState();
}
class _GuideScreenState extends State<GuideScreen>{
  InfitGuideController? guide;Object? owner;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!mounted)return;
      guide=InfitGuideScope.of(context);owner=guide?.owner;guide?.setEditor(widget.label);
    });
  }
  @override void dispose(){
    final g=guide,o=owner,label=widget.label;
    WidgetsBinding.instance.addPostFrameCallback((_){if(g!=null&&g.owner==o&&g.screen==label)g.setEditor('');});
    super.dispose();
  }
  @override Widget build(BuildContext context)=>widget.child;
}
class GuideHighlight extends StatelessWidget{
  const GuideHighlight({super.key,required this.task,required this.child});
  final String task;final Widget child;
  @override Widget build(BuildContext context){
    final guide=InfitGuideScope.of(context);
    if(guide==null)return child;
    return ListenableBuilder(listenable:guide,builder:(context,_)=>DecoratedBox(
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),border:guide.visible&&guide.touring&&guide.current.id==task?Border.all(color:Theme.of(context).colorScheme.primary,width:3):null),child:Padding(padding:const EdgeInsets.all(3),child:child),
    ));
  }
}

class InfitAssistantPanel extends StatefulWidget{
  const InfitAssistantPanel({super.key,required this.controller});
  final InfitGuideController controller;
  @override State<InfitAssistantPanel> createState()=>_InfitAssistantPanelState();
}
class _InfitAssistantPanelState extends State<InfitAssistantPanel>{
  final input=TextEditingController(),scroll=ScrollController();
  bool showInstructions=true;
  InfitGuideController get g=>widget.controller;
  @override void dispose(){input.dispose();scroll.dispose();super.dispose();}
  void ask(String q){
    g.ask(q);input.clear();
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted&&scroll.hasClients)scroll.jumpTo(scroll.position.maxScrollExtent);});
  }
  @override Widget build(BuildContext context)=>ListenableBuilder(listenable:g,builder:(context,_){
    final theme=Theme.of(context),task=g.current;
    final status=g.completed[task.id];
    return SafeArea(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.fromLTRB(12,8,4,8),child:Row(children:[
        Icon(Icons.support_agent,color:theme.colorScheme.primary),
        const SizedBox(width:8),
        const Expanded(child:Text('Infit Assistant',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17))),
        IconButton(tooltip:'Minimize assistant',onPressed:g.hide,icon:const Icon(Icons.remove)),
      ])),
      const Divider(height:1),
      Expanded(child:ListView(controller:scroll,padding:const EdgeInsets.all(12),children:[
        if(g.touring)...[
          Text('Getting started · ${g.step+1} of ${guideTasks.length}',style:theme.textTheme.bodySmall),
          const SizedBox(height:4),
          LinearProgressIndicator(value:g.done/guideTasks.length),
          Text('${g.completed.values.where((v)=>v=="verified").length} save-confirmed · ${g.completed.values.where((v)=>v=="confirmed").length} self-confirmed · ${g.completed.values.where((v)=>v=="skipped").length} skipped',style:theme.textTheme.bodySmall),
          const SizedBox(height:10),
          Text(task.title,style:theme.textTheme.titleLarge),
          TextButton.icon(onPressed:()=>setState(()=>showInstructions=!showInstructions),icon:Icon(showInstructions?Icons.expand_less:Icons.expand_more),label:Text(showInstructions?'Hide instructions':'Show instructions')),
          if(showInstructions)...[
            Text(task.instructions),const SizedBox(height:8),Text(task.example,style:theme.textTheme.bodySmall),
          ],
          const SizedBox(height:8),
          FilledButton.tonalIcon(onPressed:()=>g.open(task),icon:const Icon(Icons.arrow_forward),label:const Text('Open section')),
          if(status=='verified')const Text('Save confirmed by Infit.',style:TextStyle(fontWeight:FontWeight.bold)),
          if(status=='confirmed')const Text('Marked complete by you; not verified by Infit.'),
          if(status=='skipped')const Text('You previously skipped this task.'),
          Wrap(spacing:4,runSpacing:4,children:[
            if(g.step>0)TextButton(onPressed:g.back,child:const Text('Back')),
            TextButton(onPressed:g.pause,child:const Text('Pause tour')),
            TextButton(onPressed:()=>g.advance(status:'skipped'),child:const Text('Skip')),
            FilledButton(onPressed:()=>g.advance(status:status=='verified'?'verified':'confirmed'),child:Text(status=='verified'?'Continue':'I completed this')),
          ]),
          const Divider(),
        ]else Wrap(spacing:6,children:[
          ActionChip(label:Text(g.done==0?'Start guided setup':'Resume guided setup'),onPressed:g.start),
          ActionChip(label:const Text('Help with this screen'),onPressed:()=>ask(g.screen.isEmpty?g.module:g.screen)),
        ]),
        for(final m in g.messages)Align(alignment:m.$1?Alignment.centerRight:Alignment.centerLeft,child:Container(
          margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(10),
          decoration:BoxDecoration(color:m.$1?theme.colorScheme.primary:theme.colorScheme.surfaceContainer,borderRadius:BorderRadius.circular(10)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            SelectableText(m.$2,style:TextStyle(color:m.$1?theme.colorScheme.onPrimary:theme.colorScheme.onSurface)),
            if(m.$3!=null)TextButton(onPressed:()=>g.open(m.$3!),child:const Text('Open related section')),
          ]),
        )),
      ])),
      const Divider(height:1),
      Padding(padding:const EdgeInsets.all(8),child:Row(children:[
        Expanded(child:TextField(controller:input,maxLength:500,onSubmitted:ask,decoration:const InputDecoration(hintText:'Ask a question…',counterText:''))),
        IconButton(tooltip:'Send question',onPressed:()=>ask(input.text),icon:const Icon(Icons.send_outlined)),
      ])),
    ]));
  });
}
