import 'package:flutter/material.dart';
import 'company_settings.dart';
import 'records_workspace.dart';
import 'payments_workspace.dart';
import 'expenses_workspace.dart';

enum ErpModule {
  dashboard('Dashboard', Icons.dashboard_outlined),
  projects('Projects', Icons.folder_outlined),
  customers('Customers', Icons.groups_outlined),
  finance('Finance', Icons.account_balance_wallet_outlined),
  expenses('Expenses', Icons.receipt_long_outlined),
  reports('Reports', Icons.bar_chart_outlined),
  settings('Settings', Icons.settings_outlined);
  const ErpModule(this.label, this.icon);
  final String label;
  final IconData icon;
}

class LiveWorkspace extends StatefulWidget {
  const LiveWorkspace({
    super.key, required this.displayName, required this.companies,
    required this.onSignOut, required this.onRefreshAccess,
  });
  final String displayName;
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
  }
  Map<String,dynamic> get company => companies.firstWhere((c) => c['id'] == companyId);
  void updateCompany(Map<String,dynamic> profile) {
    if (!mounted) return;
    setState(() {
      companies = companies.map((c) => c['id'] == profile['id'] ? {...c,...profile} : c).toList();
    });
  }
  Widget navigation(BuildContext context, {bool close = false}) {
    return ColoredBox(color: const Color(0xFF501425), child: SafeArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Padding(padding: EdgeInsets.all(22), child: Text('AL MASKAN ERP',
          style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900))),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 22), child:
          Text('ADMINISTRATOR', style: TextStyle(color: Color(0xFFF2D5DE), fontSize: 11, letterSpacing: 1))),
        const SizedBox(height: 14),
        Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          for (final item in ErpModule.values)
            ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              selected: item == selected,
              selectedTileColor: const Color(0xFF853749),
              leading: Icon(item.icon, color: Colors.white70),
              title: Text(item.label, style: const TextStyle(color: Colors.white)),
              onTap: () {
                if (close) Navigator.pop(context);
                setState(() => selected = item);
              },
            ),
        ])),
        Padding(padding: const EdgeInsets.all(16), child: TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: widget.onSignOut, icon: const Icon(Icons.logout),
          label: const Text('Sign out'))),
      ]),
    ));
  }

  String description(ErpModule module) => switch (module) {
    ErpModule.projects => 'Create and open a project to manage its quotations, variations, invoices, tax invoices, payments, material expenses and drawings. Live project records will be enabled in Milestone 4.',
    ErpModule.customers => 'Live customer records will be enabled in Milestone 4.',
    _ => 'This module is not connected to live business records yet.',
  };

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      return Scaffold(
        appBar: wide ? null : AppBar(title: const Text('Al Maskan ERP')),
        drawer: wide ? null : Drawer(child: Builder(
          builder: (drawerContext) => navigation(drawerContext, close: true))),
        body: Row(children: [
          if (wide) SizedBox(width: 232, child: navigation(context)),
          Expanded(child: SingleChildScrollView(
            padding: EdgeInsets.all(wide ? 28 : 16),
            child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 16, runSpacing: 12, children: [
                  Text(selected.label, style: Theme.of(context).textTheme.headlineLarge),
                  SizedBox(width: 260, child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'Active company'),
                    child: DropdownButtonHideUnderline(child: DropdownButton<int>(
                      key: const ValueKey('company-switcher'),
                      value: companyId, isExpanded: true,
                      items: companies.map((c) => DropdownMenuItem<int>(value: c['id'] as int, child: Text(c['short_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: (value) {
                        if (value != null) setState(() => companyId = value);
                      },
                    )),
                  )),
                ]),
                const SizedBox(height: 8),
                Text(company['legal_name'] as String, key: const ValueKey('active-company-name')),
                const SizedBox(height: 18),
                if (selected == ErpModule.settings)
                  CompanySettings(key: ValueKey(companyId), companyId: companyId, onSaved: updateCompany)
                else if (selected == ErpModule.projects || selected == ErpModule.customers)
                  RecordsWorkspace(key: ValueKey('$companyId-${selected.name}'), companyId: companyId, projectsMode: selected == ErpModule.projects)
                else if(selected == ErpModule.finance)
                  PaymentsWorkspace(key:ValueKey('$companyId-finance'),companyId:companyId)
                else if(selected == ErpModule.expenses)
                  ExpensesWorkspace(key:ValueKey('$companyId-expenses'),companyId:companyId)
                else ...[
                  Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(Icons.verified_user_outlined, color: Color(0xFF501425), size: 32),
                      const SizedBox(height: 12),
                      Text('Welcome, ${widget.displayName}', style: Theme.of(context).textTheme.titleLarge),
                      const Text('Company role: admin'),
                      const SizedBox(height: 8),
                      OutlinedButton(onPressed: widget.onRefreshAccess, child: const Text('Verify access again')),
                    ],
                  ))),
                  const SizedBox(height: 16),
                  Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(selected.icon, color: const Color(0xFF853749)),
                      const SizedBox(height: 12),
                      Text(description(selected)),
                      const SizedBox(height: 8),
                      const Text('Not available yet', style: TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ))),
                ],
              ]),
            )),
          )),
        ]),
      );
    });
  }
}
