import 'package:flutter/material.dart';
import 'maintenance_page.dart';
import 'infit_brand.dart';
import 'erp_theme.dart';

typedef OperationsCommand = Future<void> Function(
  int company, String action, int revision, String reason, String reference);

class OperationsPage extends StatefulWidget {
  const OperationsPage({super.key, required this.overview,
    required this.onRefresh, required this.onSignOut, required this.onCommand,this.onRegistration,this.onFounder,this.onRuntimeIncidents});
  final RuntimeLoader? onRuntimeIncidents;
  final VoidCallback? onRegistration;
  final ValueChanged<String>? onFounder;
  final Map<String, dynamic> overview;
  final Future<void> Function() onRefresh, onSignOut;
  final OperationsCommand onCommand;
  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  String section = 'overview';
  String query = '';
  final search = TextEditingController();
  String sort = 'name';
  int page = 0;
  static const pageSize = 10;

  @override
  void dispose() { search.dispose(); super.dispose(); }
  String filter = 'all';
  bool busy = false;
  String? notice;

  String money(Object? fils) => 'AED ${((fils is num ? fils : 0) / 100).toStringAsFixed(2)}';
  String label(Object? state) => switch (state) {
    'active' => 'Active',
    'complimentary' => 'Free access',
    'trial' => 'Trial',
    'grace' => 'Grace period',
    'billing_review' => 'Under review',
    'expired' => 'Expired',
    'scheduled' => 'Scheduled',
    'unsubscribed' => 'Not subscribed',
    _ => 'Unknown',
  };

  Future<void> change(Map company, String action) async {
    if (busy) return;
    String reference = '';
    String reason = action == 'start_trial' ? 'approved_trial' :
      action == 'release_hold' ? 'review_resolved' : 'payment_mismatch';
    final result = await showDialog<(String,String)>(context: context,
      builder: (context) => StatefulBuilder(builder: (context, setDialogState) {
        final title = switch (action) {
          'start_trial' => 'Start 14-day trial',
          'hold' => 'Restrict billing access',
          _ => 'Resolve billing review',
        };
        return AlertDialog(title: Text(title),
          content: SingleChildScrollView(child: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(company['legal_name']?.toString() ?? 'Company',
                style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(action == 'hold'
                ? 'Access will be restricted. Records will be retained. No payment is refunded.'
                : action == 'release_hold'
                  ? 'Only resolve this review after independently checking the evidence. Subscription rules still apply.'
                  : 'Confirm the owner has approved the trial. No automatic charge is created.'),
              if (action == 'hold') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value: reason,
                  decoration: const InputDecoration(labelText: 'Reason'),
                  items: const [
                    DropdownMenuItem(value:'payment_mismatch',child:Text('Payment mismatch')),
                    DropdownMenuItem(value:'refund_review',child:Text('Refund review')),
                    DropdownMenuItem(value:'dispute_review',child:Text('Dispute review')),
                    DropdownMenuItem(value:'customer_request',child:Text('Customer request')),
                  ], onChanged: (value) { if (value != null) setDialogState(() => reason = value); }),
              ],
              const SizedBox(height: 12),
              TextField(onChanged:(value)=>setDialogState(()=>reference=value),maxLength:150,
                decoration:const InputDecoration(labelText:'Approval or case reference',
                  helperText:'No passwords, card details or personal information.')),
            ]))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context),child:const Text('Cancel')),
            FilledButton(onPressed: reference.trim().isEmpty?null:() {
              final text=reference.trim();
              if (text.isNotEmpty) Navigator.pop(context,(reason,text));
            },child:const Text('Confirm')),
          ]);
      }));
    if (result == null || !mounted) return;
    setState(() { busy = true; notice = null; });
    try {
      await widget.onCommand((company['id'] as num).toInt(),action,
        action == 'start_trial' ? 0 : (company['hold_revision'] as num).toInt(),
        result.$1,result.$2);
      if (mounted) setState(() => notice = 'Operation recorded.');
      await widget.onRefresh();
    } catch (_) {
      if (mounted) setState(() => notice = 'Operation not confirmed. Refresh before retrying.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }


  static const _statuses = ['all','active','trial','complimentary','grace','billing_review','expired','scheduled','unsubscribed'];
  static const _titles = {
    'overview':'Overview','companies':'Companies','subscriptions':'Subscriptions','billing':'Billing overview',
    'requests':'Registration requests','access':'Customer access','accounts':'My accounts','activity':'Activity history','maintenance':'Bugs & errors',
  };
  static const _icons = {
    'overview':Icons.dashboard_outlined,'companies':Icons.business_outlined,
    'subscriptions':Icons.event_available_outlined,'billing':Icons.account_balance_wallet_outlined,
    'requests':Icons.person_add_alt_1_outlined,'access':Icons.card_giftcard,'accounts':Icons.account_balance_wallet_outlined,
    'activity':Icons.history,'maintenance':Icons.monitor_heart_outlined,
  };
  Map get summary => widget.overview['summary'] as Map? ?? {};
  List<Map> get companies => (widget.overview['companies'] as List? ?? []).whereType<Map>().toList();
  int count(String key) => (summary[key] as num?)?.toInt() ?? 0;
  bool get limited => count('total_companies') > companies.length;

  void navigate(String destination,{String status='all'}) {
    if (busy) return;
    if (const {'access','accounts','activity'}.contains(destination)) {widget.onFounder?.call(destination);return;}
    if (destination=='requests') { widget.onRegistration?.call(); return; }
    if (destination=='maintenance') {
      Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>MaintenancePage(loadRuntime:widget.onRuntimeIncidents)));
      return;
    }
    search.clear();
    setState(() {section=destination;filter=status;query='';page=0;notice=null;});
  }

  Future<void> refresh() async {
    if(busy)return;
    setState(()=>busy=true);
    try { await widget.onRefresh(); }
    catch (_) { if(mounted)setState(()=>notice='Unable to refresh. Please try again.'); }
    finally { if(mounted)setState(()=>busy=false); }
  }

  Color stateColor(Object? state) => switch(state) {
    'active'=>const Color(0xFF126A4B), 'trial'=>const Color(0xFF2563A8),
    'billing_review' || 'grace'=>const Color(0xFF996300),
    'expired'=>const Color(0xFFB33A3A), _=>InfitBrand.muted,
  };
  Widget statusBadge(Object? state) {
    final color=stateColor(state);
    return Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
      decoration:BoxDecoration(color:color.withAlpha(18),borderRadius:BorderRadius.circular(30)),
      child:Text(label(state),style:TextStyle(fontSize:12,fontWeight:FontWeight.w700,color:color)));
  }
  Widget panel(Widget child,{EdgeInsetsGeometry padding=const EdgeInsets.all(20)}) => Container(
    decoration:BoxDecoration(color:Colors.white,border:Border.all(color:InfitBrand.line),
      borderRadius:BorderRadius.circular(ErpStyle.radius),boxShadow:const [BoxShadow(color:Color(0x08102B36),blurRadius:14,offset:Offset(0,4))]),padding:padding,child:child);
  Widget heading(String title,String subtitle) => ErpPageBanner(title:title,description:subtitle,
    icon:section=='overview'?Icons.dashboard_outlined:section=='billing'?Icons.credit_card_outlined:Icons.business_outlined);
  Widget metric(String title,String value,IconData icon,Color color,{VoidCallback? onTap,String? note}) {
    final content=Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Container(padding:const EdgeInsets.all(9),
        decoration:BoxDecoration(color:color.withAlpha(20),borderRadius:BorderRadius.circular(10)),
        child:Icon(icon,color:color,size:22)),const Spacer(),
        if(onTap!=null)const Icon(Icons.arrow_outward,size:17,color:InfitBrand.muted)]),
      const SizedBox(height:15),FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,child:Text(value,style:TextStyle(fontSize:28,fontWeight:FontWeight.w800,letterSpacing:-.7,color:color))),
      const SizedBox(height:3),Text(title,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600,color:InfitBrand.muted)),
      if(note!=null)...[const SizedBox(height:5),Text(note,style:const TextStyle(fontSize:11,color:InfitBrand.muted))],
    ]);
    return Material(color:Colors.white,borderRadius:BorderRadius.circular(14),
      child:InkWell(borderRadius:BorderRadius.circular(14),onTap:busy?null:onTap,
        child:panel(content,padding:const EdgeInsets.all(16))));
  }
  Widget tiles(List<Widget> items) => LayoutBuilder(builder:(context,c){
    final columns=c.maxWidth>=1000?4:c.maxWidth>=560?2:1;
    return Wrap(spacing:14,runSpacing:14,children:[
      for(final item in items)SizedBox(width:(c.maxWidth-14*(columns-1))/columns,child:item),
    ]);
  });

  Widget navigation({bool drawer=false}) => Container(decoration:const BoxDecoration(gradient:LinearGradient(colors:[ErpStyle.sidebar,ErpStyle.navy],begin:Alignment.topCenter,end:Alignment.bottomCenter)),
    width:drawer?290:248,child:SafeArea(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Padding(padding:EdgeInsets.fromLTRB(22,26,22,8),child:InfitWordmark(dark:true)),
      const Padding(padding:EdgeInsets.fromLTRB(24,0,22,24),
        child:Text('Administrator workspace',style:TextStyle(color:Color(0xFFB9D1C5),fontSize:12))),
      Expanded(child:ListView(padding:const EdgeInsets.symmetric(horizontal:12),children:[
        for(final id in _titles.keys)
          if((id!='requests'||widget.onRegistration!=null)&&(!const {'access','accounts','activity'}.contains(id)||widget.onFounder!=null))
            Padding(padding:const EdgeInsets.only(bottom:5),child:ListTile(
              key:ValueKey('admin-nav-$id'),
              shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10)),
              selected:section==id,selectedTileColor:ErpStyle.selected,
              textColor:const Color(0xFFD5E5DC),iconColor:const Color(0xFFD5E5DC),
              selectedColor:InfitBrand.lime,leading:Icon(_icons[id],size:21),
              title:Text(_titles[id]!,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600)),
              onTap:busy?null:(){if(drawer)Navigator.pop(context);navigate(id);},
            )),
      ])),
      const Divider(color:Color(0xFF41636B),height:1),
      Padding(padding:const EdgeInsets.all(14),child:ListTile(
        leading:const Icon(Icons.logout,color:Colors.white70),
        title:const Text('Sign out',style:TextStyle(color:Colors.white)),
        onTap:busy?null:widget.onSignOut)),
    ])));

  Widget overviewPage() {
    final total=count('total_companies');
    final known=<({String state,int quantity})>[
      (state:'active',quantity:count('paid_active')),(state:'trial',quantity:count('trials')),
      (state:'grace',quantity:count('grace')),(state:'billing_review',quantity:count('billing_review')),
      (state:'expired',quantity:count('expired')),
    ];
    final other=total-known.fold<int>(0,(sum,item)=>sum+item.quantity);
    final mix=[...known,if(other>0)(state:'other',quantity:other)];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      heading('Business overview','Monitor customer access, subscriptions and recorded billing.'),
      const SizedBox(height:20),
      tiles([
        metric('Managed companies','$total',Icons.business_outlined,InfitBrand.green,onTap:()=>navigate('companies')),
        metric('Active subscriptions','${count('paid_active')}',Icons.check_circle_outline,InfitBrand.green,onTap:()=>navigate('subscriptions',status:'active')),
        metric('Free trials','${count('trials')}',Icons.hourglass_top, const Color(0xFF2563A8),onTap:()=>navigate('subscriptions',status:'trial')),
        metric('Billing reviews','${count('billing_review')}',Icons.flag_outlined,const Color(0xFF996300),onTap:()=>navigate('subscriptions',status:'billing_review')),
      ]),
      const SizedBox(height:20),
      LayoutBuilder(builder:(context,c){
        final cards=<Widget>[
          panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Subscription breakdown',style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:5),const Text('Current access status',style:TextStyle(color:InfitBrand.muted,fontSize:12)),
            const SizedBox(height:20),
            if(total==0)const Text('No managed companies yet.')
            else ...[
              ClipRRect(borderRadius:BorderRadius.circular(8),child:SizedBox(height:16,child:Row(children:[
                for(final item in mix)if(item.quantity>0)Expanded(flex:item.quantity,
                  child:Container(color:stateColor(item.state))),
              ]))),
              const SizedBox(height:16),
              for(final item in mix) Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(children:[
                Container(width:10,height:10,decoration:BoxDecoration(shape:BoxShape.circle,color:stateColor(item.state))),
                const SizedBox(width:9),Expanded(child:Text(item.state=='other'?'Other access states':label(item.state))),
                Text('${item.quantity}',style:const TextStyle(fontWeight:FontWeight.w700)),
              ])),
            ],
          ])),
          panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Action centre',style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:7),
            if(widget.onRegistration!=null) _actionRow(Icons.person_add_alt_1_outlined,'Registration requests','Review new company applications',()=>navigate('requests')),
            if(widget.onFounder!=null)...[
              _actionRow(Icons.card_giftcard,'Customer access','Give free access or record bank payments',()=>navigate('access')),
              _actionRow(Icons.account_balance_wallet_outlined,'My accounts','Record money in and costs',()=>navigate('accounts')),
            ],
            _actionRow(Icons.event_available_outlined,'Start a free trial','Start a trial for unsubscribed companies',()=>navigate('subscriptions',status:'unsubscribed')),
            _actionRow(Icons.flag_outlined,'Billing reviews','${count('billing_review')} companies under review',()=>navigate('subscriptions',status:'billing_review')),
            _actionRow(Icons.timer_outlined,'Expired subscriptions','${count('expired')} expired accounts',()=>navigate('subscriptions',status:'expired')),
            _actionRow(Icons.monitor_heart_outlined,'Bugs & errors','Review detected problems and repair progress',()=>navigate('maintenance')),
          ])),
        ];
        return c.maxWidth>=760?Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Expanded(child:cards[0]),const SizedBox(width:16),Expanded(child:cards[1])]):
          Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[cards[0],const SizedBox(height:16),cards[1]]);
      }),
      const SizedBox(height:20),
      panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Billing snapshot',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:12),
        Wrap(spacing:28,runSpacing:16,children:[
          _amount('Active monthly plan value',widget.overview['active_plan_value_fils']),
          _amount('Recorded paid periods',widget.overview['recorded_paid_periods_fils']),
        ]),
        const SizedBox(height:10),
        const Text('Recorded payments are not net revenue or bank balances.',style:TextStyle(fontSize:12,color:InfitBrand.muted)),
        TextButton(onPressed:busy?null:()=>navigate('billing'),child:const Text('View billing overview')),
      ])),
    ]);
  }
  Widget _actionRow(IconData icon,String title,String subtitle,VoidCallback action) => ListTile(
    contentPadding:EdgeInsets.zero,leading:Icon(icon,color:InfitBrand.green),
    title:Text(title,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:13)),
    subtitle:Text(subtitle,style:const TextStyle(fontSize:12)),
    trailing:const Icon(Icons.chevron_right,size:20),onTap:busy?null:action);
  Widget _amount(String name,Object? value)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(name,style:const TextStyle(fontSize:12,color:InfitBrand.muted)),
    Text(money(value),style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800)),
  ]);

  Widget billingPage()=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    heading('Billing overview','Review the subscription ledger totals and billing exceptions.'),
    const SizedBox(height:20),
    tiles([
      metric('Standard monthly price',money(widget.overview['monthly_price_fils']),Icons.sell_outlined,InfitBrand.green),
      if(widget.overview['complete_monthly_price_fils']!=null)
        metric('Complete monthly price',money(widget.overview['complete_monthly_price_fils']),Icons.receipt_long_outlined,InfitBrand.green),
      if(summary.containsKey('active_standard'))
        metric('Standard subscribers','${count('active_standard')}',Icons.people_outline,InfitBrand.green),
      if(summary.containsKey('active_complete'))
        metric('Complete subscribers','${count('active_complete')}',Icons.people_outline,InfitBrand.green),
      metric('Active monthly plan value',money(widget.overview['active_plan_value_fils']),Icons.trending_up,InfitBrand.green),
      metric('Recorded paid periods',money(widget.overview['recorded_paid_periods_fils']),Icons.receipt_long_outlined, const Color(0xFF2563A8)),
      metric('Billing reviews','${count('billing_review')}',Icons.flag_outlined,const Color(0xFF996300),onTap:()=>navigate('subscriptions',status:'billing_review')),
    ]),const SizedBox(height:20),
    panel(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Container(width:42,height:42,decoration:BoxDecoration(color:ErpStyle.mint,borderRadius:BorderRadius.circular(12)),child:const Icon(Icons.fact_check_outlined,color:ErpStyle.brand)),const SizedBox(width:12),Expanded(child:Text('Payment reconciliation',style:Theme.of(context).textTheme.titleLarge))]),
      const SizedBox(height:8),
      const Text('These are recorded subscription amounts, not Stripe payouts, net revenue or bank balances. Payment recording and refunds require separately verified provider evidence; this screen does not collect or refund money.'),
      const SizedBox(height:10),Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:ErpStyle.cool,borderRadius:BorderRadius.circular(12)),child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.lock_outline,color:ErpStyle.brand,size:20),SizedBox(width:10),Expanded(child:Text('Stripe payment verification is separate from this ledger. Only confirmed billing records should affect customer access.'))])),
      const SizedBox(height:12),
      OutlinedButton.icon(onPressed:busy?null:()=>navigate('subscriptions',status:'billing_review'),
        icon:const Icon(Icons.flag_outlined),label:const Text('Review billing exceptions')),
    ])),
  ]);

  List<Map> get matching {
    final term=query.trim().toLowerCase();
    final result=companies.where((c)=>(filter=='all'||c['state']==filter)&&
      ('${c['legal_name']} ${c['id']}').toLowerCase().contains(term)).toList();
    result.sort((a,b){
      final int compared=switch(sort) {
        'id'=>(b['id'] as num).compareTo(a['id'] as num),
        'expiry'=>(a['access_ends_before']?.toString()??'9999').compareTo(b['access_ends_before']?.toString()??'9999'),
        _=>(a['legal_name']?.toString()??'').toLowerCase().compareTo((b['legal_name']?.toString()??'').toLowerCase()),
      };
      return compared!=0?compared:(a['id'] as num).compareTo(b['id'] as num);
    });
    return result;
  }

  Widget companyActions(Map company)=>Wrap(spacing:6,runSpacing:6,children:[
    if(company['state']=='unsubscribed')
      FilledButton(onPressed:busy?null:()=>change(company,'start_trial'),child:const Text('Start trial')),
    if(company['state']=='billing_review')
      OutlinedButton(onPressed:busy?null:()=>change(company,'release_hold'),child:const Text('Resolve review'))
    else
      OutlinedButton(onPressed:busy?null:()=>change(company,'hold'),child:const Text('Billing review')),
  ]);

  Widget companyTable(List<Map> items)=>LayoutBuilder(builder:(context,c){
    if(c.maxWidth<900){
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for(final company in items) Padding(padding:const EdgeInsets.only(bottom:12),child:panel(
        Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(company['legal_name']?.toString()??'Company',style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:5),Text('Company #${company['id']} · ${company['active_members']??0} active members'),
          const SizedBox(height:8),statusBadge(company['state']),
          if(company['access_ends_before']!=null)Padding(padding:const EdgeInsets.only(top:8),
            child:Text('Access ends before ${company['access_ends_before']} (UAE)')),
          const SizedBox(height:12),companyActions(company),
        ]),padding:const EdgeInsets.all(15))),
    ]);
    }
    return panel(SizedBox(width:c.maxWidth,child:DataTable(
      horizontalMargin:12,columnSpacing:14,showBottomBorder:false,
      dataRowMinHeight:64,dataRowMaxHeight:112,
      headingRowColor:const WidgetStatePropertyAll(ErpStyle.cool),
      columns:const [DataColumn(label:Text('Company')),DataColumn(label:Text('Status')),
        DataColumn(label:Text('Members'),numeric:true),DataColumn(label:Text('Access ends before')),
        DataColumn(label:Text('Actions'))],
      rows:[for(final company in items)DataRow(cells:[
        DataCell(SizedBox(width:160,child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(company['legal_name']?.toString()??'Company',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700)),
          Text('#${company['id']}',style:const TextStyle(fontSize:11,color:InfitBrand.muted)),
        ]))),DataCell(statusBadge(company['state'])),DataCell(Text('${company['active_members']??0}')),
        DataCell(Text(company['access_ends_before']?.toString()??'—')),
        DataCell(SizedBox(width:190,child:companyActions(company))),
      ])],
    )),padding:EdgeInsets.zero);
  });

  Widget directoryPage(){
    final list=matching;
    final pages=list.isEmpty?1:(list.length+pageSize-1)~/pageSize;
    final current=page.clamp(0,pages-1).toInt();
    final shown=list.skip(current*pageSize).take(pageSize).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      heading(section=='companies'?'Companies':'Subscriptions',
        section=='companies'?'Find managed companies and review their access.':'Manage free trials and billing access.'),
      const SizedBox(height:18),
      panel(Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Wrap(spacing:12,runSpacing:12,crossAxisAlignment:WrapCrossAlignment.center,children:[
          SizedBox(width:300,child:TextField(controller:search,onChanged:(v)=>setState((){query=v;page=0;}),
            decoration:InputDecoration(prefixIcon:const Icon(Icons.search),labelText:'Search company or ID',
              suffixIcon:query.isEmpty?null:IconButton(tooltip:'Clear search',onPressed:(){search.clear();setState((){query='';page=0;});},icon:const Icon(Icons.close))))),
          DropdownButton<String>(borderRadius:const BorderRadius.all(Radius.circular(12)),dropdownColor:Colors.white,menuMaxHeight:360,value:sort,items:const [
            DropdownMenuItem(value:'name',child:Text('Name A–Z')),
            DropdownMenuItem(value:'id',child:Text('Newest ID')),
            DropdownMenuItem(value:'expiry',child:Text('Access expiry')),
          ],onChanged:(v){if(v!=null)setState((){sort=v;page=0;});}),
        ]),
        const SizedBox(height:12),
        Wrap(spacing:7,runSpacing:7,children:[
          for(final state in _statuses)ChoiceChip(label:Text(state=='all'?'All':label(state)),selected:filter==state,
            onSelected:(_)=>setState((){filter=state;page=0;})),
        ]),
      ])),
      const SizedBox(height:12),
      Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:8,children:[
        Text('${list.length} matching ${list.length==1?'company':'companies'}${limited?' (loaded first ${companies.length} of ${count('total_companies')})':''}',
          style:const TextStyle(color:InfitBrand.muted,fontSize:12)),
        if(list.isNotEmpty)Row(mainAxisSize:MainAxisSize.min,children:[
          Text('${current*pageSize+1}–${current*pageSize+shown.length} of ${list.length}'),
          IconButton(tooltip:'Previous page',onPressed:current==0?null:()=>setState(()=>page=current-1),icon:const Icon(Icons.chevron_left)),
          IconButton(tooltip:'Next page',onPressed:current+1>=pages?null:()=>setState(()=>page=current+1),icon:const Icon(Icons.chevron_right)),
        ]),
      ]),
      const SizedBox(height:10),
      if(shown.isEmpty)panel(const Padding(padding:EdgeInsets.all(12),child:Center(child:Text('No matching companies.'))))
      else companyTable(shown),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final wide=MediaQuery.sizeOf(context).width>=1050;
    return Scaffold(
      backgroundColor:ErpStyle.canvas,
      drawer:wide?null:Drawer(child:navigation(drawer:true)),
      body:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(wide)navigation(),
        Expanded(child:Column(children:[
          Material(color:Colors.white,child:SafeArea(bottom:false,child:Padding(
            padding:const EdgeInsets.symmetric(horizontal:14,vertical:8),
            child:Row(children:[
              if(!wide)Builder(builder:(context)=>IconButton(tooltip:'Open admin navigation',
                onPressed:busy?null:()=>Scaffold.of(context).openDrawer(),icon:const Icon(Icons.menu))),
              Expanded(child:Text(_titles[section]!,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:16))),
              if(widget.overview['as_of']!=null&&wide)Text('As of ${widget.overview['as_of']} · UAE',style:const TextStyle(fontSize:12,color:InfitBrand.muted)),
              const SizedBox(width:8),
              IconButton(tooltip:'Refresh overview',onPressed:busy?null:refresh,icon:const Icon(Icons.refresh)),
              const SizedBox(width:5),const Icon(Icons.admin_panel_settings_outlined,color:InfitBrand.green),
            ]),
          ))),
          if(busy)const LinearProgressIndicator(),
          Expanded(child:ListView(key:ValueKey('admin-page-$section'),padding:EdgeInsets.all(wide?28:16),children:[
            if(notice!=null)Padding(padding:const EdgeInsets.only(bottom:12),child:panel(Text(notice!))),
            switch(section){'overview'=>overviewPage(),'billing'=>billingPage(),_=>directoryPage()},
          ])),
        ])),
      ]),
    );
  }
}


