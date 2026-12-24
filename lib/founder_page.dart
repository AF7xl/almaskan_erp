import 'package:flutter/material.dart';
import 'operations.dart' show parseFils, dayKey;
import 'infit_brand.dart';
import 'erp_theme.dart';
import 'pricing_planner.dart';

typedef FounderLoad = Future<Map<String,dynamic>> Function(String month);
typedef FounderCommand = Future<void> Function(String action, Map<String,dynamic> payload);

class FounderPage extends StatefulWidget {
  const FounderPage({super.key,required this.section,required this.today,required this.load,
    required this.command,required this.back});
  final String section;
  final DateTime today;
  final FounderLoad load;
  final FounderCommand command;
  final VoidCallback back;
  @override
  State<FounderPage> createState()=>_FounderPageState();
}

class _FounderPageState extends State<FounderPage> {
  late DateTime month;
  late Future<Map<String,dynamic>> feed;
  bool busy=false;
  String query='';
  String? notice;
  @override
  void initState(){
    super.initState();
    month=DateTime(widget.today.year,widget.today.month);
    feed=widget.load(dayKey(month));
  }

  void reload(){final next=widget.load(dayKey(month));setState((){feed=next;});}
  void moveMonth(int offset){
    final next=DateTime(month.year,month.month+offset);
    if(next.isAfter(widget.today)||next.year<2020||busy)return;
    setState(()=>month=next);
    reload();
  }

  String money(Object? value){
    final cents=value is num?value:0;
    return 'AED ${(cents/100).toStringAsFixed(2)}';
  }
  String stateLabel(Object? state)=>switch(state){
    'active'=>'Paid access','complimentary'=>'Free access','trial'=>'Free trial',
    'billing_review'=>'Restricted','grace'=>'Renewal grace period','expired'=>'Expired',
    'scheduled'=>'Scheduled',_=>'Not subscribed',
  };
  static const categories={
    'stripe_receipt':'Stripe receipt (verified)','other_income':'Other operating income',
    'hosting':'Hosting and database','e_invoicing':'E-invoice provider','software':'Software services',
    'marketing':'Marketing','other_expense':'Other operating expense','bank_subscription':'Bank subscription',
  };

  Future<void> submit(String action,Map<String,dynamic> payload)async{
    if(busy)return;
    setState((){busy=true;notice=null;});
    try{
      await widget.command(action,payload);
      if(mounted)setState(()=>notice='Saved successfully.');
    }catch(_){
      if(mounted)setState(()=>notice='Could not confirm this action. Check the updated records before trying again. An existing reference cannot be reused.');
    }finally{
      if(mounted){setState(()=>busy=false);reload();}
    }
  }

  Future<void> companyAction(Map company,String action) async{
    String reference='';
    int days=30;
    final isBank=action=='record_bank_payment'||action=='record_complete_bank_payment';
    final price=action=='record_complete_bank_payment'?'449':'399';
    final data=await showDialog<Map<String,dynamic>>(context:context,builder:(context)=>StatefulBuilder(
      builder:(context,update)=>AlertDialog(
        title:Text(switch(action){'grant_free'=>'Give free access','end_free'=>'End free access',_=>'Record bank payment'}),
        content:SingleChildScrollView(child:SizedBox(width:440,child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
          Text(company['legal_name']?.toString()??'Company',style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:12),
          if(action=='grant_free')...[
            const Text('No payment or revenue will be recorded. A billing restriction still blocks access.'),
            const SizedBox(height:12),
            DropdownButtonFormField<int>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:days,decoration:const InputDecoration(labelText:'How long?'),items:const [
              DropdownMenuItem(value:14,child:Text('14 days')),
              DropdownMenuItem(value:30,child:Text('30 days')),
              DropdownMenuItem(value:90,child:Text('90 days')),
              DropdownMenuItem(value:365,child:Text('1 year')),
              DropdownMenuItem(value:0,child:Text('Until I end free access')),
            ],onChanged:(v){if(v!=null)update(()=>days=v);}),
          ]else Text(action=='end_free'?'End complimentary access. Any valid paid subscription or original trial remains in place. Customer records are retained.':
            'Only use this after independently confirming AED $price received directly in your bank. A new monthly subscription begins today. Stripe payments must not be recorded here. Any free permission remains after the paid period unless ended. No money is moved.'),
          const SizedBox(height:12),
          TextField(maxLength:150,onChanged:(v)=>update(()=>reference=v),decoration:InputDecoration(
            labelText:isBank?'Unique bank receipt reference':'Reason or reference',
            helperText:'No account numbers, passwords or card details.')),
        ]))),
        actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
          FilledButton(onPressed:reference.trim().isEmpty?null:()=>Navigator.pop(context,<String,dynamic>{
            'company':company['id'],'revision':company['access_revision'],'days':days,'reference':reference.trim(),
          }),child:Text(isBank?'Confirm received AED $price':'Confirm'))],
      )));
    if(data!=null&&mounted)await submit(action,data);
  }

  Future<void> recordMoney(String kind)async{
    String amount='',reference='';
    String category=kind=='income'?'other_income':'hosting';
    DateTime date=widget.today;
    final options=kind=='income'?['stripe_receipt','other_income']:
      ['hosting','e_invoicing','software','marketing','other_expense'];
    final data=await showDialog<Map<String,dynamic>>(context:context,builder:(context)=>StatefulBuilder(
      builder:(context,update)=>AlertDialog(
        title:Text(kind=='income'?'Record money in':'Record business cost'),
        content:SingleChildScrollView(child:SizedBox(width:440,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
          Text(kind=='income'?'Only record money independently verified as received. Do not re-enter bank subscriptions recorded in access management.':'Record only a confirmed operating cost paid by InfitBooks.'),
          const SizedBox(height:12),
          DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:category,decoration:const InputDecoration(labelText:'Category'),
            items:[for(final key in options)DropdownMenuItem(value:key,child:Text(categories[key]!))],
            onChanged:(v){if(v!=null)update(()=>category=v);}),
          const SizedBox(height:12),
          TextField(onChanged:(v)=>update(()=>amount=v),keyboardType:const TextInputType.numberWithOptions(decimal:true),
            decoration:const InputDecoration(labelText:'Amount (AED)')),
          const SizedBox(height:12),
          OutlinedButton.icon(onPressed:()async{
            final selected=await showDatePicker(context:context,initialDate:date,firstDate:DateTime(2020),lastDate:widget.today);
            if(selected!=null&&context.mounted)update(()=>date=selected);
          },icon:const Icon(Icons.calendar_today),label:Text(dayKey(date))),
          TextField(maxLength:150,onChanged:(v)=>update(()=>reference=v),
            decoration:const InputDecoration(labelText:'Unique receipt reference',helperText:'Do not enter sensitive payment information.')),
        ]))),
        actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
          FilledButton(onPressed:(parseFils(amount)??0)>0&&reference.trim().isNotEmpty?()=>Navigator.pop(context,<String,dynamic>{
            'kind':kind,'category':category,'amount_fils':parseFils(amount),'date':dayKey(date),'reference':reference.trim(),
          }):null,child:const Text('Confirm recorded amount'))],
      )));
    if(data!=null&&mounted)await submit('record_cash',data);
  }

  Future<void> reverse(Map entry)async{
    String reason='';
    final result=await showDialog<String>(context:context,builder:(context)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
      title:const Text('Reverse incorrect entry'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('This corrects the recorded monthly result but keeps its history. It does not issue a refund.'),
        TextField(maxLength:150,onChanged:(v)=>update(()=>reason=v),decoration:const InputDecoration(labelText:'Correction reason')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),
        FilledButton(onPressed:reason.trim().isEmpty?null:()=>Navigator.pop(context,reason.trim()),child:const Text('Confirm correction'))])));
    if(result!=null&&mounted)await submit('reverse_cash',{'entry':entry['request_id'],'reference':result});
  }

  Widget access(Map data){
    final all=(data['companies'] as List? ?? []).whereType<Map>();
    final companies=all.where((c)=>'${c['legal_name']} ${c['id']}'.toLowerCase().contains(query.trim().toLowerCase())).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Choose who can use InfitBooks',style:Theme.of(context).textTheme.headlineSmall),
      const Text('Give complimentary access, end it, or record an independently verified bank subscription. Approve new companies first.'),
      const SizedBox(height:16),
      TextField(onChanged:(v)=>setState(()=>query=v),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),labelText:'Search company')),
      const SizedBox(height:10),Text('${companies.length} matching companies · first 100 loaded'),
      if(companies.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('No matching companies.')),
      for(final company in companies)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(company['legal_name']?.toString()??'Company',style:Theme.of(context).textTheme.titleLarge),
        Text('#${company['id']} · ${stateLabel(company['state'])}'),
        if(company['state']=='active')Text(company['plan_code']=='complete'?'Complete · AED 449/month':'Standard · AED 399/month'),
        if(company['live_billing_eligible']==true)const Text('Paid e-invoicing plan. Live service requires provider activation.'),
        if(company['access_ends_before']!=null) Text('Access ends before ${company['access_ends_before']} (UAE)'),
        if(company['has_grant']==true)const Text('Complimentary permission exists. Other access rules still apply.'),
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          if(company['state']!='active'&&company['state']!='billing_review')
            FilledButton.icon(onPressed:busy?null:()=>companyAction(company,'grant_free'),icon:const Icon(Icons.card_giftcard),label:Text(company['has_grant']==true?'Change free access':'Give free access')),
          if(company['has_grant']==true)
            OutlinedButton(onPressed:busy?null:()=>companyAction(company,'end_free'),child:const Text('End free access')),
          if(!{'active','billing_review','scheduled'}.contains(company['state']))
            OutlinedButton.icon(onPressed:busy?null:()=>companyAction(company,'record_bank_payment'),icon:const Icon(Icons.account_balance_outlined),label:const Text('Record bank payment')),
          if(!{'active','billing_review','scheduled'}.contains(company['state']))
            OutlinedButton.icon(onPressed:busy?null:()=>companyAction(company,'record_complete_bank_payment'),icon:const Icon(Icons.receipt_long_outlined),label:const Text('Record Complete payment (AED 449)')),
        ]),
      ]))),
    ]);
  }

  Widget accounts(Map data){
    final income=(data['income_fils'] as num?)??0,expense=(data['expense_fils'] as num?)??0;
    final entries=(data['entries'] as List? ?? []).whereType<Map>();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const ErpPageBanner(title:'My business accounts',description:'Only InfitBooks’ own recorded money in and operating costs. Customer accounting records are not included.',icon:Icons.account_balance_wallet_outlined),
      const SizedBox(height:12),
      Row(children:[
        IconButton(tooltip:'Previous month',onPressed:busy||month.year<=2020&&month.month==1?null:()=>moveMonth(-1),icon:const Icon(Icons.chevron_left)),
        Expanded(child:Text(dayKey(month).substring(0,7),textAlign:TextAlign.center,style:Theme.of(context).textTheme.titleLarge)),
        IconButton(tooltip:'Next month',onPressed:busy||!DateTime(month.year,month.month+1).isBefore(widget.today.add(const Duration(days:1)))?null:()=>moveMonth(1),icon:const Icon(Icons.chevron_right)),
      ]),
      LayoutBuilder(builder:(context,c){
        final items=[('Money received',money(income),InfitBrand.green),('Operating costs',money(expense),const Color(0xFF9D4F16)),('Recorded cash surplus / loss',money(income-expense),income>=expense?InfitBrand.green:Colors.red.shade800)];
        final width=c.maxWidth>=700?(c.maxWidth-24)/3:c.maxWidth;
        return Wrap(spacing:12,runSpacing:8,children:[for(final item in items)SizedBox(width:width,child:Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(item.$1),const SizedBox(height:6),FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text(item.$2,style:TextStyle(fontSize:26,fontWeight:FontWeight.bold,color:item.$3))),
        ]))))]);
      }),
      const SizedBox(height:8),
      const Text('Cash-based management estimate only. Not audited profit, tax reporting or bank balance. Unrecorded receipts, refunds, taxes and costs are not included.'),
      const SizedBox(height:14),
      Wrap(spacing:8,runSpacing:8,children:[
        FilledButton.icon(onPressed:busy?null:()=>recordMoney('income'),icon:const Icon(Icons.add),label:const Text('Money in')),
        OutlinedButton.icon(onPressed:busy?null:()=>recordMoney('expense'),icon:const Icon(Icons.remove),label:const Text('Money out')),
        OutlinedButton.icon(onPressed:busy?null:()=>showDialog<void>(context:context,builder:(_)=>const PricingPlanner()),icon:const Icon(Icons.calculate_outlined),label:const Text('Pricing planner')),
      ]),
      const SizedBox(height:16),Text('Recorded entries',style:Theme.of(context).textTheme.titleLarge),
      const Text('Latest 100 for this month. Totals include all non-reversed entries.'),
      if(entries.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('No entries recorded for this month.')),
      for(final entry in entries) Card(child:ListTile(
        title:Text(categories[entry['category']]??'Operating entry'),
        subtitle:Text('${entry['entry_date']} · ${entry['evidence_reference']}${entry['reversed']==true?' · Reversed':''}'),
        trailing:Text('${entry['kind']=='expense'?'-':'+'}${money(entry['amount_fils'])}',style:TextStyle(decoration:entry['reversed']==true?TextDecoration.lineThrough:null)),
        onTap:busy||entry['reversed']==true||entry['category']=='bank_subscription'?null:()=>reverse(entry),
      )),
    ]);
  }

  Widget activity(Map data){
    final rows=(data['activity'] as List? ?? []).whereType<Map>();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const ErpPageBanner(title:'Recent administrator activity',description:'Latest 100 recorded access, billing and account actions. No customer documents or credentials are displayed.',icon:Icons.history_rounded),
      const SizedBox(height:12),
      if(rows.isEmpty)const Text('No recorded activity.'),
      for(final row in rows)Card(child:ListTile(
        leading:const Icon(Icons.history),title:Text(switch(row['action']){
          'start_trial'=>'Free trial started','hold'=>'Access restricted','release_hold'=>'Access restored',_=>row['action']?.toString()??'Recorded action'}),
        subtitle:Text('${row['company_id']==null?'Business accounts':'Company #${row['company_id']}'} · ${row['created_at']}'),
      )),
    ]);
  }

  @override
  Widget build(BuildContext context)=>Scaffold(backgroundColor:ErpStyle.canvas,appBar:AppBar(
    leading:IconButton(tooltip:'Back to dashboard',onPressed:busy?null:widget.back,icon:const Icon(Icons.arrow_back)),
    title:Text(switch(widget.section){'access'=>'Customer access','accounts'=>'My accounts',_=>'Activity history'}),
    actions:[IconButton(tooltip:'Refresh',onPressed:busy?null:reload,icon:const Icon(Icons.refresh))]),
    body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1120),child:FutureBuilder<Map<String,dynamic>>(future:feed,builder:(context,s){
      if(s.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
      if(s.hasError||!s.hasData){
        return Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Could not load this section. No records have been assumed.'),TextButton(onPressed:reload,child:const Text('Try again')),
      ]));
      }
      final data=s.data!;
      return ListView(padding:const EdgeInsets.all(20),children:[
        if(notice!=null)Card(child:Padding(padding:const EdgeInsets.all(12),child:Text(notice!))),
        if(busy)const LinearProgressIndicator(),
        switch(widget.section){'access'=>access(data),'accounts'=>accounts(data),_=>activity(data)},
      ]);
    }))));
}

