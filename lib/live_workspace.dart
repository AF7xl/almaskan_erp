import 'package:flutter/material.dart';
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
import 'infit_assistant.dart';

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
    required this.onSignOut, required this.onRefreshAccess, this.assistantUserId, this.subscriptionStatus, this.reportLoader=loadFinancialReport, this.dashboardLoader=loadDashboardReport,
  });
  final String displayName;
  final String? assistantUserId;
  final Map<String,dynamic>? subscriptionStatus;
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
    companyId = companies.first['id'] as int;
    WidgetsBinding.instance.addPostFrameCallback((_)=>maybeWelcome());
  }
  final guideOwner=Object();
  InfitGuideController? guide;
  String? guideTab,guideSettingsSection;
  int guideNavigation=0;
  Future<void> maybeWelcome() async{
    if(!mounted)return;
    final user=widget.assistantUserId;
    guide=InfitGuideScope.of(context);
    if(user==null||user.isEmpty||guide==null)return;
    await guide!.bind(guideOwner,user,companyId,openGuideSection);
    if(mounted&&guide?.owner==guideOwner)guide!.setScreen(selected.name);
  }
  bool openGuideSection(GuideTask task){
    if(!mounted||ModalRoute.of(context)?.isCurrent!=true)return false;
    final item=ErpModule.values.where((m)=>m.name==task.module).firstOrNull;
    if(item==null)return false;
    setState((){
      if(item!=ErpModule.projects||task.id=='project')initialProjectId=null;
      selected=item;
      guideTab=task.tab.isEmpty?null:task.tab;
      guideSettingsSection=task.id=='design'?'Document designer':null;
      guideNavigation++;
    });
    guide?.setScreen(task.title);
    return true;
  }
  void openAssistant()=>guide?.show();
  @override
  void dispose(){
    final g=guide;
    WidgetsBinding.instance.addPostFrameCallback((_)=>g?.detach(guideOwner));
    super.dispose();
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
    setState((){selected=item;initialProjectId=null;guideTab=null;guideSettingsSection=null;});
    guide?.setScreen(item.name);
  }
  Widget navAction({required String title,required IconData icon,required VoidCallback onTap,bool compact=false,bool active=false}){
    return Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Tooltip(
      message:title,child:Semantics(selected:active,button:true,child:Material(
        color:active?ErpStyle.selected:Colors.transparent,borderRadius:BorderRadius.circular(11),
        child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(11),
          hoverColor:const Color(0x22FFFFFF),focusColor:const Color(0x33FFFFFF),
          child:Padding(padding:EdgeInsets.symmetric(horizontal:compact?0:12,vertical:14),child:Row(
            mainAxisAlignment:compact?MainAxisAlignment.center:MainAxisAlignment.start,
            children:[
              Icon(icon,size:21,color:active?Colors.white:const Color(0xFFD1E2D7)),
              if(!compact)...[const SizedBox(width:12),Expanded(child:Text(title,style:TextStyle(color:active?Colors.white:const Color(0xFFE4EEE8),fontWeight:active?FontWeight.w700:FontWeight.w400,fontSize:14)))],
            ],
          )),
        ),
      )),
    ));
  }
  Widget navigation(BuildContext context,{bool close=false,bool compact=false}){
    return ColoredBox(color:ErpStyle.sidebar,child:SafeArea(child:LayoutBuilder(builder:(context,c){
      return SingleChildScrollView(child:ConstrainedBox(
        constraints:BoxConstraints(minHeight:c.maxHeight),
        child:IntrinsicHeight(child:Padding(padding:const EdgeInsets.fromLTRB(12,20,12,12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(mainAxisAlignment:compact?MainAxisAlignment.center:MainAxisAlignment.start,children:[
            if(compact)const InfitMark(dark:true,size:36) else const Expanded(child:InfitWordmark(dark:true,size:25)),
          ]),
          const SizedBox(height:24),
          if(!compact)const Padding(padding:EdgeInsets.only(left:12,bottom:7),child:Text('WORKSPACE',style:TextStyle(color:Color(0xFFC2D7CB),fontSize:11,fontWeight:FontWeight.w700,letterSpacing:1.2))),
          for(final item in ErpModule.values)navAction(title:item.label,icon:item.icon,active:item==selected,compact:compact,onTap:(){
            if(close)Navigator.pop(context);
            navigate(item);
          }),
          const Spacer(),
          const SizedBox(height:24),
          const Divider(color:Color(0xFF416554)),
          const SizedBox(height:10),
          if(!compact)Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),child:Row(children:[
            const CircleAvatar(radius:18,backgroundColor:Color(0xFF285346),foregroundColor:Colors.white,child:Icon(Icons.person_outline,size:20)),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(widget.displayName,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700)),
              const Text('Administrator',style:TextStyle(color:Color(0xFFC2D7CB),fontSize:12)),
            ])),
          ])),
          if(widget.subscriptionStatus!=null)navAction(title:'Subscription',icon:Icons.workspace_premium_outlined,compact:compact,onTap:(){
            if(close)Navigator.pop(context);
            Navigator.of(this.context).push<void>(MaterialPageRoute(builder:(_)=>SubscriptionPage(
              status:widget.subscriptionStatus!,onRefresh:()async{
                Navigator.of(this.context).pop();
                await widget.onRefreshAccess();
              },
            )));
          }),
          navAction(title:'Refresh workspace',icon:Icons.verified_user_outlined,compact:compact,onTap:(){if(close)Navigator.pop(context);widget.onRefreshAccess();}),
          if(mfaSetupTestEnabled)navAction(title:'Two-step verification',icon:Icons.security,compact:compact,onTap:(){
            if(close)Navigator.pop(context);
            Navigator.of(this.context).push<void>(MaterialPageRoute(builder:(_)=>const MfaSetupPage())).then((_){if(mounted)widget.onRefreshAccess();});
          }),
          navAction(title:'Sign out',icon:Icons.logout,compact:compact,onTap:(){if(close)Navigator.pop(context);guide?.detach(guideOwner);widget.onSignOut();}),
        ]))),
      ));
    })));
  }
  Widget companySwitcher()=>ConstrainedBox(constraints:const BoxConstraints(maxWidth:288),child:Container(
    padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),
    decoration:BoxDecoration(color:Colors.white,border:Border.all(color:ErpStyle.line),borderRadius:BorderRadius.circular(10)),
    child:Row(children:[
      const Icon(Icons.business_outlined,color:ErpStyle.brand,size:20),
      const SizedBox(width:10),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        const Text('ACTIVE COMPANY',style:TextStyle(fontSize:9,fontWeight:FontWeight.w700,letterSpacing:0.8,color:ErpStyle.muted)),
        DropdownButtonHideUnderline(child:DropdownButton<int>(
          key:const ValueKey('company-switcher'),
          value:companyId,isExpanded:true,isDense:true,
          icon:const Icon(Icons.expand_more),
          style:const TextStyle(fontSize:14,color:ErpStyle.ink,fontWeight:FontWeight.w700),
          items:companies.map((c)=>DropdownMenuItem<int>(value:c['id'] as int,child:Text(c['short_name'] as String,overflow:TextOverflow.ellipsis))).toList(),
          onChanged:(value){if(value!=null&&value!=companyId){setState((){companyId=value;initialProjectId=null;guideTab=null;guideSettingsSection=null;});maybeWelcome();}},
        )),
      ])),
    ]),
  ));
  Widget header(bool wide)=>Container(
    decoration:const BoxDecoration(color:Colors.white,border:Border(bottom:BorderSide(color:ErpStyle.line))),
    padding:EdgeInsets.symmetric(horizontal:wide?24:16,vertical:12),
    child:wide?Row(children:[
      IconButton(tooltip:collapsed?'Expand sidebar':'Collapse sidebar',onPressed:()=>setState(()=>collapsed=!collapsed),icon:Icon(collapsed?Icons.menu_open:Icons.menu)),
      const SizedBox(width:8),
      Expanded(child:Text('Workspace / ${selected.label}',style:const TextStyle(color:ErpStyle.muted,fontSize:13))),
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
    if(selected==ErpModule.einvoicing)return EInvoicingWorkspace(key:ValueKey('$companyId-einvoicing'),companyId:companyId,companyName:company['legal_name']?.toString()??'');
    if(selected==ErpModule.settings)return CompanySettings(key:ValueKey('$companyId-settings-$guideNavigation'),companyId:companyId,onSaved:updateCompany,initialSection:guideSettingsSection);
    if(selected==ErpModule.projects||selected==ErpModule.customers)return RecordsWorkspace(key:ValueKey('$companyId-${selected.name}-$guideNavigation'),companyId:companyId,projectsMode:selected==ErpModule.projects,initialProjectId:initialProjectId,initialTab:guideTab,onProjectSelection:(id)=>initialProjectId=id,onOpenProject:(id)=>setState((){initialProjectId=id;selected=ErpModule.projects;}));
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
    return Scaffold(
      appBar:wide?null:AppBar(title:const InfitWordmark(size:22)),
      drawer:wide?null:Drawer(child:Builder(builder:(drawerContext)=>navigation(drawerContext,close:true))),
      floatingActionButton:FloatingActionButton.extended(heroTag:null,tooltip:'Infit Assistant',onPressed:()=>openAssistant(),icon:const Icon(Icons.support_agent),label:const Text('Ask Infit')),
      body:Row(children:[
        if(wide)SizedBox(key:const ValueKey('desktop-sidebar'),width:collapsed?ErpStyle.railWidth:ErpStyle.sidebarWidth,child:navigation(context,compact:collapsed)),
        Expanded(key:const ValueKey('live-module-content'),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          header(wide),
          Expanded(child:SingleChildScrollView(
            key:ValueKey('workspace-scroll-$companyId-${selected.name}'),
            padding:EdgeInsets.fromLTRB(wide?ErpStyle.s32:ErpStyle.s16,ErpStyle.s24,wide?ErpStyle.s32:ErpStyle.s16,96),
            child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:ErpStyle.pageWidth),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(selected.label,style:Theme.of(context).textTheme.headlineLarge),
              const SizedBox(height:6),
              Text(description,style:Theme.of(context).textTheme.bodyMedium?.copyWith(color:ErpStyle.muted)),
              const SizedBox(height:6),
              Text(company['legal_name'] as String,key:const ValueKey('active-company-name'),style:Theme.of(context).textTheme.bodySmall),
              const SizedBox(height:ErpStyle.s24),
              moduleContent(),
            ]))),
          )),
        ])),
      ]),
    );
  });
}
