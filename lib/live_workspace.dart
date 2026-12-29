import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'workspace_tour.dart';
import 'company_settings.dart';
import 'records_workspace.dart';
import 'payments_workspace.dart';
import 'expenses_workspace.dart';
import 'report_workspace.dart';
import 'erp_theme.dart';
import 'infit_brand.dart';
import 'einvoicing_workspace.dart';
import 'mfa_setup.dart';
import 'subscription_page.dart';

enum ErpModule {
  dashboard('Dashboard', Icons.dashboard_outlined),
  projects('Projects', Icons.folder_outlined),
  customers('Customers', Icons.groups_outlined),
  finance('Finance', Icons.account_balance_wallet_outlined),
  expenses('Expenses', Icons.receipt_long_outlined),
  einvoicing('E-Invoicing', Icons.fact_check_outlined),
  reports('Reports', Icons.bar_chart_outlined),
  settings('Settings', Icons.settings_outlined);
  const ErpModule(this.label, this.icon);
  final String label;
  final IconData icon;
}

class LiveWorkspace extends StatefulWidget {
  const LiveWorkspace({
    super.key, required this.displayName, required this.companies,
    required this.onSignOut, required this.onRefreshAccess, this.tourUserId, this.subscriptionStatus, this.companyCatalog=const [],this.initialCompanyId,this.onCompanySelected,this.onCreateCompany, this.reportLoader=loadFinancialReport, this.dashboardLoader=loadDashboardReport,
  });
  final String displayName;
  final String? tourUserId;
  final Map<String,dynamic>? subscriptionStatus;
  final List<Map<String,dynamic>> companyCatalog;
  final int? initialCompanyId;
  final ValueChanged<int>? onCompanySelected;
  final Future<Map<String,dynamic>> Function(String legal,String short)? onCreateCompany;
  final ReportLoader reportLoader, dashboardLoader;
  final List<Map<String, dynamic>> companies;
  final Future<void> Function() onSignOut, onRefreshAccess;
  @override
  State<LiveWorkspace> createState() => _LiveWorkspaceState();
}

class _LiveWorkspaceState extends State<LiveWorkspace> {
  ErpModule selected = ErpModule.dashboard;
  late List<Map<String,dynamic>> companies;
  late int companyId;
  @override
  void initState() {
    super.initState();
    companies = widget.companies.map((c) => Map<String,dynamic>.from(c)).toList();
    companyId = companies.any((c)=>c['id']==widget.initialCompanyId)?widget.initialCompanyId!:companies.first['id'] as int;
    WidgetsBinding.instance.addPostFrameCallback((_) => maybeShowTour());
  }
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _companyTourKey = GlobalKey();
  final _menuTourKey = GlobalKey();
  final _navTourKeys = {for(final module in ErpModule.values) module: GlobalKey()};
  final _drawerTourKeys = {for(final module in ErpModule.values) module: GlobalKey()};
  int? _tourIndex;
  int _tourRequest = 0;
  bool _drawerOpen = false;
  final _dismissedTours = <String>{};

  String? get _tourStorageKey {
    final user = widget.tourUserId;
    return user == null || user.isEmpty ? null : workspaceTourStorageKey(user, companyId);
  }

  Future<void> maybeShowTour() async {
    if (!mounted) return;
    final request = ++_tourRequest;
    final key = _tourStorageKey;
    if (key == null || _dismissedTours.contains(key)) return;
    var dismissed = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      dismissed = prefs.getBool(key) ?? false;
    } catch (_) {
      // The tour is optional even if device preferences are unavailable.
    }
    if (!mounted || request != _tourRequest || _tourStorageKey != key ||
        dismissed || _dismissedTours.contains(key) ||
        ModalRoute.of(context)?.isCurrent != true || _tourIndex != null) {
      return;
    }
    setState(() => _tourIndex = 0);
  }

  void _startTour() {
    ++_tourRequest;
    if (_drawerOpen) _scaffoldKey.currentState?.closeDrawer();
    setState(() => _tourIndex = 0);
  }

  Future<void> _finishTour() async {
    final key = _tourStorageKey;
    ++_tourRequest;
    if (key != null) _dismissedTours.add(key);
    if (_drawerOpen) _scaffoldKey.currentState?.closeDrawer();
    setState(() => _tourIndex = null);
    if (key != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(key, true);
      } catch (_) {
        // Dismissal still applies for the current workspace session.
      }
    }
  }

  void _nextTour() {
    final index = _tourIndex;
    if (index == null) return;
    if (index == workspaceTourSteps.length - 1) {
      _finishTour();
    } else {
      setState(() => _tourIndex = index + 1);
    }
  }

  void _previousTour() {
    final index = _tourIndex;
    if (index == null || index == 0) return;
    if (index <= 2 && _drawerOpen) _scaffoldKey.currentState?.closeDrawer();
    setState(() => _tourIndex = index - 1);
  }

  Widget _tourLayer(bool wide) {
    final index = _tourIndex!;
    final moduleName = workspaceTourSteps[index].module;
    final module = moduleName == null ? null :
        ErpModule.values.firstWhere((m) => m.name == moduleName);
    final menuFirst = module != null && !wide && !_drawerOpen;
    final target = index == 1 ? _companyTourKey :
        module == null ? null : menuFirst ? _menuTourKey :
        wide ? _navTourKeys[module] : _drawerTourKeys[module];
    return WorkspaceTourLayer(
      index: index,
      displayName: widget.displayName,
      targetKey: target,
      targetHint: module == null ? null : menuFirst
          ? 'Click the highlighted menu to find ${module.label}.'
          : 'Click the highlighted ${module.label} button, or select Next.',
      onTargetTap: module == null ? null : () {
        if (menuFirst) {
          _scaffoldKey.currentState?.openDrawer();
        } else {
          if (_drawerOpen) _scaffoldKey.currentState?.closeDrawer();
          navigate(module);
          _nextTour();
        }
      },
      onNext: _nextTour,
      onBack: _previousTour,
      onSkip: _finishTour,
    );
  }
  Map<String,dynamic> get company => companies.firstWhere((c) => c['id'] == companyId);
  void updateCompany(Map<String,dynamic> profile) {
    if (!mounted) return;
    setState(() {
      companies = companies.map((c) => c['id'] == profile['id'] ? {...c,...profile} : c).toList();
    });
  }
  bool collapsed=false;
  String? initialProjectId;
  void navigate(ErpModule item){
    if(selected==item)return;
    setState((){selected=item;initialProjectId=null;});
  }
  Widget navAction({Key? key,required String title,required IconData icon,required VoidCallback onTap,bool compact=false,bool active=false}){
    return Padding(key:key,padding:const EdgeInsets.symmetric(vertical:3),child:Tooltip(
      message:title,child:Semantics(selected:active,button:true,child:Material(
        color:active?ErpStyle.selected:Colors.transparent,borderRadius:BorderRadius.circular(11),
        child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(11),
          hoverColor:const Color(0x22FFFFFF),focusColor:const Color(0x33FFFFFF),
          child:Padding(padding:EdgeInsets.symmetric(horizontal:compact?0:12,vertical:14),child:Row(
            mainAxisAlignment:compact?MainAxisAlignment.center:MainAxisAlignment.start,
            children:[
              Icon(icon,size:21,color:active?InfitBrand.lime:const Color(0xFFD1E2D7)),
              if(!compact)...[const SizedBox(width:12),Expanded(child:Text(title,style:TextStyle(color:active?Colors.white:const Color(0xFFE4EEE8),fontWeight:active?FontWeight.w700:FontWeight.w400,fontSize:14)))],
            ],
          )),
        ),
      )),
    ));
  }
  Widget navigation(BuildContext context,{bool close=false,bool compact=false}){
    return Container(decoration:const BoxDecoration(gradient:LinearGradient(colors:[ErpStyle.sidebar,ErpStyle.navy],begin:Alignment.topCenter,end:Alignment.bottomCenter)),child:SafeArea(child:LayoutBuilder(builder:(context,c){
      return SingleChildScrollView(child:ConstrainedBox(
        constraints:BoxConstraints(minHeight:c.maxHeight),
        child:IntrinsicHeight(child:Padding(padding:const EdgeInsets.fromLTRB(12,20,12,12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(mainAxisAlignment:compact?MainAxisAlignment.center:MainAxisAlignment.start,children:[
            if(compact)const InfitMark(dark:true,size:36) else const Expanded(child:InfitWordmark(dark:true,size:25)),
          ]),
          const SizedBox(height:24),
          if(!compact)const Padding(padding:EdgeInsets.only(left:12,bottom:7),child:Text('WORKSPACE',style:TextStyle(color:Color(0xFFC2D7CB),fontSize:11,fontWeight:FontWeight.w700,letterSpacing:1.2))),
          for(final item in ErpModule.values)navAction(key:close?_drawerTourKeys[item]:_navTourKeys[item],title:item.label,icon:item.icon,active:item==selected,compact:compact,onTap:(){
            if(close)Navigator.pop(context);
            navigate(item);
          }),
          const Spacer(),
          const SizedBox(height:24),
          const Divider(color:Color(0xFF41636B)),
          const SizedBox(height:10),
          if(!compact)Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),child:Row(children:[
            const CircleAvatar(radius:18,backgroundColor:ErpStyle.selected,foregroundColor:Colors.white,child:Icon(Icons.person_outline,size:20)),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(widget.displayName,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700)),
              const Text('Administrator',style:TextStyle(color:Color(0xFFC2D7CB),fontSize:12)),
            ])),
          ])),
          if(currentSubscription!=null)navAction(title:'Subscription',icon:Icons.workspace_premium_outlined,compact:compact,onTap:(){
            if(close)Navigator.pop(context);
            openSubscription();
          }),
          navAction(title:'Take a tour',icon:Icons.explore_outlined,compact:compact,onTap:(){
            _startTour();
          }),
          navAction(title:'Refresh workspace',icon:Icons.verified_user_outlined,compact:compact,onTap:(){if(close)Navigator.pop(context);widget.onRefreshAccess();}),
          if(mfaSetupTestEnabled)navAction(title:'Two-step verification',icon:Icons.security,compact:compact,onTap:(){
            if(close)Navigator.pop(context);
            Navigator.of(this.context).push<void>(MaterialPageRoute(builder:(_)=>const MfaSetupPage())).then((_){if(mounted)widget.onRefreshAccess();});
          }),
          navAction(title:'Sign out',icon:Icons.logout,compact:compact,onTap:(){if(close)Navigator.pop(context);widget.onSignOut();}),
        ]))),
      ));
    })));
  }
  Map<String,dynamic>? get currentSubscription {
    final row=widget.companyCatalog.where((r)=>r['id']==companyId).firstOrNull;
    if(row!=null){final value=row['subscription'];return value is Map?Map<String,dynamic>.from(value):null;}
    final status=widget.subscriptionStatus;
    return status!=null&&(status['company_id']==null||status['company_id']==companyId)?status:null;
  }
  List<Map<String,dynamic>> get companyOptions=>[
    ...companies,
    ...widget.companyCatalog.where((r)=>r['can_access']!=true&&!companies.any((c)=>c['id']==r['id'])),
  ];
  Widget companySwitcher()=>ConstrainedBox(key:_companyTourKey,constraints:const BoxConstraints(maxWidth:328),child:Container(
    padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),
    decoration:BoxDecoration(color:Colors.white,border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(14)),
    child:Row(children:[
      Container(width:34,height:34,decoration:BoxDecoration(color:ErpStyle.mint,borderRadius:BorderRadius.circular(10)),child:const Icon(Icons.business_outlined,color:ErpStyle.brand,size:20)),
      const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        const Text('ACTIVE COMPANY',style:TextStyle(fontSize:9,fontWeight:FontWeight.w700,letterSpacing:0.8,color:ErpStyle.muted)),
        DropdownButtonHideUnderline(child:DropdownButton<int>(
          key:const ValueKey('company-switcher'),
          value:companyId,isExpanded:true,isDense:true,
          borderRadius:BorderRadius.circular(12),dropdownColor:Colors.white,menuMaxHeight:360,
          icon:const Icon(Icons.expand_more),
          style:const TextStyle(fontSize:14,color:ErpStyle.ink,fontWeight:FontWeight.w700),
          items:companyOptions.map((c)=>DropdownMenuItem<int>(value:c['id'] as int,child:Text(c['can_access']==false?"${c['short_name']} · Billing required":c['short_name'] as String,overflow:TextOverflow.ellipsis))).toList(),
          onChanged:(value){
            if(value!=null&&value!=companyId){
              if(!companies.any((c)=>c['id']==value)){
                final row=widget.companyCatalog.firstWhere((c)=>c['id']==value);
                openCompanyBilling(row);return;
              }
              widget.onCompanySelected?.call(value);
              setState((){companyId=value;initialProjectId=null;_tourIndex=null;});
              maybeShowTour();
            }
          },
        )),
      ])),
      const SizedBox(width:6),
      Container(height:30,width:1,color:ErpStyle.line),
      IconButton(tooltip:'Add company',onPressed:showAddCompany,icon:const Icon(Icons.add_circle_outline,color:ErpStyle.brand,size:22)),
    ]),
  ));
  Future<void> showAddCompany() async {
    final create=widget.onCreateCompany;
    if(create==null){
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Add a company'),
        content:const Text('Company registration is not available in this workspace.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]));
      return;
    }
    final row=await showDialog<Map<String,dynamic>>(context:context,barrierDismissible:false,
      builder:(_)=>_AddCompanyDialog(create:create));
    if(row==null||!mounted)return;
    await openCompanyBilling(row);
  }
  Future<void> openCompanyBilling(Map<String,dynamic> row) async{
    final status=row['subscription'];
    if(status is! Map||!mounted)return;
    final companyStatus={...Map<String,dynamic>.from(status),'company_name':row['legal_name']};
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(routeContext)=>SubscriptionPage(
      status:companyStatus,checkoutFirst:true,onRefresh:()async{
        Navigator.of(routeContext).pop();
      },
    )));
    if(mounted)await widget.onRefreshAccess();
  }
  void openSubscription(){
    final status=currentSubscription;
    if(status==null)return;
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>SubscriptionPage(
      status:status,checkoutFirst:true,onRefresh:()async{
        Navigator.of(context).pop();
        await widget.onRefreshAccess();
      },
    )));
  }
  Widget header(bool wide)=>Container(
    decoration:const BoxDecoration(color:Colors.white,border:Border(bottom:BorderSide(color:ErpStyle.line))),
    padding:EdgeInsets.symmetric(horizontal:wide?24:16,vertical:12),
    child:wide?Row(children:[
      IconButton(tooltip:collapsed?'Expand sidebar':'Collapse sidebar',onPressed:()=>setState(()=>collapsed=!collapsed),icon:Icon(collapsed?Icons.menu_open:Icons.menu)),
      const SizedBox(width:8),
      Expanded(child:Text('Workspace / ${selected.label}',style:const TextStyle(color:ErpStyle.muted,fontSize:13))),
      if(currentSubscription!=null)OutlinedButton.icon(onPressed:openSubscription,icon:const Icon(Icons.workspace_premium_outlined),label:const Text('Plans & billing')),
      const SizedBox(width:16),companySwitcher(),
    ]):Align(alignment:Alignment.centerLeft,child:companySwitcher()),
  );
  String get description=>switch(selected){
    ErpModule.dashboard=>'Your business at a glance.',
    ErpModule.projects=>'Manage project documents, work and billing.',
    ErpModule.customers=>'Manage customer information and accounts.',
    ErpModule.finance=>'Track payments, allocations and statements.',
    ErpModule.expenses=>'Manage administrative and material expenses.',
    ErpModule.einvoicing=>'Manage electronic invoices and your service provider.',
    ErpModule.reports=>'Review business performance and financial summaries.',
    ErpModule.settings=>'Manage company information, numbering and services.',
  };
  Widget moduleContent(){
    if(selected==ErpModule.einvoicing)return EInvoicingWorkspace(key:ValueKey('$companyId-einvoicing'),companyId:companyId,companyName:company['legal_name']?.toString()??'',onOpenCompanySettings:()=>navigate(ErpModule.settings));
    if(selected==ErpModule.settings)return CompanySettings(key:ValueKey(companyId),companyId:companyId,onSaved:updateCompany);
    if(selected==ErpModule.projects||selected==ErpModule.customers)return RecordsWorkspace(key:ValueKey('$companyId-${selected.name}'),companyId:companyId,projectsMode:selected==ErpModule.projects,initialProjectId:initialProjectId,onOpenProject:(id)=>setState((){initialProjectId=id;selected=ErpModule.projects;}));
    if(selected==ErpModule.finance)return PaymentsWorkspace(key:ValueKey('$companyId-finance'),companyId:companyId);
    if(selected==ErpModule.expenses)return ExpensesWorkspace(key:ValueKey('$companyId-expenses'),companyId:companyId);
    return FinancialWorkspace(
      key:ValueKey('$companyId-${selected.name}'),companyId:companyId,companyName:company['legal_name'] as String,
      reportMode:selected==ErpModule.reports,loader:selected==ErpModule.dashboard?widget.dashboardLoader:widget.reportLoader,
      onNavigate:(name)=>navigate(ErpModule.values.firstWhere((m)=>m.name==name)),
    );
  }
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,constraints){
    final wide=constraints.maxWidth>=ErpStyle.desktopBreakpoint;
    return Stack(fit:StackFit.expand,children:[
      ExcludeFocus(excluding:_tourIndex!=null,child:ExcludeSemantics(excluding:_tourIndex!=null,child:Scaffold(
      key:_scaffoldKey,
      appBar:wide?null:AppBar(title:const InfitWordmark(size:22),
        actions:[if(currentSubscription!=null)IconButton(tooltip:'Manage plan',onPressed:openSubscription,icon:const Icon(Icons.workspace_premium_outlined))],
        leading:Builder(builder:(context)=>IconButton(
          key:_menuTourKey,
          tooltip:MaterialLocalizations.of(context).openAppDrawerTooltip,
          onPressed:()=>Scaffold.of(context).openDrawer(),
          icon:const Icon(Icons.menu),
        )),
      ),
      drawer:wide?null:Drawer(child:Builder(builder:(drawerContext)=>navigation(drawerContext,close:true))),
      onDrawerChanged:(open){if(mounted)setState(()=>_drawerOpen=open);},
      body:Row(children:[
        if(wide)SizedBox(key:const ValueKey('desktop-sidebar'),width:collapsed?ErpStyle.railWidth:ErpStyle.sidebarWidth,child:navigation(context,compact:collapsed)),
        Expanded(key:const ValueKey('live-module-content'),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          header(wide),
          Expanded(child:SingleChildScrollView(
            key:ValueKey('workspace-scroll-$companyId-${selected.name}'),
            padding:EdgeInsets.fromLTRB(wide?ErpStyle.s32:ErpStyle.s16,ErpStyle.s24,wide?ErpStyle.s32:ErpStyle.s16,ErpStyle.s32),
            child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:ErpStyle.pageWidth),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              ErpPageBanner(title:selected.label,description:description,icon:selected.icon,
                detail:Text(company['legal_name'] as String,key:const ValueKey('active-company-name'),
                  style:const TextStyle(color:InfitBrand.lime,fontSize:12,fontWeight:FontWeight.w600))),
              const SizedBox(height:ErpStyle.s24),
              moduleContent(),
            ]))),
          )),
        ])),
      ]),
      ))),
      if(_tourIndex!=null) Positioned.fill(child:_tourLayer(wide)),
    ]);
  });
}


class _AddCompanyDialog extends StatefulWidget{
  const _AddCompanyDialog({required this.create});
  final Future<Map<String,dynamic>> Function(String,String) create;
  @override State<_AddCompanyDialog> createState()=>_AddCompanyDialogState();
}
class _AddCompanyDialogState extends State<_AddCompanyDialog>{
  final legal=TextEditingController(),short=TextEditingController();
  final form=GlobalKey<FormState>();
  bool busy=false;
  String? error;
  @override void dispose(){legal.dispose();short.dispose();super.dispose();}
  Future<void> submit()async{
    if(busy||!(form.currentState?.validate()??false))return;
    setState((){busy=true;error=null;});
    try{
      final row=await widget.create(legal.text.trim(),short.text.trim());
      if(mounted)Navigator.pop(context,row);
    }catch(_){
      if(mounted)setState(()=>error='Could not add this company. Check the details or contact support if it is already registered.');
    }finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:const Text('Add your company'),
    content:SizedBox(width:460,child:SingleChildScrollView(child:Form(key:form,
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('Use the same login for a separate company. Each additional company needs its own subscription; your current access stays unchanged.'),
        const SizedBox(height:16),
        TextFormField(key:const ValueKey('new-company-legal'),controller:legal,enabled:!busy,maxLength:250,
          decoration:const InputDecoration(labelText:'Registered company name'),validator:(v)=>v==null||v.trim().isEmpty?'Enter the company name':null),
        TextFormField(key:const ValueKey('new-company-short'),controller:short,enabled:!busy,maxLength:100,
          decoration:const InputDecoration(labelText:'Display name'),validator:(v)=>v==null||v.trim().isEmpty?'Enter a display name':null),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ])))),
    actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Cancel')),
      FilledButton(onPressed:busy?null:submit,child:Text(busy?'Creating company…':'Choose subscription'))],
  ));
}
