import 'package:flutter/material.dart';
import 'infit_brand.dart';
import 'proposed_pricing.dart';

String? customerPlan(Object? value) =>
    value == 'standard' || value == 'complete' ? value as String : null;
bool shouldShowWorkspaceWelcome({required bool seen,required bool checkoutRequested,bool freeTrial=false,String? paymentResult})=>
    (!seen&&!freeTrial)||checkoutRequested||{'return','cancel'}.contains(paymentResult);
String planName(String plan) => plan == 'complete' ? 'Complete' : 'Standard';
String planPrice(String plan) => plan == 'complete'
    ? ProposedPricing.completeLabel : ProposedPricing.standardLabel;

/// Branded first-frame view. No artificial delay and no invented progress.
class JourneyLoading extends StatelessWidget {
  const JourneyLoading({super.key, this.title = 'Preparing your workspace'});
  final String title;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF5F7FA),
    body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(28),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420),
        child: Container(padding: const EdgeInsets.all(32),decoration: BoxDecoration(
          color:Colors.white,borderRadius:BorderRadius.circular(24),
          border:Border.all(color:const Color(0xFFE0E6EB)),
          boxShadow:const [BoxShadow(color:Color(0x100F2B36),blurRadius:30,offset:Offset(0,12))]),
          child: Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Center(child:InfitWordmark(size:32)),
            const SizedBox(height:32),
            Text(title,textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:8),
            const Text('Connecting you securely to InfitBooks.',textAlign:TextAlign.center),
            const SizedBox(height:26),
            const LinearProgressIndicator(minHeight:5,borderRadius:BorderRadius.all(Radius.circular(8))),
            const SizedBox(height:24),
            const Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              Icon(Icons.lock_outline,size:15,color:InfitBrand.muted),SizedBox(width:6),
              Flexible(child:Text('Secure workspace',style:TextStyle(color:InfitBrand.muted,fontSize:12))),
            ]),
          ]))))));
}

/// Inline skeleton for data workspaces; deliberately does not display fake numbers.
class WorkspaceLoadingPanel extends StatelessWidget{
  const WorkspaceLoadingPanel({super.key,required this.title});
  final String title;
  @override
  Widget build(BuildContext context)=>Semantics(liveRegion:true,label:title,child:Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Card(child:Padding(padding:const EdgeInsets.all(22),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Icon(Icons.sync,color:InfitBrand.green,size:20),const SizedBox(width:10),
          Expanded(child:Text(title,style:Theme.of(context).textTheme.titleMedium))]),
        const SizedBox(height:14),const LinearProgressIndicator(minHeight:3,borderRadius:BorderRadius.all(Radius.circular(4))),
      ]))),
      LayoutBuilder(builder:(context,c){
        final count=c.maxWidth>=680?3:2;
        final width=(c.maxWidth-(count-1)*12)/count;
        return Wrap(spacing:12,runSpacing:12,children:[for(var i=0;i<count;i++)SizedBox(width:width,child:
          Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Container(width:32,height:32,decoration:BoxDecoration(color:InfitBrand.line,borderRadius:BorderRadius.circular(9))),
            const SizedBox(height:14),const _SkeletonLine(width:88),const SizedBox(height:8),const _SkeletonLine(width:56),
          ]))))]);
      }),
      Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(children:[
        for(var i=0;i<4;i++)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Row(children:[
          const Expanded(child:_SkeletonLine(width:160)),const SizedBox(width:16),const _SkeletonLine(width:52),
        ])),
      ]))),
    ]));
}
class _SkeletonLine extends StatelessWidget{
  const _SkeletonLine({required this.width});
  final double width;
  @override
  Widget build(BuildContext context)=>Align(alignment:Alignment.centerLeft,child:Container(
    width:width,height:11,decoration:BoxDecoration(color:InfitBrand.line,borderRadius:BorderRadius.circular(5))));
}

class PlanOptions extends StatelessWidget {
  const PlanOptions({super.key, required this.selected, required this.onSelect});
  final String selected;
  final ValueChanged<String>? onSelect;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
    Widget option(String plan) {
      final complete=plan=='complete';
      final chosen=selected==plan;
      return Semantics(selected:chosen,button:true,
        child:Material(color:chosen?const Color(0xFFEAF5E9):Colors.white,
          shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),
            side:BorderSide(color:chosen?InfitBrand.green:InfitBrand.line,width:chosen?2:1)),
          child:InkWell(borderRadius:BorderRadius.circular(16),
            onTap:onSelect==null?null:()=>onSelect!(plan),
            child:Padding(padding:const EdgeInsets.all(20),child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
                Row(children:[Expanded(child:Text(planName(plan),style:Theme.of(context).textTheme.titleLarge)),
                  Icon(chosen?Icons.check_circle:Icons.radio_button_unchecked,color:InfitBrand.green)]),
                const SizedBox(height:12),
                Text(planPrice(plan),style:const TextStyle(fontSize:30,fontWeight:FontWeight.w800)),
                const Text('Per company / month'),
                const Divider(height:26),
                for(final feature in [
                  'Projects, quotations and estimates',
                  'Invoices, expenses and reports',
                  'E-invoicing practice mode',
                  complete?'Live e-invoicing eligibility*':'Upgrade to Complete when ready',
                ]) Padding(padding:const EdgeInsets.only(bottom:8),child:Row(
                  crossAxisAlignment:CrossAxisAlignment.start,children:[
                    const Icon(Icons.check_circle_outline,size:18,color:InfitBrand.green),
                    const SizedBox(width:8),Expanded(child:Text(feature)),
                  ])),
                const SizedBox(height:6),
                Text(complete?'*Separate provider activation required.':'Live e-invoicing is not included.',
                  style:Theme.of(context).textTheme.bodySmall),
              ])))));
    }
    if(c.maxWidth>=620){
      return IntrinsicHeight(child:Row(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Expanded(child:option('standard')),const SizedBox(width:16),Expanded(child:option('complete')),
      ]));
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      option('standard'),const SizedBox(height:12),option('complete'),
    ]);
  });
}

class PlanSelectionPage extends StatefulWidget {
  const PlanSelectionPage({super.key, required this.onContinue});
  final void Function(String plan, bool subscribe) onContinue;
  @override
  State<PlanSelectionPage> createState() => _PlanSelectionPageState();
}
class _PlanSelectionPageState extends State<PlanSelectionPage> {
  String selected = 'standard';
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: InfitBrand.paper,
    appBar: AppBar(title: const InfitWordmark()),
    body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Find the right plan for your business', style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 10),
          const Text('Choose how you want to get started. No card is required to create your account.'),
          const SizedBox(height: 24),
          PlanOptions(selected: selected, onSelect: (value) => setState(() => selected = value)),
          const SizedBox(height: 24),
          Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${planName(selected)} · ${planPrice(selected)} / month',
                style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text('Create and verify your account, set up your company, then choose free access or checkout. Paid access starts only after payment confirmation.'),
              const SizedBox(height: 18),
              Wrap(alignment:WrapAlignment.end,spacing:12,runSpacing:10,children:[
                TextButton(onPressed:()=>widget.onContinue(selected,false),child:const Text('Start free trial')),
                FilledButton.icon(onPressed:()=>widget.onContinue(selected,true),
                  icon:const Icon(Icons.arrow_forward,size:18),label:const Text('Continue to subscription')),
              ]),
            ]))),
        ])))));
}

